import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:roadmap_x/core/billing/billing_service.dart';
import 'package:roadmap_x/core/sync/account_service.dart';
import 'package:roadmap_x/core/theme/app_theme.dart';
import 'package:roadmap_x/features/premium/presentation/premium_screen.dart';
import 'package:roadmap_x/features/premium/providers/premium_provider.dart';

/// The Premium screen is the one place a user goes to fix a locked feature.
/// It must render something actionable in every account state — including the
/// states that cannot be reached on a developer machine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(
    WidgetTester tester,
    AccountState state, {
    Size window = const Size(430, 932),
    BillingState billing = const BillingState(),
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, __) => const PremiumScreen())],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWith((ref) => Stream.value(state)),
          billingProvider.overrideWith((ref) => Stream.value(billing)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders when no backend is configured', (tester) async {
    await pump(tester, const AccountState.unavailable());
    expect(tester.takeException(), isNull);
    expect(find.textContaining('no sync backend'), findsOneWidget);
  });

  testWidgets('sends a signed-out visitor to sign in', (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: false,
        isPremium: false,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Sign in first'), findsOneWidget);
    expect(find.text('Sign in or create account'), findsOneWidget);
    expect(find.byType(TextField), findsNothing,
        reason: 'the sign-in form lives on its own screen now');
  });

  testWidgets('renders the activation request when signed in but free',
      (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: true,
        isPremium: false,
        email: 'someone@example.com',
        userId: 'u1',
      ),
    );
    expect(tester.takeException(), isNull);
    // No Google Play here: falls back to asking by email.
    expect(find.text('Not activated yet'), findsOneWidget);
    expect(find.text('Request activation'), findsOneWidget);
  });

  PlanOption plan(String id, String price, int micros) => PlanOption(
        basePlanId: id,
        price: price,
        micros: micros,
        details: ProductDetails(
          id: BillingService.productId,
          title: 'Premium',
          description: '',
          price: price,
          rawPrice: micros / 1e6,
          currencyCode: 'INR',
        ),
      );

  testWidgets('offers monthly and yearly plans with Play billing',
      (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: true,
        isPremium: false,
        email: 'someone@example.com',
        userId: 'u1',
      ),
      billing: BillingState(
        available: true,
        plans: [
          plan(BillingService.monthlyPlan, '₹99.00', 99000000),
          plan(BillingService.yearlyPlan, '₹799.00', 799000000),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Choose your plan'), findsOneWidget);
    expect(find.text('₹799.00 / year'), findsOneWidget);
    expect(find.text('₹99.00 / month'), findsOneWidget);
    expect(find.text('Save 33%'), findsOneWidget);
    expect(find.text('Already subscribed? Restore'), findsOneWidget);
  });

  testWidgets('says so when Play has no plans to offer', (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: true,
        isPremium: false,
        email: 'someone@example.com',
        userId: 'u1',
      ),
      billing: const BillingState(available: true),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('renders the active card when premium', (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: true,
        isPremium: true,
        email: 'someone@example.com',
        userId: 'u1',
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Active'), findsOneWidget);
  });

  testWidgets('always offers a way back', (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: false,
        isPremium: false,
      ),
    );
    expect(find.byType(AppBar), findsOneWidget);
  });

  // AdaptivePage returns its child untouched on compact widths, so the cases
  // above never exercise the constrained path the desktop app actually uses.
  testWidgets('renders on a desktop window', (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: true,
        isPremium: false,
        email: 'someone@example.com',
        userId: 'u1',
      ),
      window: const Size(1280, 860),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Not activated yet'), findsOneWidget);
  });

  testWidgets('renders signed out on a desktop window', (tester) async {
    await pump(
      tester,
      const AccountState(
        isConfigured: true,
        isSignedIn: false,
        isPremium: false,
      ),
      window: const Size(1280, 860),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Sign in first'), findsOneWidget);
  });
}
