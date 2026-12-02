import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/forms.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';

class ArchiveScreen extends ConsumerStatefulWidget {
  const ArchiveScreen({super.key});
  @override
  ConsumerState<ArchiveScreen> createState() => _ArchiveState();
}

class _ArchiveState extends ConsumerState<ArchiveScreen> {
  final search = TextEditingController();
  Timer? debounce;
  String term = '', kind = 'published';
  Json filters = {};
  @override
  void dispose() {
    search.dispose();
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pageHeading(
                context,
                'Parliamentary library',
                description: 'An authenticated archive of exact generated and published documents.',
                actions: [
                  TextButton.icon(
                    onPressed: () async {
                      final result = await showDialog<Json>(
                        context: context,
                        builder: (_) =>
                            ArchiveFiltersDialog(op: op, initial: filters),
                      );
                      if (result != null && mounted) {
                        setState(() => filters = result);
                      }
                    },
                    icon: const Icon(Icons.tune),
                    label: const Text('Filters'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final item in [
                    'published',
                    if (op.access().has('reports.generate_draft')) 'personal',
                    if (op.access().has('reports.view_approved_source'))
                      'approved',
                  ])
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: kind == item,
                      onSelected: (_) => setState(() => kind = item),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              StudioSearchField(
                controller: search,
                hint: 'Find a title or publication reference',
                onChanged: (v) {
                  debounce?.cancel();
                  debounce = Timer(const Duration(milliseconds: 350), () {
                    if (mounted) setState(() => term = v.trim());
                  });
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: ResourcePane(
            key: ValueKey('$kind:$term:$filters'),
            path: 'reports/archive/',
            list: true,
            query: {'kind': kind, if (term.isNotEmpty) 'q': term, ...filters},
            builder: (context, c) => pageBody([
              if (c.items.isEmpty && !c.loading)
                const StudioEmptyState(
                  icon: Icons.local_library_outlined,
                  title: 'The library is clear',
                  description: 'Change your filters or return after eligible documents have been generated.',
                ),
              for (final row in c.items)
                RecordRow(
                  row,
                  icon: Icons.menu_book_outlined,
                  subtitle:
                      '${dateLabel(row['sitting_date'])} · ${label(row['kind'])} · ${row['format']}\n${row['publication_reference'] ?? ''}',
                  onTap: () => context.go(
                    kind == 'published'
                        ? '/reports/publications/${row['id']}'
                        : '/reports/documents/${row['document']}',
                  ),
                ),
              pageMore(c),
            ]),
          ),
        ),
      ],
    );
  }
}

class ArchiveFiltersDialog extends StatefulWidget {
  const ArchiveFiltersDialog({
    super.key,
    required this.op,
    required this.initial,
  });
  final Operations op;
  final Json initial;
  @override
  State<ArchiveFiltersDialog> createState() => _ArchiveFiltersState();
}

class _ArchiveFiltersState extends State<ArchiveFiltersDialog> {
  late Json filters = Map.from(widget.initial);
  final controls = <String, TextEditingController>{};
  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Library filters'),
    content: SizedBox(
      width: 450,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in {
              'house': 'houses',
              'parliamentary_term': 'terms',
              'parliamentary_session': 'sessions',
              'committee': 'committees',
            }.entries)
              ListTile(
                title: Text(label(entry.key)),
                subtitle: Text(
                  filters['${entry.key}_label']?.toString() ?? 'Any',
                ),
                trailing: const Icon(Icons.search),
                onTap: () async {
                  final result = await showDialog<Json>(
                    context: context,
                    builder: (_) =>
                        ReferencePicker(op: widget.op, kind: entry.value),
                  );
                  if (result != null && mounted) {
                    setState(() {
                      filters[entry.key] = result['id'];
                      filters['${entry.key}_label'] = titleOf(result);
                    });
                  }
                },
              ),
            for (final field in [
              'date_from',
              'date_to',
              'report_type',
              'proceeding_type',
            ])
              TextField(
                controller: controls.putIfAbsent(
                  field,
                  () => TextEditingController(
                    text: filters[field]?.toString() ?? '',
                  ),
                ),
                decoration: InputDecoration(
                  labelText: label(field),
                  helperText: field.startsWith('date')
                      ? 'YYYY-MM-DD'
                      : 'Exact server type',
                ),
                onChanged: (v) => filters[field] = v.trim(),
              ),
            if (widget.op.access().has('reports.view_withdrawn_publications'))
              SwitchListTile(
                title: const Text('Withdrawn publication history'),
                value: filters['publication_status'] == 'withdrawn',
                onChanged: (v) => setState(
                  () => filters['publication_status'] = v ? 'withdrawn' : null,
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, <String, dynamic>{}),
        child: const Text('Reset'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          for (final e in filters.entries)
            if (!e.key.endsWith('_label') && e.value != null && e.value != '')
              e.key: e.value,
        }),
        child: const Text('Apply'),
      ),
    ],
  );
}
