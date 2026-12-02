import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/providers.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/studio_brand.dart';
import '../../core/widgets/studio_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    await ref.read(authProvider).login(_email.text, _password.text);
    if (mounted) _password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final session =
        ref.watch(sessionProvider).value ?? ref.watch(authProvider).state;
    final busy = session.phase == SessionPhase.signingIn;
    final theme = Theme.of(context);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth >= 900 &&
              constraints.maxHeight >= 760 &&
              MediaQuery.textScalerOf(context).scale(1) <= 1.3;
          return Row(
            children: [
              if (wide)
                Expanded(
                  flex: 5,
                  child: Container(
                    color: StudioColors.forest,
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(48),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const StudioBrand(onDark: true),
                            const Spacer(),
                            const ExcludeSemantics(child: _DocumentMotif()),
                            const SizedBox(height: 36),
                            const Text(
                              'THE PARLIAMENTARY WORKSPACE',
                              style: TextStyle(
                                color: Color(0xFFD9BE82),
                                fontSize: 10,
                                letterSpacing: 2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'From spoken word\nto lasting record.',
                              style: TextStyle(
                                fontFamily: 'SourceSerif4',
                                fontSize: 42,
                                height: 1.16,
                                letterSpacing: -1,
                                color: Color(0xFFF4F2E7),
                              ),
                            ),
                            const SizedBox(height: 20),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: 350),
                              child: Text(
                                'A focused space for parliamentary reporting, transcription and editorial work.',
                                style: TextStyle(
                                  color: Color(0xFFCDD9D0),
                                  fontSize: 14,
                                  height: 1.7,
                                ),
                              ),
                            ),
                            const Spacer(),
                            const Text(
                              'HANSARD STUDIO  /  PRIVATE WORKSPACE',
                              style: TextStyle(
                                color: Color(0xFFA9BFB2),
                                fontSize: 10,
                                letterSpacing: 1.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                flex: 6,
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, viewport) => SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: wide ? 48 : 24,
                        vertical: 32,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (viewport.maxHeight - 64).clamp(
                            0,
                            double.infinity,
                          ),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 410),
                            child: AutofillGroup(
                              child: Form(
                                key: _form,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (!wide) ...[
                                      const StudioBrand(),
                                      const SizedBox(height: 48),
                                    ],
                                    const SectionEyebrow('Secure sign in'),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Welcome back.',
                                      style: theme.textTheme.displaySmall,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Sign in to your Hansard Studio workspace.',
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: 32),
                                    if (session.notice != null) ...[
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          session.notice!,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                    ],
                                    if (session.failure != null) ...[
                                      FailureNotice(session.failure!),
                                      const SizedBox(height: 20),
                                    ],
                                    TextFormField(
                                      controller: _email,
                                      enabled: !busy,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.username,
                                        AutofillHints.email,
                                      ],
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      validator: Validators.email,
                                      decoration: InputDecoration(
                                        labelText: 'Email address',
                                        hintText: 'you@example.com',
                                        errorText:
                                            session.failure?.fields['email'],
                                        prefixIcon: const Icon(
                                          Icons.mail_outline_rounded,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    TextFormField(
                                      controller: _password,
                                      enabled: !busy,
                                      obscureText: _obscure,
                                      autofillHints: const [
                                        AutofillHints.password,
                                      ],
                                      enableSuggestions: false,
                                      autocorrect: false,
                                      textInputAction: TextInputAction.done,
                                      validator: Validators.password,
                                      onFieldSubmitted: (_) {
                                        if (!busy) _submit();
                                      },
                                      decoration: InputDecoration(
                                        labelText: 'Password',
                                        errorText:
                                            session.failure?.fields['password'],
                                        prefixIcon: const Icon(
                                          Icons.lock_outline_rounded,
                                          size: 20,
                                        ),
                                        suffixIcon: IconButton(
                                          tooltip: _obscure
                                              ? 'Show password'
                                              : 'Hide password',
                                          onPressed: () => setState(
                                            () => _obscure = !_obscure,
                                          ),
                                          icon: Icon(
                                            _obscure
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 28),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton(
                                        onPressed: busy ? null : _submit,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            if (busy) ...[
                                              const SizedBox.square(
                                                dimension: 16,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              ),
                                              const SizedBox(width: 12),
                                            ],
                                            Text(
                                              busy ? 'Signing in…' : 'Sign in',
                                            ),
                                            if (!busy) ...[
                                              const SizedBox(width: 12),
                                              const Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 18,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 28),
                                    const Divider(),
                                    const SizedBox(height: 22),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          Icons.shield_outlined,
                                          size: 17,
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'For authorized personnel. Need access? Contact your workspace administrator.',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DocumentMotif extends StatelessWidget {
  const _DocumentMotif();
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 210,
    height: 140,
    child: CustomPaint(painter: _DocumentPainter()),
  );
}

class _DocumentPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF68887A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(8, 12, 180, 116),
        const Radius.circular(5),
      ),
      paint,
    );
    canvas.drawLine(const Offset(28, 43), const Offset(167, 43), paint);
    canvas.drawLine(const Offset(28, 60), const Offset(149, 60), paint);
    canvas.drawLine(const Offset(28, 77), const Offset(167, 77), paint);
    canvas.drawLine(const Offset(28, 94), const Offset(115, 94), paint);
    canvas.drawRect(
      const Rect.fromLTWH(132, 91, 8, 6),
      Paint()..color = StudioColors.gold,
    );
  }

  @override
  bool shouldRepaint(_DocumentPainter oldDelegate) => false;
}
