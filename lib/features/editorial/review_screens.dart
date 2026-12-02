import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/forms.dart';
import '../operations/widgets.dart';
import '../recordings/studio_audio.dart';
import '../transcription/transcription_screens.dart';
import 'editorial_controller.dart';
import 'editorial_widgets.dart';

class ReviewQueueScreen extends ConsumerStatefulWidget {
  const ReviewQueueScreen({super.key});
  @override
  ConsumerState<ReviewQueueScreen> createState() => _ReviewQueueScreenState();
}

class _ReviewQueueScreenState extends ConsumerState<ReviewQueueScreen> {
  bool all = false;
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final coordinator = session.op.access().has('editorial.assign_reviewers');
    final showCoordination =
        coordinator &&
        (all || !session.op.access().has('editorial.review_submissions'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: pageHeading(
            context,
            'Independent review',
            description: 'Read the exact submitted revision. Record findings. Confirm corrections.',
            actions: [
              if (coordinator)
                FilterChip(
                  label: const Text('Coordinate submitted work'),
                  selected: showCoordination,
                  onSelected: (v) => setState(() => all = v),
                ),
            ],
          ),
        ),
        Expanded(
          child: ResourcePane(
            key: ValueKey(showCoordination),
            path: showCoordination
                ? '${editorialRoot}submissions/'
                : '${editorialRoot}my-review-queue/',
            list: true,
            builder: (context, c) => ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              itemCount: c.items.length + 2,
              itemBuilder: (context, i) {
                if (i == c.items.length + 1) return pageMore(c);
                if (i == c.items.length) {
                  return c.items.isEmpty && !c.loading
                      ? const StudioEmptyState(
                          icon: Icons.fact_check_outlined,
                          title: 'No reviews waiting',
                          description: 'Assigned and in-progress reviews appear here. Reviewer assignment does not grant proceeding access.',
                        )
                      : const SizedBox.shrink();
                }
                final row = c.items[i];
                return RecordRow(
                  {
                    ...row,
                    'title': showCoordination
                        ? 'Contribution ${row['submission_number']} · source revision ${row['working_revision_number']}'
                        : 'Assigned review · ${label(row['status'])}',
                  },
                  subtitle:
                      '${label(row['status'])}\n${dateLabel(row[showCoordination ? 'submitted_at' : 'assigned_at'])}\n${showCoordination ? 'Reporter ${row['submitted_by']}' : 'Submission ${row['submission']}'}',
                  onTap: () => context.go(
                    showCoordination
                        ? '/editorial/submissions/${row['id']}'
                        : '/review/${row['id']}',
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class ReviewDetailScreen extends StatelessWidget {
  const ReviewDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => ResourcePane(
    path: '${editorialRoot}reviews/$id/',
    builder: (context, c) => c.detail == null
        ? pageBody([])
        : SubmissionWorkspaceScreen(
            key: ValueKey('${c.detail!['submission']}:$id'),
            id: c.detail!['submission'] as String,
            reviewId: id,
          ),
  );
}

class SubmissionWorkspaceScreen extends ConsumerStatefulWidget {
  const SubmissionWorkspaceScreen({super.key, required this.id, this.reviewId});
  final String id;
  final String? reviewId;
  @override
  ConsumerState<SubmissionWorkspaceScreen> createState() =>
      _SubmissionWorkspaceScreenState();
}

class _SubmissionWorkspaceScreenState
    extends ConsumerState<SubmissionWorkspaceScreen> {
  StudioAudioController? audio;
  Json snapshot = {};
  String tab = 'document';
  int generation = 0;
  @override
  void dispose() {
    audio?.dispose();
    snapshot.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    if (audio?.op != session.op) {
      snapshot = {};
      audio?.dispose();
      audio = StudioAudioController(session.op);
    }
    final path = '${editorialRoot}submissions/${widget.id}/';
    return ResourcePane(
      key: ValueKey(generation),
      path: path,
      builder: (context, c) {
        final submission = c.detail;
        if (submission == null) return pageBody([]);
        final own = submission['submitted_by'] == session.op.access().user.id;
        Future<void> transition(String action) async {
          try {
            final extra = <String, dynamic>{};
            final pending = session.workflow('$path$action/').pending;
            if (action == 'assign-reviewer' && pending == null) {
              final working = await session.op.get(
                'editorial/working-transcripts/${submission['working_transcript']}/',
              );
              final recording = await session.op.get(
                'recordings/${working['recording']}/',
              );
              if (!context.mounted) return;
              final candidate = await showDialog<Json>(
                context: context,
                builder: (_) => ReferencePicker(
                  op: session.op,
                  kind: 'accounts',
                  path:
                      'proceedings/${recording['proceeding']}/eligible-accounts/',
                  query: {'purpose': 'reviewer', 'submission': widget.id},
                ),
              );
              if (candidate == null || !context.mounted) return;
              extra['reviewer_id'] = candidate['id'];
            }
            if (action == 'invalidate' && pending == null) {
              final dependencies = await session.op.get('${path}dependencies/');
              if (dependencies['approved_dependencies'] == true) {
                throw const ApiFailure(
                  'This source contributes to an approved report and cannot be invalidated.',
                );
              }
              extra['dependent_revision_ids'] =
                  dependencies['dependent_revision_ids'];
              if (!context.mounted) return;
            }
            final result = await workflowAction(
              context,
              session,
              title: label(action.replaceAll('-', '_')),
              path: '$path$action/',
              resourcePath: path,
              permittedAction: action.replaceAll('-', '_'),
              fields: [const EditorialField('reason', 'Reason', lines: 3)],
              description: action == 'assign-reviewer'
                  ? 'The reviewer must already have resource access. Reassignment requires a reason. Authors cannot review their own contribution.'
                  : action == 'invalidate'
                  ? 'This invalidates the accepted source and marks ${(extra['dependent_revision_ids'] as List? ?? []).length} dependent unapproved compilation revisions stale. Approved dependencies prohibit this action.'
                  : 'Withdrawal is available only before review starts.',
              extra: extra,
            );
            if (result != null && mounted) setState(() => generation++);
          } on Object catch (error) {
            if (context.mounted) {
              showStudioMessage(context, ApiFailure.from(error).message);
            }
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: pageHeading(
                context,
                'Submitted contribution ${submission['submission_number']}',
                description:
                    '${label(submission['status'])} · immutable working revision ${submission['working_revision_number']} · workflow version ${submission['version']}',
                actions: [
                  if (own)
                    TextButton(
                      onPressed: () => context.go(
                        '/editorial/working/${submission['working_transcript']}',
                      ),
                      child: const Text('Open working document'),
                    ),
                  for (final action in ['withdraw', 'assign-reviewer'])
                    if (allows(submission, action.replaceAll('-', '_')))
                      OutlinedButton(
                        onPressed: () => transition(action),
                        child: Text(label(action.replaceAll('-', '_'))),
                      ),
                  if (allows(submission, 'invalidate'))
                    OutlinedButton(
                      onPressed: () =>
                          invalidateSubmission(
                            context,
                            session,
                            submission,
                          ).then((_) {
                            if (mounted) setState(() => generation++);
                          }),
                      child: const Text('Invalidate accepted source…'),
                    ),
                  if (allows(submission, 'open_corrections') && own)
                    FilledButton(
                      onPressed: () async {
                        final working =
                            '$workingRoot${submission['working_transcript']}/';
                        final result = await workflowAction(
                          context,
                          session,
                          title: 'Open a correction revision',
                          path: '${working}open-corrections/',
                          resourcePath: working,
                          counter: 'revision_number',
                          description: 'Historical submission text and review anchors remain unchanged. Correct the mutable working document, mark the new revision ready, and submit its successor.',
                        );
                        if (result != null && context.mounted) {
                          final controller = session.editor(
                            submission['working_transcript'] as String,
                          );
                          if (!controller.dirty) {
                            await controller.refreshLoaded();
                          }
                          if (context.mounted) {
                            context.go(
                              '/editorial/working/${submission['working_transcript']}',
                            );
                          }
                        }
                      },
                      child: const Text('Open corrections'),
                    ),
                ],
              ),
            ),
            if ((submission['blockers'] as List? ?? []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Current source findings: ${valueLabel(submission['blockers'])}',
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final item in [
                    'document',
                    'findings',
                    'source evidence',
                    'metadata',
                  ])
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: tab == item,
                      onSelected: (_) => setState(() => tab = item),
                    ),
                ],
              ),
            ),
            if (widget.reviewId != null)
              ReviewDecisions(
                reviewId: widget.reviewId!,
                submission: submission,
                onChanged: () => setState(() => generation++),
              ),
            Expanded(
              child: switch (tab) {
                'findings' => ReviewFindings(
                  workingId: submission['working_transcript'] as String,
                  currentSubmission: submission,
                  currentReviewId: widget.reviewId,
                ),
                'source evidence' => ResourcePane(
                  path: '${path}source-segments/',
                  list: true,
                  builder: (context, evidence) => ListView.builder(
                    itemCount: evidence.items.length + 1,
                    itemBuilder: (context, i) => i == evidence.items.length
                        ? pageMore(evidence)
                        : DocumentParagraph(
                            block: evidence.items[i],
                            onSeek: evidence.items[i]['start_offset_ms'] == null
                                ? null
                                : () => seek(snapshot, evidence.items[i]),
                          ),
                  ),
                ),
                'metadata' => pageBody([
                  DetailFacts(submission, [
                    'source_checksum',
                    'transcript_revision',
                    'working_revision_number',
                    'reporter_assignment',
                    'submitted_by',
                    'submitted_at',
                    'previous_submission',
                    'blockers',
                  ]),
                  if (snapshot.isNotEmpty)
                    DetailFacts(snapshot, [
                      'proceeding',
                      'timeline',
                      'source',
                      'readiness',
                    ]),
                ]),
                _ => ImmutableDocument(
                  path: '${path}document/',
                  onSnapshot: (value) {
                    final first = snapshot.isEmpty;
                    snapshot = value;
                    if (first) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() {});
                      });
                    }
                  },
                  onSeek: (metadata, block) => seek(metadata, block),
                  onComment: widget.reviewId == null
                      ? null
                      : (block, selection) =>
                            createComment(
                              context,
                              session,
                              widget.reviewId!,
                              block: block,
                              selection: selection,
                            ).then((_) {
                              if (mounted) setState(() => generation++);
                            }),
                ),
              },
            ),
            if (tab == 'document' &&
                MediaQuery.viewInsetsOf(context).bottom == 0 &&
                object(snapshot['source'])['recording_id'] != null)
              StudioAudioPlayer(
                controller: audio!,
                recording: object(snapshot['source'])['recording_id'] as String,
                compact: true,
              ),
          ],
        );
      },
    );
  }

  Future<void> seek(Json metadata, Json block) async {
    final recording = object(metadata['source'])['recording_id'] as String?;
    if (recording == null || block['start_offset_ms'] == null) return;
    if (audio!.recording != recording) await audio!.load(recording);
    if (audio!.failure == null) {
      await audio!.seekRecording(block['start_offset_ms'] as int);
    }
    if (mounted && audio!.failure != null) {
      showStudioMessage(
        context,
        '${audio!.failure!.message} Choose an authorized prepared chunk.',
      );
      await chooseAudioInterval(context, audio!.op, audio!, recording);
    }
  }
}

