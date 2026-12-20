import 'dart:async';

import 'package:flutter/material.dart';

import 'ads.dart';
import 'media.dart';
import 'model.dart';
import 'net.dart';

/// A full-screen ad shown between screens or levels. Load it ahead of time, then show it.
///
/// ```dart
/// final ad = await QuearnInterstitial.load(unit);
/// await ad.show(context);
/// ```
class QuearnInterstitial {
  QuearnInterstitial._(this.unit, this._ad);

  final String unit;
  final QuearnAd _ad;
  bool _used = false;

  /// Loads an interstitial. Throws a [QuearnAdException] (for example `no_fill`) when there is none.
  static Future<QuearnInterstitial> load(String unit) async =>
      QuearnInterstitial._(unit, await QuearnNet.load(unit, QuearnAdKind.interstitial));

  /// Shows the ad and completes when the viewer closes it. The close button appears after 5 seconds.
  /// Pause your own sound in [onShown] and resume it in [onClosed].
  Future<void> show(
    BuildContext context, {
    VoidCallback? onShown,
    VoidCallback? onClosed,
    VoidCallback? onClicked,
  }) async {
    if (_used) throw const QuearnAdException(QuearnAdException.alreadyShown);
    await _present(context, unit, _ad, rewarded: false, onShown: onShown, onClicked: onClicked);
    _used = true;
    onClosed?.call();
  }
}

/// A rewarded ad: the viewer watches and earns a reward. Grant it only inside `onReward`.
///
/// ```dart
/// final ad = await QuearnRewarded.load(unit);
/// await ad.show(context, onReward: (reward) => coins += reward.amount);
/// ```
class QuearnRewarded {
  QuearnRewarded._(this.unit, this._ad);

  final String unit;
  final QuearnAd _ad;
  bool _used = false;

  /// What the viewer will earn.
  QuearnReward get reward => _ad.reward ?? const QuearnReward(amount: 1, label: 'Reward');

  static Future<QuearnRewarded> load(String unit) async =>
      QuearnRewarded._(unit, await QuearnNet.load(unit, QuearnAdKind.rewarded));

  /// Shows the ad. [onReward] runs only when Quearn confirms the reward (`rewarded: true`). Closing early asks
  /// "Leave without your reward?" and gives nothing. Completes when the ad is closed with whether the reward was
  /// granted.
  Future<bool> show(
    BuildContext context, {
    required void Function(QuearnReward reward) onReward,
    VoidCallback? onShown,
    VoidCallback? onClosed,
    VoidCallback? onClicked,
  }) async {
    if (_used) throw const QuearnAdException(QuearnAdException.alreadyShown);
    var granted = false;
    await _present(
      context,
      unit,
      _ad,
      rewarded: true,
      onShown: onShown,
      onClicked: onClicked,
      onReward: (r) {
        granted = true;
        onReward(r);
      },
    );
    _used = true;
    onClosed?.call();
    return granted;
  }
}

Future<void> _present(
  BuildContext context,
  String unit,
  QuearnAd ad, {
  required bool rewarded,
  VoidCallback? onShown,
  VoidCallback? onClicked,
  void Function(QuearnReward reward)? onReward,
}) async {
  if (!context.mounted) throw const QuearnAdException(QuearnAdException.notMounted);
  if (QuearnNet.fullScreenUp) throw const QuearnAdException(QuearnAdException.alreadyShowing);
  if (ad.isExpired) throw const QuearnAdException(QuearnAdException.expired);
  if (!QuearnNet.fullScreenAllowed(unit, ad)) throw const QuearnAdException(QuearnAdException.capped);
  QuearnNet.fullScreenUp = true;
  QuearnNet.noteFullScreen(unit);
  final calm = QuearnAds.reduceMotion;
  try {
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        fullscreenDialog: true,
        transitionDuration: calm ? Duration.zero : const Duration(milliseconds: 220),
        reverseTransitionDuration: calm ? Duration.zero : const Duration(milliseconds: 180),
        pageBuilder: (context, a, b) => _FullScreenAdPage(
          ad: ad,
          rewarded: rewarded,
          onReward: onReward,
          onShown: onShown,
          onClicked: onClicked,
        ),
        transitionsBuilder: (context, a, b, child) =>
            calm ? child : FadeTransition(opacity: a, child: child),
      ),
    );
  } finally {
    QuearnNet.fullScreenUp = false;
  }
}

class _FullScreenAdPage extends StatefulWidget {
  const _FullScreenAdPage({
    required this.ad,
    required this.rewarded,
    this.onReward,
    this.onShown,
    this.onClicked,
  });

  final QuearnAd ad;
  final bool rewarded;
  final void Function(QuearnReward reward)? onReward;
  final VoidCallback? onShown;
  final VoidCallback? onClicked;

