import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/routing/app_router.dart';
import 'core/theme/studio_theme.dart';

class HansardApp extends ConsumerWidget {
  const HansardApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'Hansard Studio',
    debugShowCheckedModeBanner: false,
    theme: StudioTheme.build(Brightness.light),
    darkTheme: StudioTheme.build(Brightness.dark),
    themeMode: ref.watch(themePreferenceProvider),
    routerConfig: ref.watch(routerProvider),
    builder: (context, child) =>
        _PrivacyCover(child: child ?? const SizedBox.shrink()),
  );
}

class _PrivacyCover extends StatefulWidget {
  const _PrivacyCover({required this.child});
  final Widget child;
  @override
  State<_PrivacyCover> createState() => _PrivacyCoverState();
}

class _PrivacyCoverState extends State<_PrivacyCover>
    with WidgetsBindingObserver {
  bool _hidden = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _hidden = state != AppLifecycleState.resumed);
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (_hidden)
        Positioned.fill(
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: const Center(child: Icon(Icons.shield_outlined, size: 36)),
          ),
        ),
    ],
  );
}
