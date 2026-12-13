import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../core/ads/ad_service.dart';
import '../../features/premium/providers/premium_provider.dart';

/// An anchored adaptive banner for free accounts.
///
/// Takes no space at all until an ad has actually loaded, and none for
/// Premium, so screens look the same whether or not an ad fills.
class AdBanner extends ConsumerStatefulWidget {
  const AdBanner({super.key, this.padBottom = true});

  /// Pad for the system gesture bar. Off when something below the banner
  /// (the tab bar) already does.
  final bool padBottom;

  @override
  ConsumerState<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends ConsumerState<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;
  int? _requestedWidth;

  @override
  void initState() {
    super.initState();
    AdService.instance.ready.addListener(_onReady);
  }

  void _onReady() {
    if (mounted) setState(() {});
  }

  Future<void> _load(int width) async {
    if (_requestedWidth == width) return;
    _requestedWidth = width;
    _ad?.dispose();
    _ad = null;
    _loaded = false;

    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || size == null) return;
    final ad = BannerAd(
      adUnitId: AdIds.banner,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _ad = null;
              _loaded = false;
            });
          }
        },
      ),
    );
    _ad = ad;
    await ad.load();
  }

  @override
  void dispose() {
    AdService.instance.ready.removeListener(_onReady);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(isPremiumProvider);
    if (premium || !AdService.supported || !AdService.instance.ready.value) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth.truncate()
          : MediaQuery.sizeOf(context).width.truncate();
      _load(width);
      final ad = _ad;
      if (!_loaded || ad == null) return const SizedBox.shrink();
      return SafeArea(
        top: false,
        bottom: widget.padBottom,
        child: SizedBox(
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        ),
      );
    });
  }
}
