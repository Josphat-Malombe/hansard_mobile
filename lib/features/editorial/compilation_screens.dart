import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/widgets.dart';
import 'editorial_controller.dart';
import 'editorial_widgets.dart';
import 'editorial_workspace.dart';
import 'review_screens.dart';

Future<List<Json>> allEditorialPages(
  EditorialSession session,
  String path, {
  Json query = const {},
}) async {
  var page = await session.op.page(path, query: query);
  final rows = [...page.items];
  while (page.next != null) {
    page = await session.op.page(page.next!);
    rows.addAll(page.items);
  }
  return rows;
}

class CompiledReportScreen extends ConsumerStatefulWidget {
  const CompiledReportScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<CompiledReportScreen> createState() =>
      _CompiledReportScreenState();
}

class _CompiledReportScreenState extends ConsumerState<CompiledReportScreen> {
  String tab = 'preview';
  int generation = 0;
  Json metadata = {};
  String? historicalRevision;
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final base = '${editorialRoot}compiled-reports/${widget.id}/';
    return ResourcePane(
      key: ValueKey(generation),
      path: base,
      builder: (context, c) {
        final report = c.detail;
        if (report == null) return pageBody([]);
        final revision =
            historicalRevision ?? report['current_revision'] as String?;
        void refresh() {
          if (mounted) {
            setState(() {
              generation++;
              historicalRevision = null;
              metadata = {};
            });
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: pageHeading(
                context,
                titleOf(report),
                description:
                    '${label(report['report_type'])} · ${label(report['status'])} · workflow version ${report['version']}${historicalRevision != null ? ' · historical revision' : ''}',
                actions: [
                  if (report['status'] == 'approved' &&
                      session.op.access().has('reports.view_approved_source'))
                    FilledButton.icon(
                      onPressed: () => context.go(
                        '/reports?tab=approved%20sources&proceeding=${report['proceeding']}',
                      ),
                      icon: const Icon(Icons.description_outlined),
                      label: const Text('Generate approved documents'),
                    ),
                  TextButton(
                    onPressed: () =>
                        context.go('/proceedings/${report['proceeding']}'),
                    child: const Text('Open proceeding'),
                  ),
                  if (allows(report, 'compile'))
                    FilledButton.icon(
                      onPressed: () => configureCompilation(
                        context,
                        session,
                        report,
                        initial: object(
                          object(metadata['contribution_manifest'])['options'],
                        ),
                      ).then((_) => refresh()),
                      icon: const Icon(Icons.library_books_outlined, size: 18),
                      label: const Text('Compile accepted contributions'),
                    ),
                  if (allows(report, 'request_approval_validation') &&
                      session.op.access().can('approve'))
                    OutlinedButton.icon(
                      onPressed: () => approveExactReport(
                        context,
                        session,
                        widget.id,
                      ).then((_) => refresh()),
                      icon: const Icon(Icons.verified_outlined, size: 18),
                      label: const Text('Final approval…'),
                    ),
                ],
              ),
            ),
            if ((report['blockers'] as List? ?? []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Approval blockers: ${valueLabel(report['blockers'])}',
                ),
              ),
            if (report['status'] == 'approved')
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Approved immutable report. Document generation and publication are separate Stage 4 workflows.',
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final item in [
                    'preview',
                    'contributions',
                    'coverage',
                    'issues',
                    'revisions',
                    'approvals',
                  ])
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: tab == item,
                      onSelected: (_) => setState(() => tab = item),
                    ),
                ],
              ),
            ),
            Expanded(
              child: switch (tab) {
                'preview' =>
                  revision == null
                      ? const Center(
                          child: Text(
                            'Compile accepted contributions to create an immutable report revision.',
                          ),
                        )
                      : ImmutableDocument(
                          key: ValueKey(revision),
                          path: '${base}revisions/$revision/document/',
                          compiled: true,
                          onSnapshot: (v) => metadata = v,
                        ),
                'contributions' =>
                  revision == null
                      ? const Center(
                          child: Text('No compiled contribution manifest yet.'),
                        )
                      : ResourcePane(
                          path: '${base}revisions/$revision/document/',
                          builder: (context, data) {
                            final snapshot = object(data.detail?['snapshot']);
                            return pageBody([
                              const Text(
                                'Frozen source versions and explicit source exclusions are preserved in each compiled revision.',
                              ),
                              for (final source in objects(
                                object(
                                  snapshot['contribution_manifest'],
                                )['sources'],
                              ))
                                RecordRow(
                                  {
                                    ...source,
                                    'title':
                                        'Accepted source ${source['submission_id']}',
                                  },
                                  subtitle:
                                      'Recording ${source['recording_id']}\nChecksum ${source['checksum']}\n${valueLabel(source['provenance'])}',
                                  onTap: () => context.go(
                                    '/editorial/submissions/${source['submission_id']}',
                                  ),
                                ),
                              DetailFacts(
                                object(snapshot['contribution_manifest']),
                                ['excluded_sources', 'ordering_reason'],
                              ),
                            ]);
                          },
                        ),
                'coverage' => ResourcePane(
                  path: historicalRevision == null
                      ? '${base}coverage/'
                      : '${base}revisions/$revision/document/',
                  builder: (context, coverage) => pageBody([
                    if (coverage.detail != null)
                      DetailFacts(object(coverage.detail!['snapshot']), [
                        if (historicalRevision == null) ...[
                          'revision_id',
                          'expected',
                          'actual',
                        ] else ...[
                          'expected_coverage',
                          'actual_coverage',
                        ],
                      ]),
                    const Text(
                      'Coverage reconciles intervals and evidence. It does not establish factual transcription accuracy.',
                    ),
                  ]),
                ),
                'issues' => ResourcePane(
                  key: ValueKey('issues:$revision:$generation'),
                  path: '${base}issues/',
                  query: {'revision_id': ?revision},
                  list: true,
                  builder: (context, issues) => ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: issues.items.length + 1,
                    itemBuilder: (context, i) {
                      if (i == issues.items.length) return pageMore(issues);
                      final issue = issues.items[i];
                      final current =
                          historicalRevision == null &&
                          report['status'] != 'approved';
                      return RecordRow(
                        {...issue, 'title': label(issue['issue_type'])},
                        subtitle:
                            '${label(issue['severity'])} · ${label(issue['status'])}\n${timeLabel(issue['start_offset_ms'] as int?)} – ${timeLabel(issue['end_offset_ms'] as int?)}\n${valueLabel(issue['protected_evidence'])}\n${issue['resolution_explanation'] ?? ''}',
                        actions: [
                          if (current &&
                              session.op.access().has(
                                'editorial.resolve_compilation',
                              ))
                            TextButton(
                              onPressed: () async {
                                await workflowAction(
                                  context,
                                  session,
                                  title: 'Acknowledge compilation issue',
                                  path: '${base}issues/${issue['id']}/resolve/',
                                  resourcePath: base,
                                  fields: const [
                                    EditorialField(
                                      'reason',
                                      'Reason',
                                      lines: 3,
                                    ),
                                  ],
                                  extra: {'action': 'acknowledge'},
                                  description: 'Acknowledgment preserves the issue. It cannot fill a gap, remove conflicting speech or dismiss a blocker.',
                                );
                                refresh();
                              },
                              child: const Text('Acknowledge'),
                            ),
                          if (current &&
                              session.op.access().has(
                                'editorial.resolve_compilation',
                              ))
                            TextButton(
                              onPressed: () => configureCompilation(
                                context,
                                session,
                                report,
                                issue: issue,
                                initial: object(
                                  object(
                                    metadata['contribution_manifest'],
                                  )['options'],
                                ),
                              ).then((_) => refresh()),
                              child: const Text('Resolve through new revision'),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                'revisions' => ResourcePane(
                  path: '${base}revisions/',
                  list: true,
                  builder: (context, revisions) => ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: revisions.items.length + 1,
                    itemBuilder: (context, i) => i == revisions.items.length
                        ? pageMore(revisions)
                        : RecordRow(
                            {
                              ...revisions.items[i],
                              'title':
                                  'Compilation revision ${revisions.items[i]['revision_number']}',
                            },
                            subtitle:
                                '${dateLabel(revisions.items[i]['created_at'])}\n${revisions.items[i]['checksum']}\n${valueLabel(revisions.items[i]['quality_summary'])}',
                            onTap: () => setState(() {
                              historicalRevision =
                                  revisions.items[i]['id'] as String;
                              tab = 'preview';
                            }),
                          ),
                  ),
                ),
                'approvals' => ResourcePane(
                  path: '${base}approvals/',
                  list: true,
                  builder: (context, approvals) => pageBody([
                    for (final approval in approvals.items)
                      DetailFacts(approval, [
                        'compiled_report_revision',
                        'revision_checksum',
                        'approved_by',
                        'approved_at',
                        'approval_statement',
                        'validation_snapshot',
                      ]),
                    pageMore(approvals),
                  ]),
                ),
                _ => const SizedBox.shrink(),
              },
            ),
          ],
        );
      },
    );
  }
}

