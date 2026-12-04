import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/game_store.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'theme.dart';

class BannerPlaceholder extends StatefulWidget {
  const BannerPlaceholder({super.key});
  static const androidBannerAdUnitId = 'ca-app-pub-8762959223087619/5036486947';
  static const iosTestUnit = 'ca-app-pub-3940256099942544/2435281174';
  @override
  State<BannerPlaceholder> createState() => _BannerPlaceholderState();
}

class _BannerPlaceholderState extends State<BannerPlaceholder> {
  Future<AnchoredAdaptiveBannerAdSize?>? _size;
  int? _width;
  Orientation? _orientation;
  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return const SizedBox.shrink();
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      final padding = MediaQuery.paddingOf(context);
      final orientation = MediaQuery.orientationOf(context);
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - padding.horizontal).floor();
          if (width <= 0) return const SizedBox.shrink();
          return _AndroidBanner(
            key: ValueKey((width, orientation)),
            width: width,
          );
        },
      );
    }
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.floor();
          final orientation = MediaQuery.orientationOf(context);
          if (_width != width || _orientation != orientation) {
            _width = width;
            _orientation = orientation;
            _size = AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
              width,
            ).catchError((Object _) => null);
          }
          return FutureBuilder<AnchoredAdaptiveBannerAdSize?>(
            future: _size,
            builder: (context, snapshot) => Container(
              width: width.toDouble(),
              height: snapshot.data?.height.toDouble() ?? 50,
              decoration: BoxDecoration(
                color: Palette.cream,
                border: Border.all(color: Palette.line),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AndroidBanner extends StatefulWidget {
  const _AndroidBanner({required super.key, required this.width});
  final int width;

  @override
  State<_AndroidBanner> createState() => _AndroidBannerState();
}

class _AndroidBannerState extends State<_AndroidBanner> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await MobileAds.instance.initialize();
      if (!mounted) return;
      final size =
          await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
            widget.width,
          );
      if (!mounted || size == null) return;
      final banner = BannerAd(
        adUnitId: BannerPlaceholder.androidBannerAdUnitId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (mounted && identical(ad, _ad)) setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, error) {
            if (mounted && identical(ad, _ad)) {
              setState(() => _loaded = false);
              _disposeAd();
            }
            debugPrint('Banner failed to load: $error');
          },
        ),
      );
      _ad = banner;
      await banner.load();
    } catch (error) {
      _disposeAd();
      debugPrint('Banner unavailable: $error');
    }
  }

  void _disposeAd() {
    final ad = _ad;
    _ad = null;
    if (ad != null) unawaited(ad.dispose());
  }

  @override
  void dispose() {
    _disposeAd();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: SizedBox(
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        ),
      ),
    );
  }
}

class HintButton extends ConsumerStatefulWidget {
  const HintButton({
    super.key,
    required this.draftKey,
    this.advice =
        'Look for a row or column with only one empty tile. Solve that equation first, then follow its crossing.',
  });
  final String draftKey;
  final String advice;
  @override
  ConsumerState<HintButton> createState() => _HintButtonState();
}

class _HintButtonState extends ConsumerState<HintButton> {
  bool _busy = false;
  bool get _active => mounted && ModalRoute.of(context)?.isCurrent == true;

  Future<void> _open() async {
    if (_busy) return;
    final store = ref.read(storeProvider);
    final key = widget.draftKey;
    final mobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    setState(() => _busy = true);
    try {
      if (mobile && !store.hintUnlocked(key)) {
        await MobileAds.instance.initialize();
        if (!_active) return;
        final loaded = Completer<RewardedAd?>();
        await RewardedAd.load(
          adUnitId: defaultTargetPlatform == TargetPlatform.iOS
              ? 'ca-app-pub-3940256099942544/1712485313'
              : 'ca-app-pub-8762959223087619/5682520056', //reward android
          request: const AdRequest(),
          rewardedAdLoadCallback: RewardedAdLoadCallback(
            onAdLoaded: loaded.complete,
            onAdFailedToLoad: (_) => loaded.complete(null),
          ),
        );
        final ad = await loaded.future;
        if (ad == null) throw StateError('Rewarded ad unavailable');
        try {
          if (!_active || widget.draftKey != key) return;
          final closed = Completer<bool>();
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (_) => closed.complete(true),
            onAdFailedToShowFullScreenContent: (_, _) => closed.complete(false),
          );
          await ad.show(onUserEarnedReward: (_, _) => store.unlockHint(key));
          if (!await closed.future) {
            throw StateError('Rewarded ad failed to show');
          }
        } finally {
          await ad.dispose();
        }
        if (!store.hintUnlocked(key)) return;
      }
      if (!_active || widget.draftKey != key) return;
      await _showHint();
    } catch (error) {
      debugPrint('Rewarded hint failed: $error');
      if (mounted && _active) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ad unavailable. Tap Hint to try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Hint',
    icon: const Icon(Icons.lightbulb_outline_rounded),
    onPressed: _busy ? null : _open,
  );

  Future<void> _showHint() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('A little nudge'),
      content: Text(widget.advice),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Got it'),
        ),
      ],
    ),
  );
}
