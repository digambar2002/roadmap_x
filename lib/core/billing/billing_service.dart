import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../sync/account_service.dart';

/// One way to pay for Premium, as Google Play prices it for this user.
class PlanOption {
  const PlanOption({
    required this.basePlanId,
    required this.price,
    required this.micros,
    required this.details,
    this.freeTrial = false,
  });

  final String basePlanId;

  /// Already formatted in the user's currency, e.g. "₹799.00".
  final String price;

  /// The recurring price in millionths of the currency unit.
  final int micros;
  final ProductDetails details;

  /// The offer starts with a free trial.
  final bool freeTrial;

  bool get isYearly => basePlanId == BillingService.yearlyPlan;
}

class BillingState {
  const BillingState({
    this.available = false,
    this.loading = false,
    this.plans = const [],
    this.busy = false,
    this.error,
  });

  /// Google Play billing is reachable on this device.
  final bool available;
  final bool loading;

  /// Monthly first, then yearly. Empty until the store answers.
  final List<PlanOption> plans;

  /// A purchase or restore is in flight.
  final bool busy;
  final String? error;

  PlanOption? plan(String basePlanId) {
    for (final p in plans) {
      if (p.basePlanId == basePlanId) return p;
    }
    return null;
  }

  BillingState copyWith({
    bool? available,
    bool? loading,
    List<PlanOption>? plans,
    bool? busy,
    String? error,
    bool clearError = false,
  }) =>
      BillingState(
        available: available ?? this.available,
        loading: loading ?? this.loading,
        plans: plans ?? this.plans,
        busy: busy ?? this.busy,
        error: clearError ? null : (error ?? this.error),
      );
}

/// Google Play subscriptions for RoadmapX Premium.
///
/// The app never decides on its own that someone has paid. Every purchase
/// token goes to the `play-billing` Edge Function, which asks Google for the
/// subscription's real state and extends `profiles.premium_until`; the app
/// then re-reads the profile through [AccountService.refreshEntitlement], the
/// same way it always has.
class BillingService {
  BillingService._();
  static final BillingService instance = BillingService._();

  /// The subscription in Play Console, with one base plan per period.
  static const productId = 'roadmapx_premium';
  static const monthlyPlan = 'monthly';
  static const yearlyPlan = 'yearly';

  /// Where a subscriber manages or cancels their plan.
  static Uri manageUrl(String packageName) => Uri.parse(
        'https://play.google.com/store/account/subscriptions'
        '?sku=$productId&package=$packageName',
      );

  final _controller = StreamController<BillingState>.broadcast();
  Stream<BillingState> get changes => _controller.stream;
  BillingState _state = const BillingState();
  BillingState get state => _state;

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  StreamSubscription<AccountState>? _accountSub;
  String? _reconciledFor;
  bool _started = false;

