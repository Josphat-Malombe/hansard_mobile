import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_profile.dart';
import '../../core/errors/api_failure.dart';
import '../../core/providers.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/studio_widgets.dart';
import '../workspace/workspace_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  ApiFailure? _failure;
  bool _refreshing = false;
  @override
  void initState() {
    super.initState();
    Future.microtask(_refresh);
  }

  Future<void> _refresh() async {
    if (_refreshing || !mounted) return;
    setState(() {
      _refreshing = true;
      _failure = null;
    });
    try {
      await ref.read(authProvider).currentUser();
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
    final theme = Theme.of(context);
    final mode = ref.watch(themePreferenceProvider);
    return WorkspacePage(
      onRefresh: _refresh,
      children: [
        const SectionEyebrow('Your account'),
        const SizedBox(height: 12),
        Text('Profile & settings', style: theme.textTheme.headlineMedium),
        const SizedBox(height: 12),
        Text(
          'Personal details, security and the way you work.',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 28),
        if (_refreshing)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (_failure != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: FailureNotice(_failure!, onRetry: _refresh),
          ),
        _ProfileSection(
          title: 'Personal details',
          action: TextButton.icon(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (context) => _EditProfileDialog(user),
            ),
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Edit profile'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DetailRow(
                'Name',
                [
                      user.firstName,
                      user.lastName,
                    ].where((part) => part.isNotEmpty).join(' ').isEmpty
                    ? 'Not set'
                    : user.displayName,
              ),
              _DetailRow('Email', user.email),
              _DetailRow(
                'Phone',
                user.phoneNumber.isEmpty ? 'Not set' : user.phoneNumber,
              ),
              _DetailRow('Staff number', user.staffNumber ?? 'Not set'),
              _DetailRow(
                'Groups',
                user.groups.isEmpty
                    ? 'No groups assigned'
                    : user.groups.join(', '),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _ProfileSection(
          title: 'Security',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A password change signs you out of existing sessions. Use a unique password of at least 12 characters.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (context) => const _PasswordDialog(),
                ),
                icon: const Icon(Icons.lock_outline_rounded, size: 18),
                label: const Text('Change password'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _ProfileSection(
          title: 'Appearance',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose a theme for this device.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in ThemeMode.values)
                    ChoiceChip(
                      selected: mode == option,
                      label: Text(switch (option) {
                        ThemeMode.system => 'System',
                        ThemeMode.light => 'Light',
                        ThemeMode.dark => 'Dark',
                      }),
                      avatar: Icon(switch (option) {
                        ThemeMode.system => Icons.brightness_auto_outlined,
                        ThemeMode.light => Icons.light_mode_outlined,
                        ThemeMode.dark => Icons.dark_mode_outlined,
                      }, size: 16),
                      onSelected: (_) async {
                        final saved = await ref
                            .read(themePreferenceProvider.notifier)
                            .select(option);
                        if (!saved && context.mounted) {
                          showStudioMessage(
                            context,
                            'Theme changed for now. The preference could not be saved.',
                          );
                        }
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _ProfileSection(
          title: 'Application',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _DetailRow('Version', '1.0.0 · Foundation'),
              _DetailRow('API', 'v${access.apiVersion}'),
              const SizedBox(height: 12),
              Text(
                'Hansard Studio is a private parliamentary reporting workspace. The visual identity is an original product identity.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        OutlinedButton.icon(
          onPressed: () async {
            final confirmed = await confirmAction(
              context,
              title: 'Sign out of Hansard Studio?',
              message: 'This removes your saved session and account details from this device.',
              action: 'Sign out',
            );
            if (confirmed && mounted) await ref.read(authProvider).logout();
          },
          icon: const Icon(Icons.logout_rounded, size: 18),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.child,
    this.action,
  });
  final String title;
  final Widget child;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 20,
            runSpacing: 8,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              ?action,
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final text = SelectableText(
          value,
          style: Theme.of(context).textTheme.bodyMedium,
        );
        final labelWidget = Text(
          label,
          style: Theme.of(context).textTheme.bodySmall,
        );
        return constraints.maxWidth < 400
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [labelWidget, const SizedBox(height: 4), text],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 130, child: labelWidget),
                  Expanded(child: text),
                ],
              );
      },
    ),
  );
}

class _EditProfileDialog extends ConsumerStatefulWidget {
  const _EditProfileDialog(this.user);
  final UserProfile user;
  @override
  ConsumerState<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends ConsumerState<_EditProfileDialog> {
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController(text: widget.user.firstName);
  late final _last = TextEditingController(text: widget.user.lastName);
  late final _phone = TextEditingController(text: widget.user.phoneNumber);
  bool _busy = false;
  ApiFailure? _failure;
  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await ref
          .read(authProvider)
          .updateProfile(
            firstName: _first.text,
            lastName: _last.text,
            phoneNumber: _phone.text,
          );
      if (mounted) {
        Navigator.pop(context);
        showStudioMessage(context, 'Profile updated.');
      }
    } on Object catch (error) {
      if (mounted) setState(() => _failure = ApiFailure.from(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Edit your profile'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_failure != null) ...[
                  FailureNotice(_failure!),
                  const SizedBox(height: 20),
                ],
                TextFormField(
                  controller: _first,
                  enabled: !_busy,
                  maxLength: 150,
                  autofillHints: const [AutofillHints.givenName],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'First name',
                    errorText: _failure?.fields['first_name'],
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _last,
                  enabled: !_busy,
                  maxLength: 150,
                  autofillHints: const [AutofillHints.familyName],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Last name',
                    errorText: _failure?.fields['last_name'],
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  enabled: !_busy,
                  maxLength: 30,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  decoration: InputDecoration(
                    labelText: 'Phone number',
                    errorText: _failure?.fields['phone_number'],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving…' : 'Save changes'),
        ),
      ],
    ),
  );
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog();
  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  ApiFailure? _failure;
  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await ref.read(authProvider).changePassword(_current.text, _new.text);
      if (mounted) Navigator.pop(context);
    } on Object catch (error) {
      if (mounted) setState(() => _failure = ApiFailure.from(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Change password'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: AutofillGroup(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Use at least 12 characters. You will sign in again after your password changes.',
                  ),
                  const SizedBox(height: 24),
                  if (_failure != null) ...[
                    FailureNotice(_failure!),
                    const SizedBox(height: 20),
                  ],
                  _PasswordField(
                    controller: _current,
                    label: 'Current password',
                    enabled: !_busy,
                    validator: Validators.password,
                    error: _failure?.fields['current_password'],
                  ),
                  const SizedBox(height: 20),
                  _PasswordField(
                    controller: _new,
                    label: 'New password',
                    enabled: !_busy,
                    validator: (value) =>
                        Validators.newPassword(value) ??
                        (value == _current.text
                            ? 'Choose a different password.'
                            : null),
                    error: _failure?.fields['new_password'],
                    isNew: true,
                  ),
                  const SizedBox(height: 20),
                  _PasswordField(
                    controller: _confirm,
                    label: 'Confirm new password',
                    enabled: !_busy,
                    validator: (value) => value != _new.text
                        ? 'The passwords do not match.'
                        : Validators.password(value),
                    isNew: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Updating…' : 'Update password'),
        ),
      ],
    ),
  );
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.controller,
    required this.label,
    required this.enabled,
    required this.validator,
    this.error,
    this.isNew = false,
  });
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final String? Function(String?) validator;
  final String? error;
  final bool isNew;
  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _obscure = true;
  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: _obscure,
    autocorrect: false,
    enableSuggestions: false,
    validator: widget.validator,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(
      labelText: widget.label,
      errorText: widget.error,
      suffixIcon: IconButton(
        tooltip: _obscure ? 'Show password' : 'Hide password',
        onPressed: () => setState(() => _obscure = !_obscure),
        icon: Icon(
          _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          size: 20,
        ),
      ),
    ),
  );
}