Future<void> configureCompilation(
  BuildContext context,
  EditorialSession session,
  Json report, {
  Json? issue,
  Json initial = const {},
}) async {
  final base = '${editorialRoot}compiled-reports/${report['id']}/';
  final path = issue == null
      ? '${base}compile/'
      : '${base}issues/${issue['id']}/resolve/';
  if (session.workflow(path).pending != null) {
    await workflowAction(
      context,
      session,
      title: 'Compilation',
      path: path,
      resourcePath: base,
    );
    return;
  }
  if (initial.isEmpty && report['current_revision'] != null) {
    try {
      final current = await session.op.get(
        '${base}revisions/${report['current_revision']}/document/',
      );
      initial = object(
        object(object(current['snapshot'])['contribution_manifest'])['options'],
      );
    } on Object catch (error) {
      if (context.mounted) {
        showStudioMessage(context, ApiFailure.from(error).message);
      }
      return;
    }
    if (!context.mounted) return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CompilationDialog(
      session: session,
      report: report,
      issue: issue,
      initial: initial,
    ),
  );
}

class _CompilationDialog extends StatefulWidget {
  const _CompilationDialog({
    required this.session,
    required this.report,
    this.issue,
    required this.initial,
  });
  final EditorialSession session;
  final Json report, initial;
  final Json? issue;
  @override
  State<_CompilationDialog> createState() => _CompilationDialogState();
}

