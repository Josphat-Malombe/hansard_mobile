import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hansard_mobile/app.dart';
import 'package:hansard_mobile/core/auth/auth_controller.dart';
import 'package:hansard_mobile/core/providers.dart';
import 'package:hansard_mobile/core/routing/app_router.dart';

import 'support/fakes.dart';

Future<void> loadFonts() async {
  final materialIcons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await materialIcons.load();
  for (final family in ['Manrope', 'SourceSerif4']) {
    final loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/fonts/$family.ttf'));
    await loader.load();
  }
}

Future<ProviderContainer> mountApp(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool authenticated = false,
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Map<String, dynamic>? user,
  RequestHandler? handler,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  final api = fakeApi(
    store: MemorySessionStore(authenticated ? testPair : null),
    handler:
        handler ??
        (options) => jsonResponse(
          options.path == 'auth/me/'
              ? (user ?? profileJson())
              : bootstrapJson(user: user),
        ),
  );
  final auth = AuthController(api);
  final container = ProviderContainer(
    overrides: [
      apiProvider.overrideWithValue(api),
      authProvider.overrideWithValue(auth),
      themePreferenceProvider.overrideWith(() => TestThemePreference(mode)),
    ],
  );
  addTearDown(() {
    container.dispose();
    auth.dispose();
    api.dispose();
  });
  await tester.runAsync(auth.restore);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const HansardApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(loadFonts);
  testWidgets('login validates inputs and toggles password visibility', (
    tester,
  ) async {
    await mountApp(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'invalid');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isFalse,
    );
  });
  testWidgets('login succeeds through the real router and lands on identity', (
    tester,
  ) async {
    await mountApp(tester);
    await tester.enterText(
      find.byType(TextFormField).first,
      'person@example.test',
    );
    await tester.enterText(find.byType(TextFormField).last, 'fixture-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Amani.'), findsOneWidget);
    expect(find.text('person@example.test'), findsOneWidget);
  });
  testWidgets('actual router blocks direct unauthorized screen', (
    tester,
  ) async {
    final container = await mountApp(tester, authenticated: true);
    container.read(routerProvider).go('/review');
    await tester.pumpAndSettle();
    expect(find.text('This area isn’t available to you'), findsOneWidget);
  });
  testWidgets('profile editor saves supported fields', (tester) async {
    var user = profileJson();
    final container = await mountApp(
      tester,
      authenticated: true,
      handler: (options) {
        if (options.method == 'PATCH') {
          user = {...user, ...Map<String, dynamic>.from(options.data as Map)};
          return jsonResponse(user);
        }
        return jsonResponse(
          options.path == 'auth/me/' ? user : bootstrapJson(user: user),
        );
      },
    );
    container.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'First name'),
      'Updated',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(
      container.read(authProvider).state.access!.user.firstName,
      'Updated',
    );
    expect(find.text('Profile updated.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('password confirmation validates before API call', (
    tester,
  ) async {
    final container = await mountApp(tester, authenticated: true);
    container.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Change password'));
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'old-fixture');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'a-long-new-password',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'different');
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();
    expect(find.text('The passwords do not match.'), findsOneWidget);
  });
  testWidgets('password change closes protected UI and returns to sign-in', (
    tester,
  ) async {
    final container = await mountApp(
      tester,
      authenticated: true,
      handler: (options) => options.path == 'auth/change-password/'
          ? jsonResponse(null, 204)
          : jsonResponse(
              options.path == 'auth/me/' ? profileJson() : bootstrapJson(),
            ),
    );
    container.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Change password'));
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'old-fixture');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'a-long-new-password',
    );
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'a-long-new-password',
    );
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(
      find.text('Password updated. Sign in with your new password.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(800, 1024),
    const Size(1024, 600),
    const Size(1440, 1000),
  ]) {
    testWidgets('responsive login and shell at ${size.width.toInt()}px', (
      tester,
    ) async {
      final container = await mountApp(tester, size: size);
      expect(tester.takeException(), isNull);
      await tester.enterText(
        find.byType(TextFormField).first,
        'person@example.test',
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        'fixture-password',
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome, Amani.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      container.read(routerProvider).go('/workspaces');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Review'), findsNothing);
    });
  }
  testWidgets('small phone with large text and keyboard remains scrollable', (
    tester,
  ) async {
    await mountApp(tester, size: const Size(320, 568), textScale: 2);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    expect(tester.takeException(), isNull);
  });
  for (final preview in [
    ('login-phone', const Size(390, 844), false, ThemeMode.light),
    ('login-desktop', const Size(1440, 1000), false, ThemeMode.light),
    ('overview-phone', const Size(390, 844), true, ThemeMode.light),
    ('overview-desktop', const Size(1440, 1000), true, ThemeMode.light),
    ('overview-dark', const Size(1440, 1000), true, ThemeMode.dark),
    ('profile-phone', const Size(390, 844), true, ThemeMode.light),
    ('workspaces-tablet', const Size(800, 1024), true, ThemeMode.light),
  ]) {
    testWidgets('visual ${preview.$1}', (tester) async {
      final container = await mountApp(
        tester,
        size: preview.$2,
        authenticated: preview.$3,
        mode: preview.$4,
      );
      if (preview.$1 == 'profile-phone') {
        container.read(routerProvider).go('/profile');
        await tester.pumpAndSettle();
      }
      if (preview.$1 == 'workspaces-tablet') {
        container.read(routerProvider).go('/workspaces');
        await tester.pumpAndSettle();
      }
      await expectLater(
        find.byType(HansardApp),
        matchesGoldenFile('goldens/${preview.$1}.png'),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
