import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/forms.dart';
import '../operations/widgets.dart';
import 'editorial_controller.dart';
import 'editorial_widgets.dart';
import 'editorial_workspace.dart';

class EditorPanel extends StatefulWidget {
  const EditorPanel({
    super.key,
    required this.kind,
    required this.editor,
    required this.selected,
    required this.onJump,
    required this.onClose,
    required this.session,
    required this.onSeek,
  });
  final String kind;
  final EditorialController editor;
  final Set<String> selected;
  final ValueChanged<String> onJump;
  final VoidCallback onClose;
  final EditorialSession session;
  final ValueChanged<int> onSeek;
  @override
  State<EditorPanel> createState() => _EditorPanelState();
}

class _EditorPanelState extends State<EditorPanel> {
  int generation = 0;
  final Set<String> finishedRequests = {};
  EditorialController get e => widget.editor;
  Future<void> run(Future<void> Function() task) async {
    try {
      await task();
      if (mounted) setState(() => generation++);
    } on Object catch (error) {
      if (mounted) showStudioMessage(context, ApiFailure.from(error).message);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label(widget.kind),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
              tooltip: 'Close panel',
            ),
          ],
        ),
      ),
      Expanded(
        child: switch (widget.kind) {
          'speakers' => speakers(),
          'quality' => quality(),
          'suggestions' => suggestions(),
          'history' => history(),
          'comparison' => comparison(),
          'submissions' => submissions(),
          'source' => source(),
          _ => const SizedBox.shrink(),
        },
      ),
    ],
  );

  Widget source() => pageBody([
    const Text(
      'Original audio → immutable raw AI version → mutable working document → immutable submitted revision → compiled report. These are separate records.',
    ),
    if (e.document != null)
      DetailFacts(e.document!, [
        'recording',
        'source',
        'source_transcript',
        'reporter_assignment',
        'revision_number',
        'authorised_start_ms',
        'authorised_end_ms',
        'pinned_timeline_offset_ms',
        'content_fingerprint',
      ]),
    if (e.document?['recording'] != null)
      TextButton(
        onPressed: () => context.go('/recordings/${e.document!['recording']}'),
        child: const Text('Original recording & versions'),
      ),
    if (e.document?['source_transcript'] != null &&
        e.op.access().has('transcription.view_transcript')) ...[
      TextButton(
        onPressed: () =>
            context.go('/transcripts/${e.document!['source_transcript']}'),
        child: const Text('Read immutable raw source'),
      ),
      SizedBox(
        height: 220,
        child: ResourcePane(
          path: 'transcripts/${e.document!['source_transcript']}/',
          builder: (context, source) => pageBody([
            if (source.detail != null)
              DetailFacts(source.detail!, ['version', 'checksum', 'status']),
          ]),
        ),
      ),
    ],
    if (e.canChange)
      TextButton(
        onPressed: () => run(() async {
          final values = await editorialForm(
            context,
            op: e.op,
            title: 'Rename working document',
            fields: [
              EditorialField(
                'title',
                'Working title',
                value: titleOf(e.document!),
              ),
            ],
            submit: (v) async => v,
          );
          if (values != null) {
            await e.operation([
              {'type': 'update_document', ...values},
            ]);
          }
        }),
        child: const Text('Rename working document'),
      ),
    const Text(
      'Keyboard: Ctrl+S saves; Ctrl+F finds loaded text; Ctrl+Alt+Space toggles loaded audio. Local text undo is separate from persisted server undo.',
    ),
  ]);

  Widget speakers() => ResourcePane(
    key: ValueKey('speakers:$generation'),
    path: '${e.base}speakers/',
    list: true,
    builder: (context, c) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Human confirmation establishes identity. Original diarization labels remain source evidence.',
          ),
          if (e.canChange)
            TextButton.icon(
              onPressed: () => run(() => editSpeaker()),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Identify a working speaker'),
            ),
          for (final speaker in c.items)
            RecordRow(
              speaker,
              subtitle:
                  '${speaker['designation'] ?? ''} · ${label(speaker['identification_status'])}',
              actions: [
                if (e.canChange)
                  TextButton(
                    onPressed: () => run(() => editSpeaker(speaker)),
                    child: const Text('Correct identity'),
                  ),
                if (e.canChange)
                  TextButton(
                    onPressed: () => run(() async {
                      final target = await editorialForm(
                        context,
                        op: e.op,
                        title: 'Merge duplicate speakers',
                        description: 'All source attribution moves to the chosen target. Confirm that both labels identify the same person.',
                        fields: [
                          EditorialField(
                            'target_id',
                            'Target identity',
                            value:
                                c.items
                                    .where((s) => s['id'] != speaker['id'])
                                    .firstOrNull?['id'] ??
                                '',
                            choices: {
                              for (final s in c.items.where(
                                (s) => s['id'] != speaker['id'],
                              ))
                                s['id'] as String: titleOf(s),
                            },
                          ),
                        ],
                        submit: (v) async => v,
                        action: 'Confirm shared identity',
                      );
                      if (target != null) {
                        await e.operation([
                          {
                            'type': 'merge_speakers',
                            'source_id': speaker['id'],
                            'target_id': target['target_id'],
                            'confirm_target': true,
                          },
                        ]);
                      }
                    }),
                    child: const Text('Merge duplicate'),
                  ),
                TextButton(
                  onPressed: () => evidenceDialog(
                    context,
                    'Historical identity snapshot',
                    '${e.base}speakers/',
                  ),
                  child: const Text('Identity evidence'),
                ),
              ],
            ),
          TextButton(
            onPressed: () => evidenceDialog(
              context,
              'Original source speaker turns',
              '${e.base}source-speaker-turns/',
            ),
            child: const Text('Source diarization evidence'),
          ),
          pageMore(c),
        ],
      );
    },
  );

  Future<void> editSpeaker([Json? speaker]) async {
    if (!await e.flush() || !mounted) return;
    final choice = await editorialForm(
      context,
      op: e.op,
      title: 'Choose identity evidence',
      fields: const [
        EditorialField(
          'mode',
          'Identity source',
          value: 'manual',
          choices: {
            'manual': 'Reporter-entered identity',
            'participant': 'Proceeding participant',
            'mandate': 'Dated parliamentary mandate',
          },
        ),
      ],
      submit: (v) async => v,
    );
    if (choice == null || !mounted) return;
    Json references = {};
    if (choice['mode'] != 'manual') {
      final recording = await e.op.get(
        'recordings/${e.document!['recording']}/',
      );
      if (!mounted) return;
      final proceedingId = recording['proceeding'];
      if (choice['mode'] == 'participant') {
        final p = await pickEditorialResource(
          context,
          title: 'Choose authorized participant',
          path: 'proceedings/$proceedingId/participants/',
        );
        if (p == null) return;
        references = {'participant_id': p['id']};
      } else {
        final proceeding = await e.op.get('proceedings/$proceedingId/');
        if (!mounted) return;
        final member = await showDialog<Json>(
          context: context,
          builder: (_) => ReferencePicker(
            op: e.op,
            kind: 'members',
            query: {
              'as_of': proceeding['sitting_date'],
              if (proceeding['parliamentary_term'] != null)
                'parliamentary_term': proceeding['parliamentary_term'] is Map
                    ? object(proceeding['parliamentary_term'])['id']
                    : proceeding['parliamentary_term'],
            },
          ),
        );
        if (member == null || !mounted) return;
        final mandate = object(member['identity'])['id'];
        if (mandate == null) return;
        references = {'member_mandate_id': mandate};
      }
    }
    if (!mounted) return;
    final values = await editorialForm(
      context,
      op: e.op,
      title: 'Confirm speaker identity',
      description: 'Django validates the proceeding date, House and historical references. Confirm only a personally checked identity.',
      fields: choice['mode'] == 'manual'
          ? [
              EditorialField(
                'display_name',
                'Name',
                value: speaker?['display_name'] ?? '',
              ),
              EditorialField(
                'designation',
                'Designation',
                value: speaker?['designation'] ?? '',
                required: false,
              ),
            ]
          : [],
      submit: (v) async => v,
      action: 'Human-confirm identity',
    );
    if (values == null) return;
    await e.operation([
      {
        'type': speaker == null ? 'create_speaker' : 'update_speaker',
        'speaker_id': speaker?['id'] ?? const Uuid().v4(),
        'changes': {...references, ...values, 'human_confirmed': true},
      },
    ]);
  }

  Widget quality() => ResourcePane(
    key: ValueKey('quality:$generation'),
    path: '${e.base}quality/',
    builder: (context, c) => pageBody([
      if (c.detail != null) ...[
        Findings(c.detail!),
        DetailFacts(c.detail!, [
          'quality_flag_counts',
          'local_checks',
          'source_coverage',
        ]),
      ],
      const SizedBox(height: 20),
      SizedBox(
        height: 440,
        child: ResourcePane(
          path: '${e.base}issues/',
          list: true,
          builder: (context, issues) => ListView(
            children: [
              for (final issue in issues.items)
                RecordRow(
                  {...issue, 'title': label(issue['issue_type'])},
                  subtitle:
                      '${label(issue['severity'])} · ${label(issue['status'])}\n${issue['description']}',
                  actions: [
                    if (issue['affected_block'] != null)
                      TextButton(
                        onPressed: () =>
                            widget.onJump(issue['affected_block'] as String),
                        child: const Text('Go to block'),
                      ),
                    if (issue['start_offset_ms'] != null &&
                        (issue['interval_basis'] == 'recording' ||
                            issue['interval_basis'] == 'proceeding' &&
                                e.document?['pinned_timeline_offset_ms'] !=
                                    null))
                      TextButton(
                        onPressed: () => widget.onSeek(
                          (issue['start_offset_ms'] as int) -
                              (issue['interval_basis'] == 'proceeding'
                                  ? e.document!['pinned_timeline_offset_ms']
                                        as int
                                  : 0),
                        ),
                        child: const Text('Listen to evidence interval'),
                      ),
                    if (e.canChange)
                      TextButton(
                        onPressed: () => run(() async {
                          final values = await editorialForm(
                            context,
                            op: e.op,
                            title: 'Resolve editorial issue',
                            description:
                                'Acknowledgment does not resolve missing coverage. Coverage resolution needs selected, verified timed speech spanning the original gap. ${widget.selected.length} selected evidence blocks.',
                            fields: const [
                              EditorialField(
                                'status',
                                'Decision',
                                value: 'acknowledged',
                                choices: {
                                  'acknowledged': 'Acknowledge warning',
                                  'resolved': 'Resolve with evidence',
                                  'open': 'Reopen',
                                },
                              ),
                              EditorialField(
                                'explanation',
                                'Explanation',
                                lines: 3,
                              ),
                            ],
                            submit: (v) async => v,
                          );
                          if (values != null) {
                            await e.operation([
                              {
                                'type': 'resolve_issue',
                                'issue_id': issue['id'],
                                ...values,
                                'evidence_block_ids': widget.selected.toList(),
                              },
                            ]);
                          }
                        }),
                        child: const Text('Record decision'),
                      ),
                  ],
                ),
              pageMore(issues),
            ],
          ),
        ),
      ),
    ]),
  );

  Widget history() => ResourcePane(
    path: '${e.base}history/',
    list: true,
    builder: (context, c) => ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: c.items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return const Text(
            'Server undo/redo follows the current linear history. Text-field undo affects local editing only. Arbitrary historical restoration is not supported.',
          );
        }
        if (i == c.items.length + 1) return pageMore(c);
        final row = c.items[i - 1];
        return RecordRow(
          {
            ...row,
            'title':
                'Revision ${row['resulting_revision']} · ${label(row['operation_type'])}',
          },
          subtitle:
              '${dateLabel(row['created_at'])}\nAuthor ${row['actor']}\n${valueLabel(row['affected_resource_counts'])}',
        );
      },
    ),
  );

  Widget comparison() => ResourcePane(
    path: '${e.base}comparison/',
    list: true,
    builder: (context, c) => ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: c.items.length + 1,
      itemBuilder: (context, i) {
        if (i == c.items.length) return pageMore(c);
        final row = c.items[i];
        final original = objects(row['original_segments'])
            .map((s) => s['text'] as String? ?? '')
            .join('\n');
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextButton(
                onPressed: () => widget.onJump(row['block_id'] as String),
                child: const Text('Open affected block'),
              ),
              const SectionEyebrow('Original source'),
              SelectableText(original),
              const SizedBox(height: 12),
              const SectionEyebrow('Current working text'),
              SelectableText(row['current_text'] as String? ?? ''),
              for (final diff in objects(
                row['diff'],
              ).where((d) => d['type'] != 'equal'))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '${switch (diff['type']) {
                      'insert' => '+ Added',
                      'delete' => '− Removed',
                      _ => '↔ Modified',
                    }}\n${diff['type'] == 'insert' ? '' : codePointSlice(original.runes.take(2000).map(String.fromCharCode).join(), diff['original_start'] as int, diff['original_end'] as int)}${diff['type'] == 'delete' ? '' : '\n${codePointSlice(row['current_text'] as String, diff['edited_start'] as int, diff['edited_end'] as int)}'}',
                  ),
                ),
              if (row['truncated'] == true)
                const Text(
                  'Bounded comparison: source or edited content was truncated by the server.',
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget suggestions() => ResourcePane(
    key: ValueKey('suggestions:$generation'),
    path: '${e.base}suggestions/',
    list: true,
    builder: (context, c) => ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Proposals remain unapplied until your explicit decision. Edited speech has no newly inferred word alignment.',
        ),
        if (allows(e.document ?? {}, 'request_suggestions'))
          Wrap(
            children: [
              TextButton(
                onPressed: e.canChange
                    ? () => run(() => requestSuggestions(false))
                    : null,
                child: const Text('Local suggestions for selection'),
              ),
              TextButton(
                onPressed: e.canChange
                    ? () => run(() => requestSuggestions(true))
                    : null,
                child: const Text('External suggestions…'),
              ),
            ],
          ),
        if (e.suggestionRequestId != null)
          SizedBox(
            height: 180,
            child: ResourcePane(
              path:
                  '${editorialRoot}suggestion-requests/${e.suggestionRequestId}/',
              poll: true,
              builder: (context, request) {
                final data = request.detail;
                if (data != null &&
                    !activeJob(data) &&
                    !finishedRequests.contains(data['id']) &&
                    !e.dirty) {
                  finishedRequests.add(data['id'] as String);
                  unawaited(
                    Future.microtask(() async {
                      await e.refreshLoaded();
                      if (mounted) setState(() => generation++);
                    }),
                  );
                }
                return pageBody([
                  if (data != null)
                    DetailFacts(data, [
                      'status',
                      'source_revision',
                      'current_revision',
                      'error_message',
                    ]),
                ]);
              },
            ),
          ),
        for (final s in c.items)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${label(s['category'])} · ${label(s['status'])}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SectionEyebrow('Original'),
                SelectableText(s['original_text'] as String? ?? ''),
                const SectionEyebrow('Proposed'),
                SelectableText(s['proposed_replacement'] as String? ?? ''),
                Text(s['explanation'] as String? ?? ''),
                Text(
                  'Code-point span ${s['span_start']}–${s['span_end']} · source revision ${s['source_revision']}',
                ),
                if (s['requires_manual_correction'] == true)
                  const Text('Requires a deliberate manual correction.'),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () =>
                          widget.onJump(s['affected_block'] as String),
                      child: const Text('Inspect context'),
                    ),
                    for (final decision in ['accept', 'reject'])
                      TextButton(
                        onPressed:
                            s['status'] == 'pending' &&
                                e.canChange &&
                                (decision != 'accept' ||
                                    s['requires_manual_correction'] != true)
                            ? () => run(() async {
                                if (!await e.flush()) return;
                                final latest = await e.op.get(e.base);
                                var suggestions = await e.op.page(
                                  '${e.base}suggestions/',
                                  query: {'status': 'pending'},
                                );
                                var fresh = suggestions.items
                                    .where((v) => v['id'] == s['id'])
                                    .firstOrNull;
                                while (fresh == null &&
                                    suggestions.next != null) {
                                  suggestions = await e.op.page(
                                    suggestions.next!,
                                  );
                                  fresh = suggestions.items
                                      .where((v) => v['id'] == s['id'])
                                      .firstOrNull;
                                }
                                if (latest['revision_number'] != e.revision ||
                                    fresh == null ||
                                    fresh['status'] != 'pending') {
                                  throw const ApiFailure(
                                    'The document or suggestion changed. Refresh before deciding.',
                                  );
                                }
                                if (decision == 'accept') {
                                  final block = e.blocks
                                      .where(
                                        (b) =>
                                            b['id'] == fresh!['affected_block'],
                                      )
                                      .firstOrNull;
                                  if (block == null ||
                                      codePointSlice(
                                            e.textFor(block),
                                            fresh['span_start'] as int,
                                            fresh['span_end'] as int,
                                          ) !=
                                          fresh['original_text']) {
                                    throw const ApiFailure(
                                      'Load and inspect the affected block. Its original span must still match before acceptance.',
                                    );
                                  }
                                }
                                await e.operation(
                                  [],
                                  path:
                                      '${editorialRoot}suggestions/${s['id']}/$decision/',
                                );
                              })
                            : null,
                        child: Text(label(decision)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        pageMore(c),
      ],
    ),
  );

  Future<void> requestSuggestions(bool external) async {
    final ids = widget.selected
        .where(
          (id) =>
              e.blocks.any((b) => b['id'] == id && b['block_type'] == 'speech'),
        )
        .take(10)
        .toList();
    if (ids.isEmpty || widget.selected.length > 10) {
      showStudioMessage(context, 'Select one to ten eligible speech blocks.');
      return;
    }
    if (!await e.flush() || !mounted) return;
    if (external) {
      final bootstrap = await e.op.get('bootstrap/');
      final capabilities = object(bootstrap['editorial']);
      final recording = await e.op.get(
        'recordings/${e.document!['recording']}/',
      );
      final proceeding = await e.op.get(
        'proceedings/${recording['proceeding']}/',
      );
      final access = e.op.access();
      final classification = proceeding['classification'];
      final permitted =
          capabilities['external_enabled'] == true &&
          capabilities['external_configured'] == true &&
          capabilities['external_permitted'] == true &&
          (object(capabilities['classification_eligibility']).isNotEmpty
              ? object(
                      capabilities['classification_eligibility'],
                    )[classification] ==
                    true
              : (classification == 'public_source' &&
                        access.has('editorial.process_external_public') ||
                    classification == 'internal' &&
                        access.explicitSensitivePermissions.contains(
                          'editorial.process_external_internal',
                        )));
      if (!mounted) return;
      if (!permitted) {
        showStudioMessage(
          context,
          'External suggestions are unavailable for this deployment, classification or explicit grant. Restricted content cannot be sent externally.',
        );
        return;
      }
      if (!await confirmAction(
            context,
            title: 'Request external suggestions?',
            message: 'Send only the selected authorized speech to the institution-configured backend provider. Provider outcomes can incur cost even if the response is interrupted. No proposal is applied automatically.',
            action: 'Consent & request',
          ) ||
          !mounted) {
        return;
      }
    }
    await e.operation(
      [],
      path: '${e.base}suggestion-requests/',
      body: {
        'client_creation_id': const Uuid().v4(),
        'block_ids': ids,
        'source': external ? 'llm' : 'rule_based',
      },
    );
  }

  Widget submissions() => ResourcePane(
    key: ValueKey('submissions:$generation'),
    path: '${e.base}submissions/',
    list: true,
    builder: (panelContext, c) => ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Ready, submitted, accepted and approved are separate states. Submission freezes this document at its exact saved revision.',
        ),
        if (e.canChange)
          Wrap(
            children: [
              for (final action in [
                'mark-ready',
                'mark-contribution-ready',
                if (allows(e.document!, 'reopen')) 'reopen',
                'archive',
              ])
                TextButton(
                  onPressed: () => run(() async {
                    if (!await e.flush() || !mounted) return;
                    final readiness = await e.op.get(
                      '${e.base}readiness/',
                      query: {
                        'for_contribution': action == 'mark-contribution-ready',
                      },
                    );
                    if (!mounted) return;
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(label(action.replaceAll('-', '_'))),
                        content: SizedBox(
                          width: 550,
                          child: SingleChildScrollView(
                            child: Findings(readiness),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Close'),
                          ),
                          FilledButton(
                            onPressed:
                                action.startsWith('mark-') &&
                                    readiness['ready'] != true
                                ? null
                                : () => Navigator.pop(context, true),
                            child: const Text('Confirm'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      await e.operation([], path: '${e.base}$action/');
                    }
                  }),
                  child: Text(label(action.replaceAll('-', '_'))),
                ),
            ],
          ),
        if (e.op.access().has('editorial.submit_transcript') && e.editable)
          FilledButton(
            onPressed: () => run(() async {
              if (!await e.flush() || !mounted) return;
              await e.refreshLoaded();
              final readiness = await e.op.get(
                '${e.base}readiness/',
                query: {'for_contribution': true},
              );
              if (!mounted) return;
              if (readiness['ready'] != true ||
                  e.document!['status'] != 'ready') {
                await evidenceDialog(
                  context,
                  'Submission blockers · mark ready after resolving',
                  '${e.base}readiness/?for_contribution=true',
                  list: false,
                );
                return;
              }
              final result = await workflowAction(
                context,
                widget.session,
                title: 'Submit exact revision ${e.revision}',
                path: '${e.base}submit/',
                resourcePath: e.base,
                counter: 'revision_number',
                description:
                    '${titleOf(e.document!)}\nRevision ${e.revision}\n${valueLabel(readiness)}\nThis creates an immutable snapshot and freezes further edits until an eligible correction cycle.',
              );
              if (result != null) {
                await e.refreshLoaded();
                if (mounted) {
                  context.go('/editorial/submissions/${result['id']}');
                }
              }
            }),
            child: const Text('Submit for independent review'),
          ),
        for (final s in c.items)
          RecordRow(
            {...s, 'title': 'Submission ${s['submission_number']}'},
            subtitle:
                '${label(s['status'])} · working revision ${s['working_revision_number']}\n${dateLabel(s['submitted_at'])}',
            onTap: () => context.go('/editorial/submissions/${s['id']}'),
          ),
        pageMore(c),
      ],
    ),
  );
}
