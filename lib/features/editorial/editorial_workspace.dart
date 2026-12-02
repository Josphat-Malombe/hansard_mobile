import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';
import 'editorial_controller.dart';
import 'editorial_widgets.dart';

class EditorialWorkspaceScreen extends ConsumerStatefulWidget {
  const EditorialWorkspaceScreen({
    super.key,
    this.proceeding,
    this.recording,
    this.assignment,
    this.initialTab = 'working',
  });
  final String? proceeding, recording, assignment;
  final String initialTab;
  @override
  ConsumerState<EditorialWorkspaceScreen> createState() =>
      _EditorialWorkspaceScreenState();
}

class _EditorialWorkspaceScreenState
    extends ConsumerState<EditorialWorkspaceScreen> {
  late String tab = widget.initialTab;
  String status = '', search = '';
  bool mine = true;
  int generation = 0;
  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    final tabs = [
      if (op.access().has('editorial.view_workingtranscript')) 'working',
      if (op.access().has('editorial.view_submission')) 'submissions',
      if (op.access().has('editorial.view_compiledreport')) 'compilation',
    ];
    if (tabs.isEmpty) {
      return const Center(child: Text('Editorial access is unavailable.'));
    }
    if (!tabs.contains(tab)) tab = tabs.first;
    final path = switch (tab) {
      'submissions' => '${editorialRoot}submissions/',
      'compilation' => '${editorialRoot}compiled-reports/',
      _ => workingRoot,
    };
    final query = <String, dynamic>{
      if (widget.proceeding != null) 'proceeding': widget.proceeding,
      if (widget.recording != null && tab == 'working')
        'recording': widget.recording,
      if (widget.assignment != null && tab != 'compilation')
        'reporter_assignment': widget.assignment,
      if (status.isNotEmpty) 'status': status,
      if (mine && tab == 'working') 'created_by': op.access().user.id,
      if (mine && tab == 'submissions') 'reporter': op.access().user.id,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: pageHeading(
            context,
            'Editorial workspace',
            description: 'Listen closely. Preserve the record.',
            actions: [
              if (op.access().has('editorial.add_workingtranscript'))
                FilledButton.icon(
                  onPressed: () => createWorkingTranscript(
                    context,
                    op,
                    recordingId: widget.recording,
                    proceedingId: widget.proceeding,
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New working transcript'),
                ),
              if (op.access().has('editorial.compile_report'))
                OutlinedButton.icon(
                  onPressed: () => createCompiledReport(
                    context,
                    op,
                    proceedingId: widget.proceeding,
                  ),
                  icon: const Icon(Icons.library_books_outlined, size: 18),
                  label: const Text('Create canonical report'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final item in tabs)
                ChoiceChip(
                  label: Text(
                    item == 'working' ? 'Working transcripts' : label(item),
                  ),
                  selected: tab == item,
                  onSelected: (_) => setState(() {
                    tab = item;
                    status = '';
                    generation++;
                  }),
                ),
              if (tab != 'compilation')
                FilterChip(
                  label: const Text('My contributions'),
                  selected: mine,
                  onSelected: (v) => setState(() {
                    mine = v;
                    generation++;
                  }),
                ),
              DropdownButton<String>(
                value: status,
                hint: const Text('Status'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All statuses'),
                  ),
                  for (final s in switch (tab) {
                    'submissions' => [
                      'submitted',
                      'under_review',
                      'returned',
                      'accepted',
                      'withdrawn',
                      'superseded',
                    ],
                    'compilation' => [
                      'draft',
                      'compiled',
                      'approved',
                      'archived',
                    ],
                    _ => ['draft', 'ready', 'archived'],
                  })
                    DropdownMenuItem(value: s, child: Text(label(s))),
                ],
                onChanged: (v) => setState(() {
                  status = v!;
                  generation++;
                }),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Find in loaded results',
            ),
            onChanged: (v) => setState(() => search = v.toLowerCase()),
          ),
        ),
        Expanded(
          child: ResourcePane(
            key: ValueKey('$path:$generation'),
            path: path,
            query: query,
            list: true,
            builder: (context, c) => ListView.builder(
              padding: const EdgeInsets.all(24),
              itemCount: c.items.length + 2,
              itemBuilder: (context, i) {
                if (i == c.items.length + 1) return pageMore(c);
                if (i == c.items.length) {
                  return c.items.isEmpty && !c.loading
                      ? const StudioEmptyState(
                          icon: Icons.edit_note,
                          title: 'No work in this view',
                          description: 'Adjust the filters or create a working transcript from an eligible recording.',
                        )
                      : const SizedBox.shrink();
                }
                final row = c.items[i];
                if (!valueLabel(row).toLowerCase().contains(search)) {
                  return const SizedBox.shrink();
                }
                final id = row['id'];
                final route = switch (tab) {
                  'submissions' => '/editorial/submissions/$id',
                  'compilation' => '/editorial/compiled/$id',
                  _ => '/editorial/working/$id',
                };
                if (tab == 'working' && row['recording'] != null) {
                  return WorkingTranscriptTile(document: row, route: route);
                }
                return RecordRow(
                  {
                    ...row,
                    'title': tab == 'submissions'
                        ? 'Contribution ${row['submission_number']} · revision ${row['working_revision_number']}'
                        : titleOf(row),
                  },
                  icon: tab == 'compilation'
                      ? Icons.library_books_outlined
                      : Icons.edit_note,
                  subtitle: [
                    label(row['status']),
                    if (row['revision_number'] != null)
                      'Revision ${row['revision_number']}',
                    if (row['recording'] != null)
                      'Recording ${row['recording']}',
                    if (row['source_transcript'] != null)
                      'Pinned AI source ${row['source_transcript']}',
                    'Modified ${dateLabel(row['updated_at'])}',
                    if ((row['blockers'] as List? ?? []).isNotEmpty)
                      'Needs attention: ${valueLabel(row['blockers'])}',
                  ].join(' · '),
                  onTap: () => context.go(route),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class WorkingTranscriptTile extends ConsumerWidget {
  const WorkingTranscriptTile({
    super.key,
    required this.document,
    required this.route,
  });
  final Json document;
  final String route;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    return FutureBuilder<Json>(
      future: session.recordingContext(document['recording'] as String),
      builder: (context, result) {
        final recording = object(result.data?['recording']);
        final proceeding = object(result.data?['proceeding']);
        return RecordRow(
          document,
          icon: Icons.edit_note,
          subtitle: [
            '${label(document['status'])} · revision ${document['revision_number']}',
            if (proceeding.isNotEmpty) titleOf(proceeding),
            if (recording.isNotEmpty) 'Audio: ${titleOf(recording)}',
            document['created_by'] == session.op.access().user.id
                ? 'Assigned reporter: ${session.op.access().user.displayName}'
                : 'Assigned reporter: ${document['created_by']}',
            'Source: ${label(document['source'])}${document['source_transcript'] == null ? '' : ' · pinned immutable AI version'}',
            'Modified ${dateLabel(document['updated_at'])}',
          ].join('\n'),
          onTap: () => context.go(route),
        );
      },
    );
  }
}

Future<Json?> pickEditorialResource(
  BuildContext context, {
  required String title,
  required String path,
  Json query = const {},
  String? titleKey,
}) => showDialog<Json>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 600,
      height: 480,
      child: ResourcePane(
        path: path,
        query: query,
        list: true,
        builder: (context, c) => ListView.builder(
          itemCount: c.items.length + 1,
          itemBuilder: (context, i) => i == c.items.length
              ? pageMore(c)
              : RecordRow({
                  ...c.items[i],
                  if (titleKey != null)
                    'title': '${label(titleKey)} ${c.items[i][titleKey]}',
                }, onTap: () => Navigator.pop(context, c.items[i])),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  ),
);

Future<Json> createEditorialResource(
  Operations op,
  String key,
  String path,
  Json payload, {
  bool retry = false,
}) async {
  try {
    return await (retry
        ? op.retryCreation(key)
        : op.create(key, path, payload));
  } on ApiFailure catch (failure) {
    if (failure.status == 400 || failure.status == 413) {
      await op.releaseRejectedCreation(key, failure);
      if (retry) {
        throw const ApiFailure(
          'The original creation was definitively rejected. Close this dialog and start again with corrected details.',
          status: 409,
        );
      }
    }
    rethrow;
  }
}

Future<void> createWorkingTranscript(
  BuildContext context,
  Operations op, {
  String? recordingId,
  String? proceedingId,
  String? rawTranscriptId,
}) async {
  try {
    if (proceedingId == null && recordingId == null) {
      final p = await pickEditorialResource(
        context,
        title: 'Choose proceeding',
        path: 'proceedings/',
        query: {'assigned_to_me': true},
      );
      if (p == null || !context.mounted) return;
      proceedingId = p['id'] as String;
    }
    if (!context.mounted) return;
    Json? recording = recordingId == null
        ? await pickEditorialResource(
            context,
            title: 'Choose a ready original recording',
            path: 'proceedings/$proceedingId/recordings/',
          )
        : await op.get('recordings/$recordingId/');
    if (recording == null || !context.mounted) return;
    recordingId = recording['id'] as String;
    proceedingId = recording['proceeding'] as String;
    if (recording['status'] != 'ready') {
      showStudioMessage(
        context,
        'Prepare this recording before creating an editorial document.',
      );
      return;
    }
    final proceeding = await op.get('proceedings/$proceedingId/');
    if (!context.mounted) return;
    final assignments = objects(proceeding['current_user_assignments'])
        .where((a) => ['assigned', 'in_progress'].contains(a['status']))
        .toList();
    if (assignments.isEmpty) {
      showStudioMessage(
        context,
        'An active reporting assignment is required. Ask your coordinator to assign this proceeding.',
      );
      return;
    }
    // Offer existing documents before any new creation, including across source
    // versions. Raw versions never overwrite a human working copy.
    final existing = await op.page(
      workingRoot,
      query: {'recording': recordingId, 'created_by': op.access().user.id},
    );
    if (!context.mounted) return;
    if (existing.items.isNotEmpty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Continue your existing work?'),
          content: const Text(
            'Human corrections are kept in separate working documents. Review your existing documents before creating another.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'new'),
              child: const Text('Create a separate document'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'existing'),
              child: const Text('Browse existing work'),
            ),
          ],
        ),
      );
      if (!context.mounted || choice == null) return;
      if (choice == 'existing') {
        context.go('/editorial?recording=$recordingId');
        return;
      }
    }
    final sourceChoice = await editorialForm(
      context,
      op: op,
      title: 'Create a working transcript',
      description:
          '${titleOf(proceeding)}\n${titleOf(recording)}\nThe original audio and raw AI versions stay immutable. Untimed text remains untimed.',
      fields: [
        EditorialField(
          'reporter_assignment',
          'Your active assignment',
          value: assignments.first['id'],
          choices: {
            for (final a in assignments)
              a['id'] as String:
                  '${label(a['scope'])} · ${label(a['status'])} ${a['scope'] == 'segment' ? '${timeLabel(a['start_offset_ms'] as int?)} – ${timeLabel(a['end_offset_ms'] as int?)}' : ''}',
          },
        ),
        EditorialField(
          'source',
          'Starting point',
          value: rawTranscriptId != null ? 'ai_assisted' : 'manual',
          choices: const {
            'ai_assisted': 'Copy a pinned raw AI version',
            'manual': 'Author manually',
            'imported_text': 'Import pasted text',
          },
        ),
      ],
      submit: (v) async => v,
      action: 'Next',
    );
    if (sourceChoice == null || !context.mounted) return;
    final source = sourceChoice['source'];
    if (source == 'ai_assisted' && rawTranscriptId == null) {
      final transcript = await pickEditorialResource(
        context,
        title: 'Choose immutable source version',
        path: 'recordings/$recordingId/transcripts/',
        titleKey: 'version',
      );
      if (transcript == null || !context.mounted) return;
      rawTranscriptId = transcript['id'] as String;
    }
    if (!context.mounted) return;
    final key =
        'working:$recordingId:${sourceChoice['reporter_assignment']}:$source:${rawTranscriptId ?? ''}';
    await op.loadJournal();
    if (!context.mounted) return;
    final stored = object(object(op.journal['creations'])[key]);
    final result = await editorialForm(
      context,
      op: op,
      title: stored.isEmpty
          ? 'Start your working document'
          : 'Recover pending document creation',
      description: stored.isEmpty
          ? 'Django checks the selected assignment, source coverage and recording alignment. New raw transcripts never replace this document.'
          : 'A prior creation is unconfirmed. Retry uses its protected original payload and creation UUID.',
      fields: stored.isEmpty
          ? [
              EditorialField(
                'title',
                'Working title',
                value: titleOf(recording),
              ),
              if (source != 'ai_assisted')
                EditorialField(
                  'text',
                  source == 'imported_text'
                      ? 'Paste transcript text'
                      : 'Initial text (optional)',
                  required: source == 'imported_text',
                  lines: 7,
                ),
            ]
          : [],
      submit: (values) => createEditorialResource(op, key, workingRoot, {
        'recording': recordingId,
        ...sourceChoice,
        if (source == 'ai_assisted') 'source_transcript': rawTranscriptId,
        ...values,
      }, retry: stored.isNotEmpty),
      action: stored.isEmpty
          ? 'Create working document'
          : 'Retry original creation',
    );
    if (result != null && context.mounted) {
      context.go('/editorial/working/${result['id']}');
    }
  } on Object catch (error) {
    if (context.mounted) {
      showStudioMessage(context, ApiFailure.from(error).message);
    }
  }
}

Future<void> createCompiledReport(
  BuildContext context,
  Operations op, {
  String? proceedingId,
}) async {
  if (proceedingId == null) {
    final p = await pickEditorialResource(
      context,
      title: 'Choose proceeding',
      path: 'proceedings/',
    );
    if (p == null || !context.mounted) return;
    proceedingId = p['id'] as String;
  }
  final id = proceedingId;
  if (!context.mounted) return;
  final report = await editorialForm(
    context,
    op: op,
    title: 'Create canonical report',
    description: 'One canonical report exists per proceeding and report type. Compilation and final approval are separate actions.',
    fields: const [
      EditorialField('title', 'Report title'),
      EditorialField(
        'report_type',
        'Report type',
        value: 'hansard',
        help: 'Backend slug; the default is hansard.',
      ),
    ],
    submit: (v) => createEditorialResource(
      op,
      'compiled:$id:${v['report_type']}',
      '${editorialRoot}compiled-reports/',
      {'proceeding_id': id, ...v},
    ),
    action: 'Create report',
  );
  if (report != null && context.mounted) {
    context.go('/editorial/compiled/${report['id']}');
  }
}
