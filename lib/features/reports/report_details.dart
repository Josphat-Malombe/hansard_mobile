import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../editorial/editorial_controller.dart';
import '../editorial/editorial_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';
import 'document_service.dart';
import 'reports_screens.dart';

class ExportDetailScreen extends ConsumerStatefulWidget {
  const ExportDetailScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ExportDetailScreen> createState() => _ExportDetailState();
}

class _ExportDetailState extends ConsumerState<ExportDetailScreen> {
  int revision = 0;
  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    final session = ref.watch(editorialSessionProvider);
    if (op == null || session == null) return const SizedBox.shrink();
    final base = 'reports/exports/${widget.id}/';
    return ResourcePane(
      key: ValueKey(revision),
      path: base,
      poll: true,
      builder: (context, c) {
        final export = c.detail;
        if (export == null) return pageBody([]);
        final job = object(export['job']);
        return pageBody([
          pageHeading(
            context,
            titleOf(object(export['metadata_snapshot'])),
            description:
                '${label(export['export_type'])} document · ${label(job['status'])}',
            actions: [
              for (final action in ['retry', 'cancel'])
                if (allows(export, action))
                  OutlinedButton(
                    onPressed: () async {
                      await workflowAction(
                        context,
                        session,
                        title: '${label(action)} generation',
                        path: '$base$action/',
                        resourcePath: base,
                        loadResource: () async =>
                            object((await op.get(base))['job']),
                        permittedAction: action,
                        description: 'Completed formats remain available. This action applies to the current generation job.',
                      );
                      if (mounted) setState(() => revision++);
                    },
                    child: Text(label(action)),
                  ),
            ],
          ),
          if (job['progress'] is num)
            LinearProgressIndicator(
              value: ((job['progress'] as num) / 100).clamp(0, 1),
            ),
          if (job['status'] == 'partial')
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Some formats are ready. Successful documents remain available while failed formats can be retried.',
              ),
            ),
          DetailFacts(export, [
            'source_revision_number',
            'source_checksum',
            'requested_formats',
            'available_formats',
            'created_at',
          ]),
          DetailFacts(job, [
            'current_step',
            'attempt_count',
            'max_attempts',
            'error_message',
            'format_errors',
          ]),
          const SizedBox(height: 16),
          const SectionEyebrow('Generated artifacts'),
          SizedBox(
            height: 420,
            child: ResourcePane(
              path: '${base}documents/',
              list: true,
              key: ValueKey('${job['status']}:${export['available_formats']}'),
              builder: (context, docs) => pageBody([
                if (docs.items.isEmpty && !docs.loading)
                  const Text(
                    'No activated document yet. Generation acceptance is not completion.',
                  ),
                for (final doc in docs.items)
                  RecordRow(
                    {...doc, 'title': doc['safe_filename']},
                    subtitle:
                        '${doc['format']} · ${doc['file_size']} bytes · ${dateLabel(doc['created_at'])}',
                    onTap: () => context.go('/reports/documents/${doc['id']}'),
                  ),
                pageMore(docs),
              ]),
            ),
          ),
        ]);
      },
    );
  }
}

class DocumentDetailScreen extends ConsumerStatefulWidget {
  const DocumentDetailScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<DocumentDetailScreen> createState() => _DocumentDetailState();
}

class _DocumentDetailState extends ConsumerState<DocumentDetailScreen> {
  ApiFailure? failure;
  @override
  Widget build(BuildContext context) {
    final service = ref.watch(documentsProvider);
    final session = ref.watch(editorialSessionProvider);
    if (service == null || session == null) return const SizedBox.shrink();
    final key = 'document:${widget.id}';
    return ResourcePane(
      path: 'reports/documents/${widget.id}/',
      builder: (context, c) {
        final doc = c.detail;
        if (doc == null) return pageBody([]);
        return ListenableBuilder(
          listenable: service,
          builder: (context, _) => pageBody([
            pageHeading(
              context,
              doc['safe_filename'] as String? ?? 'Generated document',
              actions: [
                if (doc['format'] == 'pdf')
                  FilledButton.icon(
                    onPressed: () =>
                        context.go('/reports/documents/${widget.id}/preview'),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Read PDF'),
                  ),
                if (session.op.access().has('reports.download_document'))
                  OutlinedButton(
                    onPressed: service.tokens.containsKey(key)
                        ? null
                        : () async {
                            try {
                              await service.download(widget.id);
                              if (mounted) setState(() => failure = null);
                            } on Object catch (e) {
                              if (mounted) {
                                setState(() => failure = ApiFailure.from(e));
                              }
                            }
                          },
                    child: const Text('Download privately'),
                  ),
                if (doc['format'] == 'pdf' &&
                    session.op.access().can('publish'))
                  TextButton(
                    onPressed: () => publishDocument(context, session, doc),
                    child: const Text('Prepare publication'),
                  ),
              ],
            ),
            if (failure != null) FailureNotice(failure!),
            DetailFacts(doc, [
              'format',
              'file_size',
              'page_count',
              'created_at',
              'generation_version',
              'checksum',
            ]),
            if (service.tokens.containsKey(key)) ...[
              LinearProgressIndicator(value: service.progress[key]),
              TextButton(
                onPressed: () => service.cancel(key),
                child: const Text('Cancel download'),
              ),
            ],
            if (service.files.containsKey(key)) ...[
              const Text(
                'Downloaded into private application storage for this authorized session.',
              ),
              TextButton(
                onPressed: () => service.release(service.files[key]!),
                child: const Text('Remove private download'),
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'External saving, sharing and printing are unavailable because a distribution policy has not been established. Private files are removed on logout and access revocation.',
              ),
            ),
            TextButton(
              onPressed: () =>
                  context.go('/reports/exports/${doc['report_export']}'),
              child: const Text('Source export and exact revision'),
            ),
          ]),
        );
      },
    );
  }
}

