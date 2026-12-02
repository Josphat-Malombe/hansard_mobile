import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/api_failure.dart';
import '../../core/providers.dart';
import '../../core/routing/destinations.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/widgets/studio_widgets.dart';
import '../workspace/workspace_screen.dart';

class OverviewScreen extends ConsumerStatefulWidget {
  const OverviewScreen({super.key});
  @override
  ConsumerState<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends ConsumerState<OverviewScreen> {
  bool _refreshing = false;
  ApiFailure? _failure;
  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _failure = null;
    });
    try {
      await ref.read(authProvider).refreshWorkspace();
    } on Object catch (error) {
      if (mounted) setState(() => _failure = ApiFailure.from(error));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access =
        (ref.watch(sessionProvider).value ?? ref.watch(authProvider).state)
            .access;
    if (access == null) return const SizedBox.shrink();
    final user = access.user;
    final items = availableDestinations(access)
        .where(
          (item) =>
              item.area != WorkspaceArea.overview &&
              item.area != WorkspaceArea.profile,
        )
        .toList();
    final theme = Theme.of(context);
    return WorkspacePage(
      onRefresh: _refresh,
      children: [
        Row(
          children: [
            const Expanded(
              child: SectionEyebrow('Hansard Studio / Your workspace'),
            ),
            IconButton(
              tooltip: 'Refresh access',
              onPressed: _refreshing ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Welcome, ${user.firstName.isEmpty ? user.displayName : user.firstName}.',
          style: theme.textTheme.displaySmall,
        ),
        const SizedBox(height: 12),
        Text(
          'Everything starts with a carefully kept record.',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 28),
        if (_refreshing)
          const Padding(
            padding: EdgeInsets.only(bottom: 20),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (_failure != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: FailureNotice(_failure!),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: theme.colorScheme.primary.withValues(
                    alpha: .08,
                  ),
                  child: Text(
                    user.initials,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.displayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(user.email, style: theme.textTheme.bodySmall),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (user.groups.isEmpty)
                            const StatusLabel(
                              'Individual access',
                              icon: Icons.person_outline_rounded,
                            ),
                          for (final group in user.groups)
                            StatusLabel(
                              group,
                              icon: Icons.verified_user_outlined,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 32),
        Row(
          children: [
            Expanded(
              child: Text('Your workspaces', style: theme.textTheme.titleLarge),
            ),
            TextButton(
              onPressed: () => context.go('/workspaces'),
              child: const Text('View all'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const Card(
            child: StudioEmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'Access is waiting to be assigned',
              description: 'Your account is active. Contact your administrator to request workflow permissions.',
            ),
          )
        else
          Card(
            child: Column(
              children: [
                for (final item in items.take(4)) ...[
                  DestinationRow(destination: item),
                  if (item != items.take(4).last) const Divider(indent: 64),
                ],
              ],
            ),
          ),
        const SizedBox(height: 28),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: StudioColors.gold, width: 3),
            ),
            color: theme.colorScheme.surface,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionEyebrow('Workspace preview'),
              const SizedBox(height: 8),
              Text(
                'A foundation for the work ahead',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Operational dashboards and workflow tools will arrive in the next development stages. Your profile, security settings and workspace access are ready to use.',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Access is based on your current permissions. Each record remains subject to server authorization.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