class ImmutableDocument extends StatefulWidget {
  const ImmutableDocument({
    super.key,
    required this.path,
    this.compiled = false,
    this.onSnapshot,
    this.onSeek,
    this.onComment,
  });
  final String path;
  final bool compiled;
  final ValueChanged<Json>? onSnapshot;
  final void Function(Json, Json)? onSeek;
  final void Function(Json, TextSelection?)? onComment;
  @override
  State<ImmutableDocument> createState() => _ImmutableDocumentState();
}

class _ImmutableDocumentState extends State<ImmutableDocument> {
  String? page;
  final Map<String, TextSelection> selections = {};
  @override
  void didUpdateWidget(covariant ImmutableDocument oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      page = null;
      selections.clear();
    }
  }

  @override
  Widget build(BuildContext context) => ResourcePane(
    key: ValueKey(page ?? widget.path),
    path: page ?? widget.path,
    builder: (context, c) {
      final data = c.detail;
      if (data == null) return pageBody([]);
      final metadata = object(data['snapshot']);
      widget.onSnapshot?.call(metadata);
      final blocks = objects(data['results']);
      final speakers = objects(metadata['speakers']);
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: blocks.length + 2,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        object(metadata['proceeding'])['title'] as String? ??
                            object(metadata['institutional_metadata'])['title']
                                as String? ??
                            metadata['title'] as String? ??
                            object(metadata['metadata'])['title'] as String? ??
                            'Immutable document',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(
                        'Exact revision ${data['revision_id']} · ${data['count']} blocks',
                      ),
                      SelectableText(
                        'SHA-256 ${data['checksum']}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                );
              }
              if (i == blocks.length + 1) {
                return Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 16,
                  children: [
                    TextButton(
                      onPressed: data['previous'] == null
                          ? null
                          : () => setState(() {
                              page = data['previous'] as String;
                              selections.clear();
                            }),
                      child: const Text('Previous page'),
                    ),
                    TextButton(
                      onPressed: data['next'] == null
                          ? null
                          : () => setState(() {
                              page = data['next'] as String;
                              selections.clear();
                            }),
                      child: const Text('Next page'),
                    ),
                  ],
                );
              }
              final b = blocks[i - 1];
              if (widget.compiled &&
                  (b['block_type'] == 'editorial_note' ||
                      b['publishable'] == false)) {
                return const SizedBox.shrink();
              }
              final speakerKey = widget.compiled
                  ? 'compiled_speaker_id'
                  : 'working_speaker_id';
              return DocumentParagraph(
                key: ValueKey(b['compiled_id'] ?? b['id']),
                block: b,
                speaker: speakers
                    .where(
                      (s) =>
                          s[widget.compiled ? 'compiled_id' : 'id'] ==
                          b[speakerKey],
                    )
                    .firstOrNull,
                onSeek: b['start_offset_ms'] == null
                    ? null
                    : () => widget.onSeek?.call(metadata, b),
                onSelection: (selection) =>
                    selections[b['id'] as String] = selection,
                onComment: widget.onComment == null
                    ? null
                    : () => widget.onComment!(b, selections[b['id']]),
              );
            },
          ),
        ),
      );
    },
  );
}

