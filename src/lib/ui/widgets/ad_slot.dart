import 'package:flutter/material.dart' hide Text;
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../services/growth.dart';
import '../scope.dart';
import '../theme.dart';
import '../words.dart';

/// Non-collapsible inline adaptive banner for the Film Shelf.
/// Only loads/renders when [visible] is true AND [GrowthCoordinator.canShowShelfBanner] is true.
class ShelfAdSlot extends StatefulWidget {
  const ShelfAdSlot({super.key, required this.visible});
  final bool visible;

  @override
  State<ShelfAdSlot> createState() => _ShelfAdSlotState();
}

class _ShelfAdSlotState extends State<ShelfAdSlot> {
  BannerAd? _ad;
  AdSize? _adSize;
  int? _loadedWidth;
  int _loadedGeneration = -1;
  bool _loading = false;

  void _disposeAd() {
    _ad?.dispose();
    _ad = null;
    _adSize = null;
    _loadedWidth = null;
    _loadedGeneration = -1;
    _loading = false;
  }

  void _maybeLoad(GrowthCoordinator growth, int width) {
    if (!widget.visible || !growth.canShowShelfBanner || width <= 0) return;
    final unitId = AdUnits.shelfBanner;
    if (unitId == null || _loading) return;
    final sameGen = _loadedGeneration == growth.generation;
    if (!growth.canLoadShelfBanner(hasLoadedAd: _ad != null && sameGen, sameWidth: _loadedWidth == width)) return;

    _loading = true;
    final gen = growth.generation;
    growth.markShelfBannerLoadAttempt();
    final oldAd = _ad;
    _ad = null;
    _adSize = null;
    oldAd?.dispose();

    final size = AdSize.getCurrentOrientationInlineAdaptiveBannerAdSize(width);
    final analytics = context.analytics;
    final banner = BannerAd(
      adUnitId: unitId,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) async {
          final loaded = ad as BannerAd;
          final platformSize = await loaded.getPlatformAdSize();
          if (!mounted || gen != growth.generation || !widget.visible || !growth.canShowShelfBanner) {
            loaded.dispose();
            if (mounted) {
              setState(() => _loading = false);
            } else {
              _loading = false;
            }
            return;
          }
          setState(() {
            _ad = loaded;
            _adSize = platformSize ?? size;
            _loadedWidth = width;
            _loadedGeneration = gen;
            _loading = false;
          });
        },
        onAdFailedToLoad: (ad, err) {
          ad.dispose();
          debugPrint('shelf banner failed: ${err.code} ${err.message}');
          if (mounted) {
            setState(() => _loading = false);
          } else {
            _loading = false;
          }
        },
        onAdImpression: (_) => analytics.logAdImpression(format: 'banner', placement: 'shelf'),
      ),
    );
    banner.load();
  }

  @override
  void dispose() {
    _disposeAd();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final growth = context.growth;
    return ListenableBuilder(
      listenable: growth,
      builder: (context, _) {
        final stale = _ad != null && _loadedGeneration != growth.generation;
        if (!growth.adsEligible || stale) {
          if (_ad != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(_disposeAd);
            });
          }
          return const SizedBox.shrink();
        }
        if (!widget.visible || !growth.canShowShelfBanner) {
          return const SizedBox.shrink();
        }
        return LayoutBuilder(builder: (context, constraints) {
          final avail = (constraints.maxWidth - 40).floor().clamp(0, 468);
          if (avail < 240) return const SizedBox.shrink();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _maybeLoad(growth, avail);
          });
          final ad = _ad;
          final size = _adSize;
          if (ad == null || size == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 28, 20, 8),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: avail.toDouble()),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Quảng cáo', style: T.label.copyWith(fontSize: 11, color: context.soft)),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: size.width.toDouble(),
                      height: size.height.toDouble(),
                      child: AdWidget(ad: ad),
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
  }
}