  /// Purchases made from the Premium screen (as opposed to ones Play hands
  /// back on its own) report their failures to the user.
  bool _userInitiated = false;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> init() async {
    if (_started || !_supported) return;
    _started = true;

    final iap = InAppPurchase.instance;
    bool available;
    try {
      available = await iap.isAvailable();
    } catch (_) {
      available = false;
    }
    _emit(_state.copyWith(available: available));
    if (!available) return;

    _purchaseSub = iap.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) => _emit(_state.copyWith(busy: false)),
    );

    // Once per signed-in account per launch: pick up renewals and
    // cancellations, and finish any purchase left half-done last time.
    _accountSub = AccountService.instance.changes.listen((a) => _reconcile(a));
    unawaited(_reconcile(AccountService.instance.state));
    unawaited(loadPlans());
  }

  Future<void> loadPlans() async {
    if (!_state.available || _state.loading) return;
    _emit(_state.copyWith(loading: true, clearError: true));
    try {
      final response =
          await InAppPurchase.instance.queryProductDetails({productId});
      final plans = <PlanOption>[];
      for (final d in response.productDetails) {
        if (d is! GooglePlayProductDetails) continue;
        final index = d.subscriptionIndex;
        final offers = d.productDetails.subscriptionOfferDetails;
        if (index == null || offers == null) continue;
        final offer = offers[index];
        // A base plan may also carry promotional offers (a free trial, say);
        // show one entry per base plan, preferring the promotional one.
        final existing =
            plans.indexWhere((p) => p.basePlanId == offer.basePlanId);
        final option = PlanOption(
          basePlanId: offer.basePlanId,
          price: offer.pricingPhases.last.formattedPrice,
          micros: offer.pricingPhases.last.priceAmountMicros,
          details: d,
          freeTrial: offer.pricingPhases.length > 1 &&
              offer.pricingPhases.first.priceAmountMicros == 0,
        );
        if (existing == -1) {
          plans.add(option);
        } else if (offer.offerId != null) {
          plans[existing] = option;
        }
      }
      plans.sort((a, b) => a.isYearly == b.isYearly ? 0 : (a.isYearly ? 1 : -1));
      _emit(_state.copyWith(
        loading: false,
        plans: plans,
        error: plans.isEmpty ? 'Plans are not available right now.' : null,
        clearError: plans.isNotEmpty,
      ));
    } catch (_) {
      _emit(_state.copyWith(
        loading: false,
        error: 'Could not reach Google Play. Check your connection.',
      ));
    }
  }

  /// Opens Google Play's purchase sheet. The result arrives on the purchase
  /// stream, not here.
  Future<void> buy(PlanOption plan) async {
    final userId = AccountService.instance.state.userId;
    if (userId == null) {
      _emit(_state.copyWith(error: 'Sign in first.'));
      return;
    }
    _userInitiated = true;
    _emit(_state.copyWith(busy: true, clearError: true));
    try {
      // The account id travels with the purchase, so the server can refuse
      // to attach it to anyone else.
      final started = await InAppPurchase.instance.buyNonConsumable(
        purchaseParam: GooglePlayPurchaseParam(
          productDetails: plan.details,
          applicationUserName: userId,
        ),
      );
      if (!started) _emit(_state.copyWith(busy: false));
    } catch (e) {
      _emit(_state.copyWith(
        busy: false,
        error: 'Could not start the purchase. Please try again.',
      ));
    }
  }

  /// Asks Play for this Google account's active subscriptions and re-checks
  /// them with the server: the "I already paid" button.
  Future<void> restore() async {
    if (!_state.available) return;
    _userInitiated = true;
    _emit(_state.copyWith(busy: true, clearError: true));
    await _refreshOnServer();
    try {
      await InAppPurchase.instance.restorePurchases(
        applicationUserName: AccountService.instance.state.userId,
      );
    } catch (_) {}
    // Restore produces no event when there is nothing to restore.
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (_state.busy) _emit(_state.copyWith(busy: false));
    });
  }

  Future<void> _reconcile(AccountState account) async {
    final userId = account.userId;
    if (!account.isSignedIn || userId == null || _reconciledFor == userId) {
      return;
    }
    _reconciledFor = userId;
    await _refreshOnServer();
    if (!AccountService.instance.state.isPremium) {
      try {
        await InAppPurchase.instance
            .restorePurchases(applicationUserName: userId);
      } catch (_) {}
    }
  }

  /// Has the server re-check every token already stored for this account.
  Future<void> _refreshOnServer() async {
    if (!AccountService.instance.isReady) return;
    try {
      await AccountService.instance.client.functions
          .invoke('play-billing', body: {'action': 'refresh'});
      await AccountService.instance.refreshEntitlement();
    } catch (_) {
      // Offline or not deployed: the cached entitlement stands.
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _emit(_state.copyWith(busy: true));
        case PurchaseStatus.canceled:
          _emit(_state.copyWith(busy: false));
          if (p.pendingCompletePurchase) {
            await InAppPurchase.instance.completePurchase(p);
          }
        case PurchaseStatus.error:
          _emit(_state.copyWith(
            busy: false,
            error: _userInitiated
                ? 'The purchase did not go through. You have not been charged.'
                : null,
          ));
          if (p.pendingCompletePurchase) {
            await InAppPurchase.instance.completePurchase(p);
          }
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _verify(p);
      }
    }
  }

  Future<void> _verify(PurchaseDetails p) async {
    if (p.productID != productId) return;
    if (!AccountService.instance.isReady ||
        AccountService.instance.state.userId == null) {
      _emit(_state.copyWith(busy: false));
      return;
    }
    try {
      await AccountService.instance.client.functions.invoke(
        'play-billing',
        body: {
          'action': 'verify',
          'purchaseToken': p.verificationData.serverVerificationData,
          'productId': p.productID,
        },
      );
      // Acknowledged on the server too; completing here as well is harmless
      // and stops Play redelivering the purchase.
      if (p.pendingCompletePurchase) {
        await InAppPurchase.instance.completePurchase(p);
      }
      await AccountService.instance.refreshEntitlement();
      _emit(_state.copyWith(busy: false, clearError: true));
    } on FunctionException catch (e) {
      final code = e.details is Map ? (e.details as Map)['error'] : null;
      _emit(_state.copyWith(
        busy: false,
        error: !_userInitiated
            ? null
            : code == 'other_account'
                ? 'This Google Play subscription belongs to a different '
                    'RoadmapX account. Sign in with that account to use it.'
                : 'Payment received, but we could not confirm it yet. It '
                    'will be confirmed automatically — try "Restore" in a '
                    'minute.',
      ));
    } catch (_) {
      // Left uncompleted on purpose: Play hands it back on the next launch
      // and it is verified then.
      _emit(_state.copyWith(
        busy: false,
        error: _userInitiated
            ? 'Payment received. We will confirm it as soon as you are online.'
            : null,
      ));
    }
  }

  void clearError() => _emit(_state.copyWith(clearError: true));

  void _emit(BillingState next) {
    _state = next;
    if (!_controller.isClosed) _controller.add(next);
  }

  Future<void> dispose() async {
    await _purchaseSub?.cancel();
    await _accountSub?.cancel();
  }
}
