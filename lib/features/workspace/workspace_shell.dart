import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/routing/destinations.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/widgets/studio_brand.dart';

class WorkspaceShell extends ConsumerWidget {
  const WorkspaceShell({
    super.key,
    required this.location,
    required this.child,
  });
  final String location;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access =
        (ref.watch(sessionProvider).value ?? ref.watch(authProvider).state)
            .access;
    if (access == null) return const Scaffold(body: SizedBox.shrink());
    final items = availableDestinations(access);
    final current = destinations
        .where(
          (item) =>
              item.path == location || location.startsWith('${item.path}/'),
        )
        .firstOrNull;
    final index = location == '/overview'
        ? 0
        : location == '/profile'
        ? 2
        : 1;
    void select(int index) =>
        context.go(['/overview', '/workspaces', '/profile'][index]);
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final expanded = constraints.maxWidth >= StudioSpace.expandedWidth;
        final rail = constraints.maxWidth >= StudioSpace.compactWidth;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                if (expanded)
                  Container(
                    width: 250,
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border(
                        right: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(24, 28, 20, 30),
                          child: StudioBrand(compact: true),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            'YOUR WORKSPACE',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            children: [
                              for (final group in [
                                'Workspace',
                                'Reporting',
                                'Editorial',
                                'Publishing',
                              ])
                                if (items.any(
                                  (item) => item.group == group,
                                )) ...[
                                  if (group != 'Workspace')
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        22,
                                        0,
                                        8,
                                      ),
                                      child: Text(
                                        group.toUpperCase(),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall,
                                      ),
                                    ),
                                  for (final item in items.where(
                                    (item) => item.group == group,
                                  ))
                                    _SideLink(
                                      item: item,
                                      selected: location == item.path,
                                    ),
                                ],
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: _SideLink(
                            item: destinations.last,
                            selected: location == '/profile',
                          ),
                        ),
                        const Divider(),
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: scheme.primary.withValues(
                                  alpha: .09,
                                ),
                                child: Text(
                                  access.user.initials,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      access.user.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge,
                                    ),
                                    Text(
                                      'Private workspace',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else if (rail)
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border(
                        right: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: StudioMark(size: 36),
                        ),
                        Expanded(
                          child: NavigationRail(
                            selectedIndex: index,
                            onDestinationSelected: select,
                            backgroundColor: Colors.transparent,
                            labelType: NavigationRailLabelType.all,
                            destinations: const [
                              NavigationRailDestination(
                                icon: Icon(Icons.space_dashboard_outlined),
                                label: Text('Overview'),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.grid_view_outlined),
                                label: Text('Workspaces'),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.person_outline_rounded),
                                label: Text('Profile'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        height: 64,
                        padding: EdgeInsets.symmetric(
                          horizontal: rail ? 32 : 20,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: scheme.outlineVariant),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (!rail)
                              const Padding(
                                padding: EdgeInsets.only(right: 12),
                                child: StudioMark(size: 28),
                              ),
                            Expanded(
                              child: Text(
                                current?.label ??
                                    (location == '/workspaces'
                                        ? 'Workspaces'
                                        : 'Workspace access'),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Search workspace',
                              onPressed: () => context.go('/search'),
                              icon: const Icon(Icons.search, size: 20),
                            ),
                            const Tooltip(
                              message: 'Private, authenticated workspace',
                              child: Icon(Icons.shield_outlined, size: 18),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: KeyedSubtree(
                          key: ValueKey('${access.user.id}:$location'),
                          child: child,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: rail
              ? null
              : NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: select,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.space_dashboard_outlined),
                      selectedIcon: Icon(Icons.space_dashboard_rounded),
                      label: 'Overview',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view_rounded),
                      label: 'Workspaces',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline_rounded),
                      selectedIcon: Icon(Icons.person_rounded),
                      label: 'Profile',
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _SideLink extends StatelessWidget {
  const _SideLink({required this.item, required this.selected});
  final StudioDestination item;
  final bool selected;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Material(
      color: selected
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: ListTile(
        selected: selected,
        dense: true,
        minLeadingWidth: 20,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        leading: Icon(item.icon, size: 20),
        title: Text(
          item.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        onTap: () => context.go(item.path),
      ),
    ),
  );
}