  @override
  State<_FullScreenAdPage> createState() => _FullScreenAdPageState();
}

class _FullScreenAdPageState extends State<_FullScreenAdPage> with WidgetsBindingObserver {
  static const _closeAfterMs = 5000;

  final Stopwatch _clock = Stopwatch()..start();
  Timer? _timer;
  int _last = 0;
  bool _resumed = true;
  bool _ready = false;
  bool _dialogUp = false;
  bool _sending = false;
  bool _done = false;
  bool _granted = false;
  bool _playing = false;
  late bool _videoWanted;
  int _shownMs = 0;
  int _playedMs = 0;

  QuearnAd get _ad => widget.ad;
  int get _needMs => (_ad.rewardSeconds ?? 15) * 1000;
  bool get _canClose => widget.rewarded || _shownMs >= _closeAfterMs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _videoWanted = _ad.isVideo && _ad.mediaUrl != null && !QuearnAds.reduceMotion;
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onShown?.call());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void _onShown() {
    if (_ready) return;
    _ready = true;
    _ad.session.shown();
  }

  void _tick() {
    if (!mounted) return;
    final now = _clock.elapsedMilliseconds;
    final dt = (now - _last).clamp(0, 500).toInt();
    _last = now;
    if (!_resumed || _dialogUp) return;
    _shownMs += dt;
    if (_ready) _ad.session.tick(1.0, dt);
    if (widget.rewarded && _ready && !_done && !_sending && (!_videoWanted || _playing)) {
      _playedMs += dt;
      if (_playedMs >= _needMs) _finishReward();
    }
    setState(() {});
  }

  Future<void> _finishReward() async {
    _sending = true;
    final r = await QuearnNet.event(_ad, 'reward', ms: _playedMs);
    _done = true;
    _granted = r?['rewarded'] == true;
    if (_granted) {
      try {
        widget.onReward?.call(_ad.reward ?? const QuearnReward(amount: 1, label: 'Reward'));
      } catch (e) {
        debugPrint('QuearnAds: your onReward callback threw: $e');
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _close() async {
    if (!_canClose) return;
    if (widget.rewarded && !_done) {
      _dialogUp = true;
      final leave = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Leave without your reward?'),
          content: const Text('You will not get your reward if you leave now.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep watching')),
            TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Leave')),
          ],
        ),
      );
      _dialogUp = false;
      if (leave != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  void _click() {
    _ad.registerClick();
    widget.onClicked?.call();
  }

  Widget _pill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(18)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
      );

  Widget _topBar() {
    String? left;
    if (widget.rewarded) {
      if (_granted) {
        left = 'Reward earned';
      } else if (!_done) {
        final remain = ((_needMs - _playedMs) / 1000).ceil().clamp(0, 9999);
        left = 'Reward in ${remain}s';
      }
    }
    Widget right;
    if (_canClose) {
      right = Semantics(
        button: true,
        label: 'Close ad',
        child: GestureDetector(
          onTap: _close,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
            child: const Icon(Icons.close, color: Colors.white),
          ),
        ),
      );
    } else {
      final remain = ((_closeAfterMs - _shownMs) / 1000).ceil().clamp(1, 5);
      right = _pill('Close in $remain');
    }
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (left != null) _pill(left) else const SizedBox.shrink(),
          right,
        ],
      ),
    );
  }

  Widget _media() {
    final ad = _ad;
    if (ad.mediaUrl == null && ad.posterUrl == null) {
      // Text-only ad: mark it as drawn once the first frame is up.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onShown();
      });
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            ad.headline.isEmpty ? ad.advertiserName : ad.headline,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    return QuearnAdMedia(
      ad: ad,
      fit: BoxFit.contain,
      onShown: _onShown,
      onError: _onShown, // nothing to draw: the text panel still counts as the ad
      onPlaying: (p) {
        if (mounted) setState(() => _playing = p);
      },
      onVideoFailed: () {
        if (mounted) setState(() => _videoWanted = false);
      },
    );
  }

  Widget _panel() {
    final ad = _ad;
    return Container(
      width: double.infinity,
      color: const Color(0xFF111111),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const QuearnAdLabel(dark: false),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ad.advertiserName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFB5B5B5), fontSize: 12),
                ),
              ),
              QuearnAboutLink(ad: ad, color: const Color(0xFFB5B5B5), fontSize: 11),
            ],
          ),
          if (ad.headline.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(ad.headline,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
          ],
          if (ad.body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(ad.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFD0D0D0), fontSize: 13)),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _click,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1B6CB3),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
              ),
              child: Text(ad.cta, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _click,
                  child: SizedBox.expand(child: _media()),
                ),
              ),
              _panel(),
            ],
          ),
        ),
      ),
    );
  }
}