class _CompilationDialogState extends State<_CompilationDialog> {
  final start = TextEditingController(),
      end = TextEditingController(),
      scopeReason = TextEditingController(),
      scopeEvidence = TextEditingController(),
      orderingReason = TextEditingController(),
      resolutionReason = TextEditingController(),
      blockOrder = TextEditingController();
  List<Json> sources = [];
  final Map<String, Json> selected = {};
  final Map<String, String> excluded = {};
  final Map<String, Json> alignments = {};
  final List<Json> nonSpeech = [];
  Json? fresh;
  bool busy = true, customOrder = false;
  ApiFailure? failure;
  Json? frozenBody;
  String get base => '${editorialRoot}compiled-reports/${widget.report['id']}/';
  String get path => widget.issue == null
      ? '${base}compile/'
      : '${base}issues/${widget.issue!['id']}/resolve/';
  @override
  void initState() {
    super.initState();
    widget.session.op.cleanup.add(clear);
    widget.session.op.accessLost.add(clear);
    load();
  }

  void clear() {
    for (final c in controllers) {
      c.clear();
    }
    selected.clear();
    excluded.clear();
    alignments.clear();
    sources.clear();
    nonSpeech.clear();
    frozenBody = null;
    fresh = null;
    if (mounted) Navigator.pop(context);
  }

