import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../editorial/editorial_controller.dart';
import '../editorial/editorial_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';

Future<List<Json>> reportPages(
  Operations op,
  String path, {
  Json query = const {},
}) async {
  var page = await op.page(path, query: query);
  final rows = [...page.items];
  while (page.next != null) {
    page = await op.page(page.next!);
    rows.addAll(page.items);
  }
  return rows;
}

Future<Json?> selectReportRecord(
  BuildContext context,
  String title,
  String path, {
  Json query = const {},
}) => showDialog<Json>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 560,
      height: 430,
      child: ResourcePane(
        path: path,
        query: query,
        list: true,
        builder: (context, c) => pageBody([
          if (c.items.isEmpty && !c.loading)
            const Text('No eligible records available.'),
          for (final row in c.items)
            RecordRow(
              {
                ...row,
                'title':
                    row['name'] ??
                    row['title'] ??
                    'Version ${row['version_number']}',
              },
              subtitle:
                  '${label(row['status'] ?? row['family'])}${row['version_number'] == null ? '' : ' · Version ${row['version_number']}'}',
              onTap: () => Navigator.pop(context, row),
            ),
          pageMore(c),
        ]),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  ),
);

class ReportsWorkspaceScreen extends ConsumerStatefulWidget {
  const ReportsWorkspaceScreen({
    super.key,
    this.proceeding,
    this.working,
    this.initialTab = 'exports',
  });
  final String? proceeding, working;
  final String initialTab;
  @override
  ConsumerState<ReportsWorkspaceScreen> createState() =>
      _ReportsWorkspaceState();
}

