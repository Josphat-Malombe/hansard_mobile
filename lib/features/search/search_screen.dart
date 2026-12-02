import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/widgets.dart';

class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key});
  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final search = TextEditingController();
  Timer? debounce;
  String term = '', category = '';
  @override
  void dispose() {
    search.dispose();
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pageHeading(
              context,
              'Search your workspace',
              description:
                  'Search only records available with your current access.',
            ),
            StudioSearchField(
              controller: search,
              hint: 'At least two characters',
              onChanged: (v) {
                debounce?.cancel();
                debounce = Timer(const Duration(milliseconds: 350), () {
                  if (mounted) setState(() => term = v.trim());
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: category,
              decoration: const InputDecoration(labelText: 'Result category'),
              items: [
                for (final value in [
                  '',
                  'proceeding',
                  'recording',
                  'raw_transcript',
                  'working_transcript',
                  'member',
                  'committee',
                  'approved_report',
                  'publication',
                  'document_export',
                ])
                  DropdownMenuItem(
                    value: value,
                    child: Text(
                      value.isEmpty ? 'All supported records' : label(value),
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => category = v ?? ''),
            ),
          ],
        ),
      ),
      Expanded(
        child: term.length < 2
            ? const StudioEmptyState(
                icon: Icons.search,
                title: 'Find the record you need',
                description: 'Search proceeding titles, audio, authorized transcript content and parliamentary references.',
              )
            : term.length > 120
            ? const Center(child: Text('Use no more than 120 characters.'))
            : ResourcePane(
                key: ValueKey('$term:$category'),
                path: 'search/',
                query: {
                  'q': term,
                  if (category.isNotEmpty) 'resource_type': category,
                },
                list: true,
                builder: (context, c) => pageBody([
                  if (c.items.isEmpty && !c.loading)
                    const Text('No matching records.'),
                  for (final item in c.items)
                    RecordRow(
                      item,
                      subtitle:
                          '${label(item['resource_type'])} · ${label(item['status'])}\n${item['excerpt'] ?? ''}',
                      onTap: () => openResource(context, item),
                    ),
                  pageMore(c),
                ]),
              ),
      ),
    ],
  );
}

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});
  @override
  Widget build(BuildContext context) => ResourcePane(
    path: 'activity/',
    list: true,
    builder: (context, c) => pageBody([
      pageHeading(
        context,
        'Workspace activity',
        description: 'Operational events supplied by the server; this is not an administrative audit trail.',
      ),
      if (c.items.isEmpty && !c.loading) const Text('No activity available.'),
      for (final item in c.items)
        RecordRow(
          {...item, 'title': label(item['event'])},
          subtitle:
              '${label(item['status'])} · ${dateLabel(item['occurred_at'])}',
          onTap: () => openResource(context, item),
        ),
      pageMore(c),
    ]),
  );
}

class DirectoryDetailScreen extends StatelessWidget {
  const DirectoryDetailScreen({
    super.key,
    required this.kind,
    required this.id,
  });
  final String kind, id;
  @override
  Widget build(BuildContext context) => ResourcePane(
    path: 'parliament/$kind/$id/',
    builder: (context, c) => pageBody([
      if (c.detail != null) ...[
        pageHeading(context, titleOf(c.detail!)),
        DetailFacts(
          c.detail!,
          kind == 'members'
              ? [
                  'full_name',
                  'preferred_name',
                  'honorific',
                  'identity',
                  'official_profile_url',
                ]
              : [
                  'name',
                  'short_name',
                  'category',
                  'houses',
                  'parliamentary_term',
                  'mandate',
                  'start_date',
                  'end_date',
                  'source_url',
                ],
        ),
      ],
    ]),
  );
}