Future<void> publishDocument(
  BuildContext context,
  EditorialSession session,
  Json document,
) async {
  try {
    final op = session.op;
    final export = await op.get(
      'reports/exports/${document['report_export']}/',
    );
    if (export['export_type'] != 'approved') {
      throw const ApiFailure(
        'Only a generated approved PDF is eligible for publication.',
      );
    }
    final sources = await reportPages(
      op,
      'reports/approved-sources/',
      query: {'proceeding': export['proceeding']},
    );
    final source = sources
        .where(
          (s) =>
              s['compiled_report_revision'] ==
              export['compiled_report_revision'],
        )
        .first;
    final capabilities = await op.get('reports/capabilities/');
    if (!context.mounted) return;
    final mutation = session.workflow('reports/publications/');
    if (mutation.pending != null) {
      await workflowAction(
        context,
        session,
        title: 'publication',
        path: 'reports/publications/',
        resourcePath: 'reports/',
      );
      return;
    }
    final result = await editorialForm(
      context,
      op: op,
      title: 'Publish this approved PDF',
      description:
          '${source['title']}\nApproval ${source['approval_id']}\nSource SHA-256 ${source['checksum']}\nPDF SHA-256 ${document['checksum']}\nPrivate publication requires authenticated proceeding access and creates no public link.',
      fields: [
        const EditorialField(
          'publication_reference',
          'Authorized publication reference',
        ),
        const EditorialField(
          'reference_provenance',
          'Release register / authority',
        ),
        EditorialField('title', 'Archive title', value: source['title']),
        EditorialField(
          'visibility',
          'Release intent',
          value: 'private',
          choices: {
            'private': 'Private authenticated archive',
            if (capabilities['institutional_distribution_enabled'] == true &&
                object(
                      capabilities['explicit_distribution'],
                    )['institutional'] ==
                    true)
              'institutional': 'Institutional (authenticated)',
            if (capabilities['public_release_intent_enabled'] == true &&
                object(
                      capabilities['explicit_distribution'],
                    )['public_intent'] ==
                    true &&
                object(source['metadata'])['classification'] == 'public_source')
              'public_intent': 'Public release intent (authenticated)',
          },
        ),
      ],
      action: 'Confirm publication',
      submit: (v) => mutation.send(op, 'reports/publications/', {
        'compiled_report': source['compiled_report'],
        'compiled_report_revision': source['compiled_report_revision'],
        'source_checksum': source['checksum'],
        'document': document['id'],
        'document_checksum': document['checksum'],
        'publication_reference': v['publication_reference'],
        'visibility': v['visibility'],
        'release_metadata': {
          'title': v['title'],
          'reference_provenance': v['reference_provenance'],
        },
        'expected_version': source['report_version'],
        'client_operation_id':
            mutation.pending?.body['client_operation_id'] ?? const Uuid().v4(),
      }),
    );
    if (result != null && context.mounted) {
      context.go('/reports/publications/${result['id']}');
    }
  } on Object catch (e) {
    if (context.mounted) showStudioMessage(context, ApiFailure.from(e).message);
  }
}

class PublicationDetailScreen extends ConsumerStatefulWidget {
  const PublicationDetailScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<PublicationDetailScreen> createState() =>
      _PublicationDetailState();
}

class _PublicationDetailState extends ConsumerState<PublicationDetailScreen> {
  int revision = 0;
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(editorialSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final path = 'reports/publications/${widget.id}/';
    return ResourcePane(
      key: ValueKey(revision),
      path: path,
      builder: (context, c) {
        final data = c.detail;
        if (data == null) return pageBody([]);
        return pageBody([
          pageHeading(
            context,
            object(data['release_metadata'])['title'] as String? ??
                'Studio publication',
            description:
                '${data['publication_reference']} · ${label(data['status'])} · ${label(data['visibility'])}',
            actions: [
              if (allows(data, 'download'))
                FilledButton(
                  onPressed: () =>
                      context.go('/reports/publications/${widget.id}/preview'),
                  child: const Text('Read published PDF'),
                ),
              if (allows(data, 'withdraw'))
                OutlinedButton(
                  onPressed: () async {
                    await workflowAction(
                      context,
                      session,
                      title: 'Withdraw publication',
                      path: '${path}withdraw/',
                      resourcePath: path,
                      permittedAction: 'withdraw',
                      description: 'Withdrawal stops new publication-derived delivery. Approved source evidence remains intact. Previously downloaded files and unexpired signed URLs cannot necessarily be recalled.',
                      fields: const [
                        EditorialField(
                          'reason',
                          'Required withdrawal reason',
                          lines: 3,
                        ),
                      ],
                    );
                    if (mounted) setState(() => revision++);
                  },
                  child: const Text('Withdraw'),
                ),
            ],
          ),
          DetailFacts(data, [
            'publication_reference',
            'status',
            'visibility',
            'compiled_report_revision',
            'approval',
            'document_checksum',
            'published_at',
            'withdrawn_at',
            'withdrawal_reason',
          ]),
          if (data['status'] == 'withdrawn')
            const Text(
              'This publication is withdrawn. Historical source and approval evidence are preserved.',
            ),
        ]);
      },
    );
  }
}
