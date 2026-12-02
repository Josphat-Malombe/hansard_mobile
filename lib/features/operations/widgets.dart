import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import 'domain.dart';
import 'operations.dart';

class ResourcePane extends ConsumerStatefulWidget {
  const ResourcePane({
    super.key,
    required this.path,
    required this.builder,
    this.list = false,
    this.query = const {},
    this.poll = false,
  });
  final String path;
  final bool list, poll;
  final Json query;
  final Widget Function(BuildContext, ResourceController) builder;
  @override
  ConsumerState<ResourcePane> createState() => _ResourcePaneState();
}

class _ResourcePaneState extends ConsumerState<ResourcePane> {
  ResourceController? controller;
  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    if (controller?.op != op || controller?.path != widget.path) {
      controller?.dispose();
      controller = ResourceController(
        op,
        widget.path,
        query: widget.query,
        poll: widget.poll,
      );
      unawaited(Future.microtask(() => controller?.refresh(list: widget.list)));
    }
    return ListenableBuilder(
      listenable: controller!,
      builder: (context, _) {
        final c = controller!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (c.loading) const LinearProgressIndicator(minHeight: 2),
            if (c.failure != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: FailureNotice(
                  c.failure!,
                  onRetry: () => c.refresh(list: widget.list),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => c.refresh(list: widget.list),
                child: widget.builder(context, c),
              ),
            ),
          ],
        );
      },
    );
  }
}

class RecordRow extends StatelessWidget {
  const RecordRow(
    this.record, {
    super.key,
    this.onTap,
    this.subtitle,
    this.actions = const [],
    this.icon = Icons.description_outlined,
  });
  final Json record;
  final VoidCallback? onTap;
  final String? subtitle;
  final List<Widget> actions;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              onTap: onTap,
              leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
              title: Text(
                titleOf(record),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              subtitle: Text(
                subtitle ??
                    [
                      if (record['status'] != null) label(record['status']),
                      if (record['sitting_date'] != null)
                        dateLabel(record['sitting_date']),
                      if (record['classification'] != null)
                        label(record['classification']),
                    ].join(' · '),
              ),
              trailing: onTap == null
                  ? null
                  : const Icon(Icons.chevron_right_rounded, size: 20),
            ),
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: actions),
              ),
          ],
        ),
      ),
    ),
  );
}

class DetailFacts extends StatelessWidget {
  const DetailFacts(this.data, this.keys, {super.key});
  final Json data;
  final List<String> keys;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final key in keys)
            if (data[key] != null && data[key] != '')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionEyebrow(label(key)),
                    const SizedBox(height: 4),
                    SelectableText(valueLabel(data[key])),
                  ],
                ),
              ),
        ],
      ),
    ),
  );
}

String valueLabel(Object? value) {
  if (value is Map) {
    final map = object(value);
    return map.containsKey('name')
        ? titleOf(map)
        : map.entries
              .map((e) => '${label(e.key)}: ${valueLabel(e.value)}')
              .join('\n');
  }
  if (value is List) return value.map(valueLabel).join('\n');
  return value?.toString() ?? 'Not provided';
}

Widget pageBody(List<Widget> children) => ListView(
  physics: const AlwaysScrollableScrollPhysics(),
  padding: const EdgeInsets.all(24),
  children: children,
);
Widget pageHeading(
  BuildContext context,
  String title, {
  String? description,
  List<Widget> actions = const [],
}) => Padding(
  padding: const EdgeInsets.only(bottom: 20),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.headlineMedium),
      if (description != null) ...[
        const SizedBox(height: 8),
        Text(description, style: Theme.of(context).textTheme.bodyMedium),
      ],
      if (actions.isNotEmpty) ...[
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    ],
  ),
);
Widget pageMore(ResourceController c) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 16),
  child: Column(
    children: [
      Text(
        '${c.items.length} of ${c.count}',
        style: const TextStyle(fontSize: 12),
      ),
      if (c.next != null)
        TextButton(
          onPressed: c.loading
              ? null
              : () => c.refresh(list: true, append: true),
          child: const Text('Load more'),
        ),
    ],
  ),
);
String? resourceRoute(Json item, {bool compiledAccess = false}) {
  final id = item['resource_id'] ?? item['id'];
  return switch (item['resource_type']) {
    'proceeding' => '/proceedings/$id',
    'recording' => '/recordings/$id',
    'raw_transcript' => '/transcripts/$id',
    'member' => '/directory/members/$id',
    'committee' => '/directory/committees/$id',
    'working_transcript' => '/editorial/working/$id',
    'submission' => '/editorial/submissions/$id',
    'review' => '/review/$id',
    'approved_report' =>
      compiledAccess ? '/editorial/compiled/$id' : '/reports',
    'publication' || 'document_export' => '/reports',
    _ =>
      item['proceeding'] != null ? '/proceedings/${item['proceeding']}' : null,
  };
}

void openResource(BuildContext context, Json item) {
  final op = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(operationsProvider);
  final route = resourceRoute(
    item,
    compiledAccess: op?.access().has('editorial.view_compiledreport') ?? false,
  );
  if (route != null) context.go(route);
}

Future<void> performAction(
  BuildContext context,
  Operations op,
  String path, {
  Json body = const {},
  String method = 'POST',
  String title = 'Confirm action',
  String message = 'Continue with this action?',
  VoidCallback? onSuccess,
}) async {
  if (!await confirmAction(
    context,
    title: title,
    message: message,
    action: 'Continue',
  )) {
    return;
  }
  try {
    await op.mutate(path, body, method: method);
    if (context.mounted) {
      showStudioMessage(context, 'Action completed.');
      onSuccess?.call();
    }
  } on Object catch (error) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Action could not be completed'),
          content: FailureNotice(ApiFailure.from(error)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }
  }
}
