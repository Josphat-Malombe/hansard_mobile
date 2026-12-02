import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/routing/destinations.dart';
import '../../core/widgets/studio_widgets.dart';

class WorkspaceScreen extends ConsumerWidget {
  const WorkspaceScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access =
        (ref.watch(sessionProvider).value ?? ref.watch(authProvider).state)
            .access;
    if (access == null) return const SizedBox.shrink();
    final items = availableDestinations(access)
        .where(
          (item) =>
              item.area != WorkspaceArea.overview &&
              item.area != WorkspaceArea.profile,
        )
        .toList();
    return WorkspacePage(
      children: [
        const SectionEyebrow('Your tools'),
        const SizedBox(height: 12),
        Text(
          'A place for every part of the record.',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 12),
        Text(
          'Workspaces available with your current access.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 28),
        if (items.isEmpty)
          const Card(
            child: StudioEmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'Your workspace is ready',
              description: 'No workflow access has been assigned to this account. Contact your administrator to request access.',
            ),
          ),
        for (final group in [
          'Workspace',
          'Reporting',
          'Editorial',
          'Publishing',
        ])
          if (items.any((item) => item.group == group)) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12, top: 12),
              child: SectionEyebrow(group),
            ),
            Card(
              child: Column(
                children: [
                  for (final item in items.where((item) => item.group == group))
                    DestinationRow(destination: item),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({super.key, required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  @override
  Widget build(BuildContext context) {
    final scroll = SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1060),
          child: Padding(
            padding: EdgeInsets.all(
              MediaQuery.sizeOf(context).width < 720 ? 24 : 40,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ),
      ),
    );
    return onRefresh == null
        ? scroll
        : RefreshIndicator(onRefresh: onRefresh!, child: scroll);
  }
}

class DestinationRow extends StatelessWidget {
  const DestinationRow({super.key, required this.destination});
  final StudioDestination destination;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    leading: Icon(
      destination.icon,
      size: 23,
      color: Theme.of(context).colorScheme.primary,
    ),
    title: Text(
      destination.label,
      style: Theme.of(context).textTheme.titleMedium,
    ),
    subtitle: Text(
      destination.description,
      style: Theme.of(context).textTheme.bodySmall,
    ),
    trailing: const Icon(Icons.arrow_forward_rounded, size: 18),
    onTap: () => context.go(destination.path),
  );
}

class FeaturePlaceholder extends StatelessWidget {
  const FeaturePlaceholder({super.key, required this.destination});
  final StudioDestination destination;
  @override
  Widget build(BuildContext context) => WorkspacePage(
    children: [
      SectionEyebrow(destination.group),
      const SizedBox(height: 12),
      Text(
        destination.label,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 12),
      Text(
        destination.description,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      const SizedBox(height: 28),
      Card(
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: const StatusLabel(
                  'Coming in a later stage',
                  icon: Icons.schedule_outlined,
                ),
              ),
              StudioEmptyState(
                icon: destination.icon,
                title: 'This workspace is being prepared',
                description: 'Your account has access to this area. Its operational tools will be available in a future release.',
                action: OutlinedButton.icon(
                  onPressed: () => context.go('/workspaces'),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Explore workspaces'),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class AccessDeniedScreen extends ConsumerWidget {
  const AccessDeniedScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => WorkspacePage(
    children: [
      StudioEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'This area isn’t available to you',
        description: 'Your current permissions do not include this workspace. Contact your administrator if your access needs to change.',
        action: FilledButton(
          onPressed: () => context.go('/overview'),
          child: const Text('Back to overview'),
        ),
      ),
    ],
  );
}

class RouteUnavailableScreen extends StatelessWidget {
  const RouteUnavailableScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: StudioEmptyState(
          icon: Icons.link_off_rounded,
          title: 'Page unavailable',
          description:
              'This address does not match a Hansard Studio workspace.',
          action: FilledButton(
            onPressed: () => context.go('/overview'),
            child: const Text('Open workspace'),
          ),
        ),
      ),
    ),
  );
}