class ReviewDecisions extends ConsumerWidget {
  const ReviewDecisions({
    super.key,
    required this.reviewId,
    required this.submission,
    required this.onChanged,
  });
  final String reviewId;
  final Json submission;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final path = '${editorialRoot}reviews/$reviewId/';
    return SizedBox(
      height: 76,
      child: ResourcePane(
        path: path,
        builder: (context, c) {
          final review = c.detail;
          if (review == null ||
              review['reviewer'] != session.op.access().user.id ||
              submission['submitted_by'] == review['reviewer']) {
            return pageBody([]);
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final action in ['start', 'return', 'accept'])
                  if (allows(review, action))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: OutlinedButton(
                        onPressed: () async {
                          final result = await workflowAction(
                            context,
                            session,
                            title: '${label(action)} review',
                            path: '$path$action/',
                            resourcePath: path,
                            permittedAction: action,
                            fields: [
                              EditorialField(
                                'summary',
                                action == 'start'
                                    ? 'Opening summary (optional)'
                                    : 'Required decision statement',
                                required: action != 'start',
                                lines: 3,
                              ),
                            ],
                            description: action == 'accept'
                                ? 'Acceptance requires independent review and every historical required correction to be resolved. It does not approve the report or complete the assignment.'
                                : action == 'return'
                                ? 'Record an actionable required correction before returning this source.'
                                : 'Begin independent review of this immutable source.',
                          );
                          if (result != null) onChanged();
                        },
                        child: Text(
                          action == 'accept'
                              ? 'Accept contribution'
                              : action == 'return'
                              ? 'Return for correction'
                              : 'Start review',
                        ),
                      ),
                    ),
                if (allows(review, 'comment'))
                  TextButton(
                    onPressed: () => createComment(
                      context,
                      session,
                      reviewId,
                    ).then((_) => onChanged()),
                    child: const Text('General comment'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

Future<void> createComment(
  BuildContext context,
  EditorialSession session,
  String reviewId, {
  Json? block,
  TextSelection? selection,
  Json? parent,
}) async {
  Json anchor = {};
  if (block != null) {
    anchor['submitted_block_id'] = block['id'];
    if (selection != null && selection.isValid && !selection.isCollapsed) {
      final text = block['text'] as String;
      try {
        anchor['span_start'] = codePointOffset(text, selection.start);
        anchor['span_end'] = codePointOffset(text, selection.end);
      } on ArgumentError {
        showStudioMessage(
          context,
          'Select complete Unicode characters before anchoring a comment.',
        );
        return;
      }
    }
  }
  if (parent != null) anchor['parent_comment'] = parent['id'];
  final path = '${editorialRoot}reviews/$reviewId/';
  final review = await session.op.get(path);
  if (!context.mounted) return;
  final reviewer = review['reviewer'] == session.op.access().user.id;
  if (parent == null && !allows(review, 'comment')) {
    showStudioMessage(
      context,
      'Start an eligible independent review before adding original findings.',
    );
    return;
  }
  final mutation = session.workflow('${path}comments/');
  if (mutation.pending != null) {
    await workflowAction(
      context,
      session,
      title: 'Comment',
      path: '${path}comments/',
      resourcePath: path,
    );
    return;
  }
  final values = await editorialForm(
    context,
    op: session.op,
    title: parent != null
        ? 'Reply in this immutable thread'
        : block != null
        ? 'Comment on submitted text'
        : 'General review comment',
    description: block != null
        ? '${selection != null && selection.isValid && !selection.isCollapsed ? 'Selected text: ${block['text'].toString().substring(selection.start, selection.end)}' : 'Entire immutable block'}\nAnchor is preserved on this submitted snapshot. It will not be remapped to successor text.'
        : 'Comments and required corrections retain their historical source.',
    fields: [
      const EditorialField('text', 'Comment', lines: 4),
      const EditorialField('category', 'Category', value: 'general'),
      if (reviewer)
        const EditorialField(
          'severity',
          'Finding',
          value: 'advisory',
          choices: {
            'advisory': 'Advisory comment',
            'required': 'Required correction',
          },
        ),
      const EditorialField(
        'start_offset_ms',
        'Audio start or timestamp (ms, optional)',
        required: false,
        integer: true,
      ),
      const EditorialField(
        'end_offset_ms',
        'Audio end (ms, optional)',
        required: false,
        integer: true,
      ),
    ],
    submit: (v) async {
      final content = {...anchor, ...v};
      for (final key in ['start_offset_ms', 'end_offset_ms']) {
        if (content[key] == '' || content[key] == null) content.remove(key);
      }
      return mutation.send(
        session.op,
        '${path}comments/',
        mutation.pending?.body ??
            {
              'expected_version': review['version'],
              'client_operation_id': const Uuid().v4(),
              'values': content,
            },
      );
    },
    action: 'Post comment',
  );
  if (values != null && context.mounted) {
    showStudioMessage(context, 'Comment recorded on the immutable submission.');
  }
}

class ReviewFindings extends ConsumerWidget {
  const ReviewFindings({
    super.key,
    required this.workingId,
    required this.currentSubmission,
    this.currentReviewId,
  });
  final String workingId;
  final Json currentSubmission;
  final String? currentReviewId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ResourcePane(
    path: '$workingRoot$workingId/submissions/',
    list: true,
    builder: (context, submissions) => ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: submissions.items.length + 1,
      itemBuilder: (context, i) {
        if (i == submissions.items.length) return pageMore(submissions);
        final source = submissions.items[i];
        return ExpansionTile(
          initiallyExpanded: true,
          title: Text(
            'Submission ${source['submission_number']} · ${label(source['status'])}',
          ),
          subtitle: const Text(
            'Historical anchors stay on this source. Required corrections remain blocking until reviewer resolution.',
          ),
          children: [
            SizedBox(
              height: 550,
              child: ResourcePane(
                path: '${editorialRoot}reviews/',
                query: {'submission': source['id']},
                list: true,
                builder: (context, reviews) => ListView(
                  children: [
                    for (final review in reviews.items)
                      SizedBox(
                        height: 460,
                        child: ReviewComments(
                          review: review,
                          historicalSubmission: source,
                          currentSubmission: currentSubmission,
                          currentReviewId: currentReviewId,
                        ),
                      ),
                    pageMore(reviews),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class ReviewComments extends ConsumerStatefulWidget {
  const ReviewComments({
    super.key,
    required this.review,
    required this.historicalSubmission,
    required this.currentSubmission,
    this.currentReviewId,
  });
  final Json review, historicalSubmission, currentSubmission;
  final String? currentReviewId;
  @override
  ConsumerState<ReviewComments> createState() => _ReviewCommentsState();
}

class _ReviewCommentsState extends ConsumerState<ReviewComments> {
  int generation = 0;
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final own =
        widget.historicalSubmission['submitted_by'] ==
        session.op.access().user.id;
    return ResourcePane(
      key: ValueKey(generation),
      path: '${editorialRoot}reviews/${widget.review['id']}/comments/',
      list: true,
      builder: (context, c) => ListView.builder(
        itemCount: c.items.length + 1,
        itemBuilder: (context, i) {
          if (i == c.items.length) return pageMore(c);
          final comment = c.items[i];
          return Padding(
            padding: EdgeInsets.only(
              left: comment['parent_comment'] == null ? 0 : 20,
              bottom: 12,
            ),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${comment['severity'] == 'required' ? 'Required correction' : 'Advisory'} · ${label(comment['status'])}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (comment['parent_comment'] != null)
                      Text('Reply to ${comment['parent_comment']}'),
                    SelectableText(comment['text'] as String? ?? ''),
                    if (comment['submitted_block_id'] != null)
                      SelectableText(
                        'Historical block ${comment['submitted_block_id']} · code points ${comment['span_start'] ?? 'whole block'}–${comment['span_end'] ?? ''}',
                      ),
                    if (comment['start_offset_ms'] != null)
                      Text(
                        'Recording time ${timeLabel(comment['start_offset_ms'] as int?)}–${timeLabel(comment['end_offset_ms'] as int?)}',
                      ),
                    if (object(comment['resolution']).isNotEmpty)
                      Text(valueLabel(comment['resolution'])),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () =>
                              createComment(
                                context,
                                session,
                                widget.review['id'] as String,
                                parent: comment,
                              ).then((_) {
                                if (mounted) setState(() => generation++);
                              }),
                          child: const Text('Reply'),
                        ),
                        if (comment['status'] != 'resolved')
                          for (final action in [
                            if (own &&
                                session.op.access().has(
                                  'editorial.respond_review',
                                ))
                              'address',
                            if (!own &&
                                session.op.access().has(
                                  'editorial.decide_review',
                                ) &&
                                widget.currentReviewId != null)
                              'resolve',
                          ])
                            TextButton(
                              onPressed: () async {
                                final successor =
                                    widget.currentSubmission['submission_number'] >
                                        widget
                                            .historicalSubmission['submission_number']
                                    ? widget.currentSubmission['id']
                                    : null;
                                final result = await workflowAction(
                                  context,
                                  session,
                                  title: action == 'address'
                                      ? 'Address correction'
                                      : 'Reviewer confirms resolution',
                                  path:
                                      '${editorialRoot}review-comments/${comment['id']}/$action/',
                                  resourcePath:
                                      '${editorialRoot}reviews/${widget.review['id']}/comments/',
                                  loadResource: () async {
                                    var page = await session.op.page(
                                      '${editorialRoot}reviews/${widget.review['id']}/comments/',
                                    );
                                    while (true) {
                                      final fresh = page.items
                                          .where(
                                            (v) => v['id'] == comment['id'],
                                          )
                                          .firstOrNull;
                                      if (fresh != null) return fresh;
                                      if (page.next == null) {
                                        throw const ApiFailure(
                                          'This comment is no longer available.',
                                        );
                                      }
                                      page = await session.op.page(page.next!);
                                    }
                                  },
                                  description: action == 'address'
                                      ? 'Addressing is a reporter response. Only an independent reviewer can resolve this finding.'
                                      : 'Confirm the correction against its historical anchor and, where supplied, the exact successor submission.',
                                  fields: const [
                                    EditorialField(
                                      'reason',
                                      'Reason and evidence',
                                      lines: 3,
                                    ),
                                  ],
                                  extra: {'correction_submission': ?successor},
                                );
                                if (result != null && mounted) {
                                  setState(() => generation++);
                                }
                              },
                              child: Text(
                                action == 'address'
                                    ? 'Reporter addressed'
                                    : 'Confirm resolved',
                              ),
                            ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

Future<void> invalidateSubmission(
  BuildContext context,
  EditorialSession session,
  Json submission,
) async {
  final path = '${editorialRoot}submissions/${submission['id']}/';
  final mutation = session.workflow('${path}invalidate/');
  if (mutation.pending != null) {
    await workflowAction(
      context,
      session,
      title: 'Invalidate source',
      path: '${path}invalidate/',
      resourcePath: path,
    );
    return;
  }
  final fresh = await session.op.get(path);
  if (!context.mounted || !allows(fresh, 'invalidate')) return;
  await editorialForm(
    context,
    op: session.op,
    title: 'Invalidate accepted contribution',
    description: 'Declare every dependent unapproved compiled revision. An empty list explicitly means none. Approved dependencies prevent invalidation.',
    fields: const [
      EditorialField('reason', 'Required reason', lines: 3),
      EditorialField(
        'dependencies',
        'Dependent revision UUIDs, comma separated',
        required: false,
      ),
    ],
    submit: (v) => mutation.send(
      session.op,
      '${path}invalidate/',
      mutation.pending?.body ??
          {
            'expected_version': fresh['version'],
            'client_operation_id': const Uuid().v4(),
            'reason': v['reason'],
            'dependent_revision_ids': v['dependencies']
                .toString()
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList(),
          },
    ),
  );
}