  List<TextEditingController> get controllers => [
    start,
    end,
    scopeReason,
    scopeEvidence,
    orderingReason,
    resolutionReason,
    blockOrder,
  ];
  @override
  void dispose() {
    widget.session.op.cleanup.remove(clear);
    widget.session.op.accessLost.remove(clear);
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    try {
      final report = await widget.session.op.get(base);
      final rows = await allEditorialPages(
        widget.session,
        '${editorialRoot}submissions/',
        query: {'proceeding': report['proceeding'], 'status': 'accepted'},
      );
      if (!mounted || widget.session.op.closed) return;
      setState(() {
        fresh = report;
        sources = rows;
        final initial = widget.initial;
        final choices = objects(initial['contributions']);
        for (final source in rows) {
          final id = source['id'] as String;
          final prior = choices.where((c) => c['submission'] == id).firstOrNull;
          if (choices.isEmpty || prior != null) {
            selected[id] = prior ?? {'submission': id};
          }
        }
        for (final v in objects(initial['excluded_submissions'])) {
          excluded[v['submission'] as String] = v['reason'] as String;
        }
        alignments.addAll(
          object(initial['alignment_resolutions'])
              .map((k, v) => MapEntry(k, object(v))),
        );
        nonSpeech.addAll(objects(initial['verified_non_speech']));
        final extent = initial['expected_extent'] as List?;
        if (extent != null) {
          start.text = '${extent[0]}';
          end.text = '${extent[1]}';
        }
        scopeReason.text = initial['scope_reason'] as String? ?? '';
        scopeEvidence.text = initial['scope_evidence'] as String? ?? '';
        orderingReason.text = initial['ordering_reason'] as String? ?? '';
        blockOrder.text = (initial['block_order'] as List? ?? []).join('\n');
        busy = false;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          failure = ApiFailure.from(e);
          busy = false;
        });
      }
    }
  }

  Future<void> sourceOptions(Json source) async {
    final id = source['id'] as String;
    final values = await editorialForm(
      context,
      op: widget.session.op,
      title: 'Select immutable source range',
      description: 'Use whole sources or explicit submitted block UUIDs/ranges in original order. Internal notes are always excluded. Inspect source blocks before choosing boundaries.',
      fields: [
        EditorialField(
          'block_start_id',
          'First included block UUID (optional)',
          required: false,
          value: selected[id]?['block_start_id'] ?? '',
        ),
        EditorialField(
          'block_end_id',
          'Last included block UUID (optional)',
          required: false,
          value: selected[id]?['block_end_id'] ?? '',
        ),
        EditorialField(
          'selection_reason',
          'Reason for selecting less than the whole source',
          required: false,
          lines: 2,
          value: selected[id]?['selection_reason'] ?? '',
        ),
        const EditorialField(
          'offset_ms',
          'Resolve unknown alignment (ms, optional)',
          integer: true,
          required: false,
        ),
        const EditorialField('reason', 'Alignment reason', required: false),
        const EditorialField('evidence', 'Alignment evidence', required: false),
      ],
      submit: (v) async => v,
    );
    if (values == null || !mounted) return;
    setState(() {
      selected[id] = {
        'submission': id,
        if (values['block_start_id'] != '')
          'block_start_id': values['block_start_id'],
        if (values['block_end_id'] != '')
          'block_end_id': values['block_end_id'],
        if (values['selection_reason'] != '')
          'selection_reason': values['selection_reason'],
      };
      if (values['offset_ms'] is int) {
        alignments[id] = {
          'offset_ms': values['offset_ms'],
          'reason': values['reason'],
          'evidence': values['evidence'],
        };
      }
    });
  }

  Future<void> addNonSpeech() async {
    final recording = await pickEditorialResource(
      context,
      title: 'Select evidence recording',
      path: 'proceedings/${widget.report['proceeding']}/recordings/',
    );
    if (recording == null || !mounted) return;
    final value = await editorialForm(
      context,
      op: widget.session.op,
      title: 'Verify a genuine non-speech interval',
      description: 'Confirm only after listening and checking the sitting evidence. This interval must lie inside an aligned selected source recording.',
      fields: const [
        EditorialField('start', 'Start (ms)', integer: true),
        EditorialField('end', 'End (ms)', integer: true),
        EditorialField('reason', 'Reason', lines: 2),
        EditorialField('evidence', 'Evidence', lines: 3),
      ],
      submit: (v) async => v,
      action: 'Confirm observed non-speech',
    );
    if (value != null && mounted) {
      setState(
        () => nonSpeech.add({
          'recording': recording['id'],
          'interval_ms': [value['start'], value['end']],
          'confirmed': true,
          'reason': value['reason'],
          'evidence': value['evidence'],
        }),
      );
    }
  }

  Future<void> compile() async {
    if (fresh == null) return;
    try {
      if (frozenBody == null) {
        if (selected.isEmpty) {
          throw const ApiFailure('Select at least one accepted contribution.');
        }
        final extent = start.text.isNotEmpty || end.text.isNotEmpty;
        if (extent &&
            (int.tryParse(start.text) == null ||
                int.tryParse(end.text) == null ||
                scopeReason.text.trim().isEmpty ||
                scopeEvidence.text.trim().isEmpty)) {
          throw const ApiFailure(
            'Establish both extent boundaries with a reason and evidence.',
          );
        }
        if (sources.any(
          (s) =>
              !selected.containsKey(s['id']) &&
              (excluded[s['id']] ?? '').trim().isEmpty,
        )) {
          throw const ApiFailure(
            'Give an explicit reason for each excluded accepted source.',
          );
        }
        if (widget.issue != null && resolutionReason.text.trim().isEmpty) {
          throw const ApiFailure(
            'Explain how this configuration resolves the original issue.',
          );
        }
        final options = <String, dynamic>{
          'contributions': selected.values.toList(),
          'excluded_submissions': [
            for (final source in sources.where(
              (s) => !selected.containsKey(s['id']),
            ))
              {'submission': source['id'], 'reason': excluded[source['id']]},
          ],
          if (extent) ...{
            'expected_extent': [int.parse(start.text), int.parse(end.text)],
            'scope_reason': scopeReason.text,
            'scope_evidence': scopeEvidence.text,
          },
          if (alignments.isNotEmpty) 'alignment_resolutions': alignments,
          if (nonSpeech.isNotEmpty) 'verified_non_speech': nonSpeech,
          if (customOrder)
            'contribution_order': sources
                .where((s) => selected.containsKey(s['id']))
                .map((s) => s['id'])
                .toList(),
          if (blockOrder.text.trim().isNotEmpty)
            'block_order': blockOrder.text
                .split(RegExp(r'[\s,]+'))
                .where((s) => s.isNotEmpty)
                .toList(),
          if (customOrder || blockOrder.text.trim().isNotEmpty)
            'ordering_reason': orderingReason.text,
        };
        frozenBody = {
          'expected_version': fresh!['version'],
          'client_operation_id': const Uuid().v4(),
          'options': options,
          if (widget.issue != null) ...{
            'action': 'resolve',
            'reason': resolutionReason.text,
          },
        };
      }
      setState(() {
        busy = true;
        failure = null;
      });
      await widget.session
          .workflow(path)
          .send(widget.session.op, path, frozenBody!);
      if (mounted) Navigator.pop(context);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          failure = ApiFailure.from(e);
          if ([400, 409, 413].contains(failure!.status)) frozenBody = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(
        widget.issue == null
            ? 'Compile the canonical report'
            : 'Resolve ${label(widget.issue!['issue_type'])}',
      ),
      content: SizedBox(
        width: 780,
        height: 620,
        child: AbsorbPointer(
          absorbing: busy || frozenBody != null,
          child: ListView(
            children: [
              const Text(
                'Django compiles exact accepted snapshots, orders content and evaluates coverage. Speech cannot be rewritten here.',
              ),
              if (busy) const LinearProgressIndicator(),
              if (failure != null) FailureNotice(failure!),
              if (frozenBody != null && !busy)
                const Text(
                  'Outcome unconfirmed. Retry the identical compilation request.',
                ),
              const SizedBox(height: 16),
              const SectionEyebrow('Accepted contributions'),
              for (var i = 0; i < sources.length; i++)
                Builder(
                  builder: (context) {
                    final s = sources[i], id = s['id'] as String;
                    return Column(
                      children: [
                        CheckboxListTile(
                          value: selected.containsKey(id),
                          title: Text(
                            'Submission ${s['submission_number']} · reporter ${s['submitted_by']}',
                          ),
                          subtitle: Text(
                            'Source revision ${s['working_revision_number']} · ${label(s['status'])}',
                          ),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              selected[id] = {'submission': id};
                            } else {
                              selected.remove(id);
                            }
                          }),
                        ),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () => evidenceDialog(
                                context,
                                'Immutable source blocks and metadata',
                                '${editorialRoot}submissions/$id/document/',
                                list: false,
                              ),
                              child: const Text('Inspect source'),
                            ),
                            if (selected.containsKey(id))
                              TextButton(
                                onPressed: () => sourceOptions(s),
                                child: const Text('Range & alignment'),
                              ),
                            if (customOrder) ...[
                              IconButton(
                                onPressed: i == 0
                                    ? null
                                    : () => setState(() {
                                        final previous = sources[i - 1];
                                        sources[i - 1] = s;
                                        sources[i] = previous;
                                      }),
                                icon: const Icon(Icons.arrow_upward),
                                tooltip: 'Move source earlier',
                              ),
                              IconButton(
                                onPressed: i == sources.length - 1
                                    ? null
                                    : () => setState(() {
                                        final next = sources[i + 1];
                                        sources[i + 1] = s;
                                        sources[i] = next;
                                      }),
                                icon: const Icon(Icons.arrow_downward),
                                tooltip: 'Move source later',
                              ),
                            ],
                          ],
                        ),
                        if (!selected.containsKey(id))
                          TextFormField(
                            initialValue: excluded[id],
                            decoration: const InputDecoration(
                              labelText: 'Required exclusion reason',
                            ),
                            onChanged: (v) => excluded[id] = v,
                          ),
                        if (selected.containsKey(id) &&
                            selected[id]!.length > 1)
                          Text(valueLabel(selected[id])),
                      ],
                    );
                  },
                ),
              const SizedBox(height: 20),
              const SectionEyebrow('Expected proceeding coverage'),
              TextField(
                controller: start,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Start (ms, optional)',
                ),
              ),
              TextField(
                controller: end,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'End (ms, optional)',
                ),
              ),
              TextField(
                controller: scopeReason,
                decoration: const InputDecoration(labelText: 'Scope reason'),
              ),
              TextField(
                controller: scopeEvidence,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Scope evidence'),
              ),
              const Text(
                'Without an explicit established extent, approval remains blocked. No duration is guessed.',
              ),
              SwitchListTile(
                value: customOrder,
                onChanged: (v) => setState(() => customOrder = v),
                title: const Text('Explicit source order'),
                subtitle: const Text('Preserve chronological consistency.'),
              ),
              TextField(
                controller: orderingReason,
                decoration: const InputDecoration(
                  labelText: 'Reason for explicit ordering',
                ),
              ),
              ExpansionTile(
                title: const Text('Interleave source blocks'),
                children: [
                  TextField(
                    controller: blockOrder,
                    minLines: 3,
                    maxLines: 7,
                    decoration: const InputDecoration(
                      labelText:
                          'Every submission_UUID:block_UUID token in order',
                      helperText: 'One token per line. Preserve order within each source.',
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: addNonSpeech,
                child: const Text('Add verified non-speech evidence'),
              ),
              for (final evidence in nonSpeech)
                ListTile(
                  title: Text(valueLabel(evidence)),
                  trailing: IconButton(
                    onPressed: () => setState(() => nonSpeech.remove(evidence)),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
              if (widget.issue != null)
                TextField(
                  controller: resolutionReason,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Required issue resolution reason',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: busy || failure?.status == 409 ? null : compile,
          child: Text(
            frozenBody == null
                ? 'Create immutable compilation revision'
                : 'Retry identical compilation',
          ),
        ),
      ],
    ),
  );
}

/// Fresh immutable source metadata supplements resource actions: the report
/// serializer alone does not advertise approval independence eligibility.
Future<Json> prepareApproval(EditorialSession session, String id) async {
  final base = '${editorialRoot}compiled-reports/$id/';
  final bootstrap = await session.op.get('bootstrap/');
  if (object(bootstrap['capabilities'])['approve'] != true) {
    throw const ApiFailure(
      'An explicit institutional approval grant is required.',
    );
  }
  final report = await session.op.get(base);
  if (!allows(report, 'request_approval_validation') ||
      (report['blockers'] as List? ?? []).isNotEmpty) {
    throw const ApiFailure(
      'Resolve the current report approval blockers before proceeding.',
    );
  }
  final revision = report['current_revision'];
  final document = await session.op.get('${base}revisions/$revision/document/');
  final snapshot = object(document['snapshot']);
  final sources = objects(object(snapshot['contribution_manifest'])['sources']);
  final actor = session.op.access().user.id;
  for (final source in sources) {
    final sid = source['submission_id'];
    final submitted = await session.op.get(
      '${editorialRoot}submissions/$sid/document/',
    );
    if ((object(object(submitted['snapshot'])['metadata'])['author_ids']
                as List? ??
            [])
        .contains(actor)) {
      throw const ApiFailure(
        'A contribution author cannot give final approval.',
      );
    }
    final reviews = await allEditorialPages(
      session,
      '${editorialRoot}reviews/',
      query: {'submission': sid},
    );
    if (reviews.any(
      (r) => r['status'] == 'accepted' && r['reviewer'] == actor,
    )) {
      throw const ApiFailure(
        'An accepting reviewer cannot approve this report.',
      );
    }
  }
  final finalReport = await session.op.get(base);
  if (finalReport['version'] != report['version'] ||
      finalReport['current_revision'] != revision) {
    throw const ApiFailure(
      'The report changed during validation. Refresh and inspect the new revision.',
    );
  }
  return {'report': report, 'document': document};
}

Future<void> approveExactReport(
  BuildContext context,
  EditorialSession session,
  String id,
) async {
  final base = '${editorialRoot}compiled-reports/$id/';
  final mutation = session.workflow('${base}approve/');
  if (mutation.pending != null) {
    await workflowAction(
      context,
      session,
      title: 'Final approval',
      path: '${base}approve/',
      resourcePath: base,
    );
    return;
  }
  try {
    final prepared = await prepareApproval(session, id);
    if (!context.mounted) return;
    final report = object(prepared['report']),
        document = object(prepared['document']),
        snapshot = object(object(prepared['document'])['snapshot']);
    await editorialForm(
      context,
      op: session.op,
      title: 'Approve this exact compiled revision',
      preview: ImmutableDocument(
        path: '${base}revisions/${document['revision_id']}/document/',
        compiled: true,
      ),
      description:
          '${titleOf(report)}\nImmutable revision ${document['revision_id']}\nSHA-256 ${document['checksum']}\n${valueLabel(snapshot['expected_coverage'])}\n${valueLabel(snapshot['actual_coverage'])}\n${objects(object(snapshot['contribution_manifest'])['sources']).length} accepted contributions.\nApproval is permanent in this workflow. It does not publish or generate a report.',
      fields: const [
        EditorialField('statement', 'Required approval statement', lines: 4),
      ],
      submit: (v) => mutation.send(
        session.op,
        '${base}approve/',
        mutation.pending?.body ??
            {
              'expected_version': report['version'],
              'client_operation_id': const Uuid().v4(),
              'compiled_revision_id': document['revision_id'],
              'checksum': document['checksum'],
              'statement': v['statement'],
            },
      ),
      action: 'Give final approval',
    );
  } on Object catch (error) {
    if (context.mounted) {
      showStudioMessage(context, ApiFailure.from(error).message);
    }
  }
}

Future<void> completeEditorialAssignment(
  BuildContext context,
  EditorialSession session,
  String proceeding,
  String assignment,
) async {
  try {
    final sources = await allEditorialPages(
      session,
      '${editorialRoot}submissions/',
      query: {'reporter_assignment': assignment},
    );
    if (!context.mounted) return;
    if (sources.isEmpty) {
      await performAction(
        context,
        session.op,
        'proceedings/$proceeding/assignments/$assignment/complete/',
        title: 'Complete individual assignment?',
        message: 'Completion is explicit. Django checks the current assignment lifecycle.',
      );
      return;
    }
    sources.sort((a, b) {
      final date = b['submitted_at'].toString().compareTo(
        a['submitted_at'].toString(),
      );
      return date == 0
          ? b['id'].toString().compareTo(a['id'].toString())
          : date;
    });
    final anchor = sources.first;
    await workflowAction(
      context,
      session,
      title: 'Complete institutional assignment',
      path:
          '${editorialRoot}proceedings/$proceeding/assignments/$assignment/complete/',
      resourcePath: '${editorialRoot}submissions/${anchor['id']}/',
      description: 'Django validates accepted coverage, unresolved required corrections and pending work. Whole-proceeding work needs an established unambiguous report extent. This action uses the newest submitted source version as its receipt.',
    );
  } on Object catch (error) {
    if (context.mounted) {
      showStudioMessage(context, ApiFailure.from(error).message);
    }
  }
}
