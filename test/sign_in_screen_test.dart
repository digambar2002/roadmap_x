import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:roadmap_x/core/sync/account_service.dart';
import 'package:roadmap_x/core/theme/app_theme.dart';
import 'package:roadmap_x/features/account/presentation/sign_in_screen.dart';
import 'package:roadmap_x/features/premium/providers/premium_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(
    WidgetTester tester,
    AccountState state, {
    AuthMode mode = AuthMode.signIn,
  }) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => SignInScreen(initialMode: mode)),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWith((ref) => Stream.value(state)),
        ],
        child: MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  const signedOut =
      AccountState(isConfigured: true, isSignedIn: false, isPremium: false);

  testWidgets('defaults to sign in, with Google and forgot password',
      (tester) async {
    await pump(tester, signedOut);
    expect(tester.takeException(), isNull);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  testWidgets('switching to Create account changes the form', (tester) async {
    await pump(tester, signedOut);
    await tester.tap(find.text('Create account').first);
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Forgot password?'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Create account'), findsOneWidget);
  });

  testWidgets('opens in sign-up mode when asked', (tester) async {
    await pump(tester, signedOut, mode: AuthMode.signUp);
    expect(find.text('Create your account'), findsOneWidget);
  });

  testWidgets('validates before submitting', (tester) async {
    await pump(tester, signedOut);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('At least 6 characters'), findsOneWidget);
  });

  testWidgets('says so when no backend is configured', (tester) async {
    await pump(tester, const AccountState.unavailable());
    expect(find.textContaining('no sync backend'), findsOneWidget);
    expect(find.text('Continue with Google'), findsNothing);
  });

  test('maps common Supabase errors to plain language', () {
    expect(friendlyAuthError('Invalid login credentials'),
        'Wrong email or password.');
    expect(friendlyAuthError('User already registered'),
        contains('already exists'));
    // Unknown messages are written for developers; users get a plain retry.
    expect(friendlyAuthError('something odd'), contains('try again'));
  });
}