class _ReportsWorkspaceState extends ConsumerState<ReportsWorkspaceScreen> {
  late String tab = widget.initialTab;
  final search = TextEditingController();
  Timer? debounce;
  String term = '';
  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    final session = ref.watch(editorialSessionProvider);
    if (op == null || session == null) return const SizedBox.shrink();
    final tabs = [
      'exports',
      if (op.access().has('reports.view_approved_source')) 'approved sources',
      if (op.access().has('reports.view_reporttemplate')) 'templates',
      if (op.access().hasAll([
        'reports.view_publication',
        'reports.access_archive',
      ]))
        'publications',
    ];
    if (!tabs.contains(tab)) tab = tabs.first;
    final path = switch (tab) {
      'approved sources' => 'reports/approved-sources/',
      'templates' => 'reports/templates/',
      'publications' => 'reports/publications/',
      _ => 'reports/exports/',
    };
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pageHeading(
                context,
                'Document studio',
                description: 'Exact source documents. Publication is a separate decision.',
                actions: [
                  if (op.access().has('reports.generate_draft'))
                    FilledButton.icon(
                      onPressed: () async {
                        final selected = widget.working == null
                            ? await selectReportRecord(
                                context,
                                'Choose a working transcript',
                                'editorial/working-transcripts/',
                                query: {
                                  if (widget.proceeding != null)
                                    'proceeding': widget.proceeding,
                                },
                              )
                            : null;
                        final id = widget.working ?? selected?['id'] as String?;
                        if (id != null && context.mounted) {
                          await generateDocument(
                            context,
                            session,
                            workingId: id,
                          );
                        }
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Generate draft'),
                    ),
                  if (op.access().has('reports.access_archive'))
                    TextButton(
                      onPressed: () => context.go('/archive'),
                      child: const Text('Open archive'),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final item in tabs)
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: tab == item,
                      onSelected: (_) => setState(() => tab = item),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (tab != 'templates')
                StudioSearchField(
                  controller: search,
                  hint: 'Search document titles and references',
                  onChanged: (value) {
                    debounce?.cancel();
                    debounce = Timer(const Duration(milliseconds: 350), () {
                      if (mounted) setState(() => term = value.trim());
                    });
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: ResourcePane(
            key: ValueKey('$tab:$term'),
            path: path,
            list: true,
            poll: tab == 'exports',
            query: {
              if (widget.proceeding != null) 'proceeding': widget.proceeding,
              if (term.isNotEmpty && tab != 'templates') 'q': term,
            },
            builder: (context, c) => pageBody([
              if (c.items.isEmpty && !c.loading)
                const StudioEmptyState(
                  icon: Icons.description_outlined,
                  title: 'No documents here yet',
                  description:
                      'Eligible records appear here with your current access.',
                ),
              for (final row in c.items)
                RecordRow(
                  {
                    ...row,
                    'title':
                        row['title'] ??
                        object(row['metadata_snapshot'])['title'] ??
                        row['name'] ??
                        'Document export',
                    'status': row['status'] ?? object(row['job'])['status'],
                  },
                  subtitle: tab == 'approved sources'
                      ? 'Approved immutable source · ${dateLabel(object(row['metadata'])['sitting_date'])}'
                      : tab == 'exports'
                      ? '${label(row['export_type'])} · ${label(object(row['job'])['status'])} · Available: ${(row['available_formats'] as List? ?? []).join(', ')}'
                      : tab == 'templates'
                      ? '${label(row['family'])} · Finalized versions'
                      : '${row['publication_reference']} · ${label(row['status'])}',
                  onTap: () async {
                    if (tab == 'approved sources') {
                      await generateDocument(context, session, approved: row);
                    } else if (tab == 'templates') {
                      await templateVersions(context, row);
                    } else {
                      context.go(
                        '/reports/${tab == 'publications' ? 'publications' : 'exports'}/${row['id']}',
                      );
                    }
                  },
                ),
              pageMore(c),
            ]),
          ),
        ),
      ],
    );
  }
}

Future<void> templateVersions(BuildContext context, Json template) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titleOf(template)),
        content: SizedBox(
          width: 570,
          height: 450,
          child: ResourcePane(
            path: 'reports/templates/${template['id']}/versions/',
            list: true,
            builder: (context, c) => pageBody([
              for (final version in c.items) ...[
                Text(
                  'Finalized version ${version['version_number']}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                DetailFacts(version, [
                  'finalized_at',
                  'layout',
                  'typography',
                  'cover',
                  'disclaimers',
                  'applicability_snapshot',
                  'configuration_checksum',
                ]),
                const Divider(),
              ],
              pageMore(c),
            ]),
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

Future<void> generateDocument(
  BuildContext context,
  EditorialSession session, {
  String? workingId,
  Json? approved,
}) async {
  final op = session.op;
  try {
    Json source;
    final draft = workingId != null;
    if (draft) {
      final editor = session.editors[workingId];
      if (editor != null && !await editor.flush()) {
        throw const ApiFailure(
          'Save or reconcile pending edits before generating a draft.',
        );
      }
      source = await op.get('editorial/working-transcripts/$workingId/');
      final recording = await op.get('recordings/${source['recording']}/');
      source = {...source, 'proceeding': recording['proceeding']};
    } else {
      final sources = await reportPages(op, 'reports/approved-sources/');
      source = sources
          .where(
            (row) => row['compiled_report'] == approved!['compiled_report'],
          )
          .first;
    }
    final capabilities = await op.get('reports/capabilities/');
    if (!context.mounted) return;
    final template = await selectReportRecord(
      context,
      'Choose a finalized template',
      'reports/templates/',
      query: {
        if (source['proceeding'] != null) 'proceeding': source['proceeding'],
      },
    );
    if (template == null || !context.mounted) return;
    final version = await selectReportRecord(
      context,
      'Choose template version',
      'reports/templates/${template['id']}/versions/',
    );
    if (version == null || !context.mounted) return;
    final result = await editorialForm(
      context,
      op: op,
      title: draft
          ? 'Generate an unofficial draft'
          : 'Generate approved documents',
      description:
          '${titleOf(source)}\n${draft ? 'Working revision ${source['revision_number']}. This does not submit or approve the draft.' : 'Exact approved revision ${source['compiled_report_revision']}\nSHA-256 ${source['checksum']}'}\n${titleOf(template)} · Version ${version['version_number']}\n${capabilities['pdf_available'] == true ? 'PDF conversion is available.' : 'PDF conversion is unavailable; Word remains available.'}',
      fields: [
        EditorialField(
          'formats',
          'Output formats',
          value: capabilities['pdf_available'] == true ? 'both' : 'docx',
          choices: {
            'docx': 'Word (.docx)',
            if (capabilities['pdf_available'] == true) ...{
              'pdf': 'PDF',
              'both': 'Word and PDF',
            },
          },
        ),
        const EditorialField('volume', 'Volume (if assigned)', required: false),
        const EditorialField(
          'report_number',
          'Report number (if assigned)',
          required: false,
        ),
        const EditorialField(
          'numbering_provenance',
          'Numbering authority / provenance',
          required: false,
        ),
      ],
      submit: (values) => op.create(
        'report-export:${draft ? workingId : source['compiled_report_revision']}',
        'reports/exports/',
        {
          'export_type': draft ? 'draft' : 'approved',
          if (draft) ...{
            'working_transcript': workingId,
            'expected_revision': source['revision_number'],
          } else ...{
            'compiled_report_revision': source['compiled_report_revision'],
            'source_checksum': source['checksum'],
          },
          'template_version': version['id'],
          'formats': values['formats'] == 'both'
              ? ['docx', 'pdf']
              : [values['formats']],
          'options': {'include_cover': true},
          'metadata': {
            for (final key in [
              'volume',
              'report_number',
              'numbering_provenance',
            ])
              if (values[key]?.toString().trim().isNotEmpty ?? false)
                key: values[key],
          },
        },
      ),
      action: 'Generate',
    );
    if (result != null && context.mounted) {
      context.go('/reports/exports/${result['id']}');
    }
  } on Object catch (error) {
    if (context.mounted) {
      showStudioMessage(context, ApiFailure.from(error).message);
    }
  }
}
