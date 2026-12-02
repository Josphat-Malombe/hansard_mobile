import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../operations/widgets.dart';

class OperationalDashboard extends ConsumerWidget {
  const OperationalDashboard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final op = ref.watch(operationsProvider);
    if (op == null) return const SizedBox.shrink();
    final user = op.access().user;
    return ResourcePane(
      path: 'dashboard/',
      builder: (context, c) {
        final sections = object(c.detail?['sections']);
        return pageBody([
          const SectionEyebrow('Your parliamentary workspace'),
          const SizedBox(height: 12),
          pageHeading(
            context,
            'Welcome, ${user.firstName.isEmpty ? user.displayName : user.firstName}.',
            description: nairobiToday(),
            actions: [
              OutlinedButton.icon(
                onPressed: () => context.go('/search'),
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Search workspace'),
              ),
              if (op.access().sections.contains('reporter') &&
                  op.access().has('proceedings.view_reporterassignment'))
                OutlinedButton.icon(
                  onPressed: () => context.go('/my-work'),
                  icon: const Icon(Icons.task_alt_outlined, size: 18),
                  label: const Text('My assignments'),
                ),
              TextButton(
                onPressed: () => context.go('/activity'),
                child: const Text('Activity'),
              ),
              if (op.access().has('editorial.view_workingtranscript'))
                TextButton.icon(
                  onPressed: () => context.go('/editorial'),
                  icon: const Icon(Icons.edit_note),
                  label: const Text('Resume editorial work'),
                ),
              if (op.access().can('review') &&
                  op.access().has('editorial.view_review'))
                TextButton.icon(
                  onPressed: () => context.go('/review'),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Review queue'),
                ),
              if (op.access().has('editorial.view_compiledreport'))
                TextButton.icon(
                  onPressed: () => context.go('/editorial?tab=compilation'),
                  icon: const Icon(Icons.library_books_outlined),
                  label: const Text('Compilation & approval'),
                ),
            ],
          ),
          if (sections.isEmpty && !c.loading)
            const StudioEmptyState(
              icon: Icons.space_dashboard_outlined,
              title: 'Your workspace is clear',
              description: 'No operational dashboard sections are available with your current permissions.',
            ),
          for (final section in sections.entries) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: SectionEyebrow('${label(section.key)} workspace'),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final count in object(
                  object(section.value)['counts'],
                ).entries)
                  SizedBox(
                    width: 230,
                    child: InkWell(
                      onTap: () => context.go(_countRoute(count.key)),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              color: Theme.of(context).colorScheme.secondary,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${count.value}',
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                            Text(
                              label(count.key),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Resume work', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final row in objects(object(section.value)['recent']))
              RecordRow(
                row,
                subtitle:
                    '${label(row['resource_type'])} · ${label(row['status'])} · ${dateLabel(row['updated_at'])}',
                onTap: () => openResource(context, row),
              ),
          ],
          const SizedBox(height: 24),
          const SectionEyebrow('Recent activity'),
          const SizedBox(height: 12),
          SizedBox(
            height: 310,
            child: ResourcePane(
              path: 'activity/',
              list: true,
              builder: (context, activity) => pageBody([
                if (activity.items.isEmpty && !activity.loading)
                  const Text('No activity is available.'),
                for (final row in activity.items.take(5))
                  RecordRow(
                    {...row, 'title': label(row['event'])},
                    subtitle:
                        '${label(row['status'])} · ${dateLabel(row['occurred_at'])}',
                    onTap: () => openResource(context, row),
                  ),
                TextButton(
                  onPressed: () => context.go('/activity'),
                  child: const Text('View activity history'),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Counts reflect current server authorization. Recent contributions use the backend’s rolling 30-day window.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]);
      },
    );
  }

  String _countRoute(String key) {
    if (key.contains('assignment')) return '/my-work';
    if (key.contains('proceeding')) return '/proceedings';
    if (key.contains('transcription')) return '/transcription';
    if (key.contains('recording')) return '/recordings';
    if (key.contains('review') || key.contains('correction')) return '/review';
    if (key.contains('compil') || key.contains('approval')) {
      return '/editorial?tab=compilation';
    }
    if (key.contains('transcript') ||
        key.contains('draft') ||
        key.contains('submission')) {
      return '/editorial';
    }
    return '/reports';
  }
}
