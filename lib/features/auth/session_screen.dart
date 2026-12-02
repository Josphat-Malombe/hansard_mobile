import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/studio_brand.dart';
import '../../core/widgets/studio_widgets.dart';

class SessionScreen extends ConsumerWidget {
  const SessionScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state =
        ref.watch(sessionProvider).value ?? ref.watch(authProvider).state;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: .85, end: 1),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    builder: (context, value, child) =>
                        Opacity(opacity: value, child: child),
                    child: const StudioBrand(),
                  ),
                  const SizedBox(height: 32),
                  if (state.failure == null) ...[
                    const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Opening your workspace…',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ] else ...[
                    Text(
                      'We couldn’t open your workspace',
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FailureNotice(
                      state.failure!,
                      onRetry: () => ref.read(authProvider).restore(),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () => ref.read(authProvider).logout(),
                      child: const Text('Sign out on this device'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
