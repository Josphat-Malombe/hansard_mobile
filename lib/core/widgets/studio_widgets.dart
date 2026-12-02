import 'package:flutter/material.dart';

import '../errors/api_failure.dart';

class SectionEyebrow extends StatelessWidget {
  const SectionEyebrow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall);
}

class StatusLabel extends StatelessWidget {
  const StatusLabel(this.text, {super.key, this.icon = Icons.circle_outlined});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: scheme.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class FailureNotice extends StatelessWidget {
  const FailureNotice(this.failure, {super.key, this.onRetry});
  final ApiFailure failure;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.errorContainer.withValues(alpha: .45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.error.withValues(alpha: .2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, color: scheme.error, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    failure.message,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (failure.fields['non_field_errors'] case final String message)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(message),
              ),
            for (final key in [
              'detail',
              'blockers',
              'gaps_ms',
              'current_revision',
              'current_version',
            ])
              if (failure.details[key] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${key.replaceAll('_', ' ')}: ${failure.details[key]}',
                  ),
                ),
            for (final entry in failure.fields.entries.where(
              (e) => e.key != 'non_field_errors',
            ))
              if (!failure.details.containsKey(entry.key) ||
                  ![
                    'detail',
                    'blockers',
                    'gaps_ms',
                    'current_revision',
                    'current_version',
                  ].contains(entry.key))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${entry.key.replaceAll('_', ' ')}: ${entry.value}',
                  ),
                ),
            if (failure.retryAfter != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Try again after ${failure.retryAfter}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (failure.requestId != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SelectableText(
                  'Support reference: ${failure.requestId}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (onRetry != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Try again'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class StudioEmptyState extends StatelessWidget {
  const StudioEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });
  final IconData icon;
  final String title;
  final String description;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            icon,
            size: 28,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Text(
            description,
            style: Theme.of(context).textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 24), child: action),
      ],
    ),
  );
}

class StudioSkeleton extends StatelessWidget {
  const StudioSkeleton({
    super.key,
    this.width = double.infinity,
    this.height = 14,
  });
  final double width;
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.outlineVariant
              .withValues(alpha: .55),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    ),
  );
}

class StudioSearchField extends StatelessWidget {
  const StudioSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hint = 'Search your workspace',
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search, size: 20),
    ),
    textInputAction: TextInputAction.search,
  );
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

void showStudioMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
