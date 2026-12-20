import 'dart:async';

import 'package:flutter/material.dart';

import 'ads.dart';
import 'media.dart';
import 'model.dart';
import 'net.dart';
import 'visibility.dart';

/// A banner ad. Collapses to nothing until an ad is loaded. Refreshes every 60 seconds, only while it is on screen.
class QuearnBanner extends StatefulWidget {
  const QuearnBanner({
    super.key,
    required this.unit,
    this.size = QuearnAdSize.banner320x50,
    this.onLoaded,
    this.onFailed,
    this.onClicked,
  });

  /// The banner ad unit ID, or `QuearnUnit.of(android: …, ios: …)`.
  final String unit;
  final QuearnAdSize size;
  final VoidCallback? onLoaded;

  /// Called with the reason code (for example `no_fill`) when an ad could not be loaded.
  final ValueChanged<String>? onFailed;
  final VoidCallback? onClicked;

  @override
  State<QuearnBanner> createState() => _QuearnBannerState();
}

class _QuearnBannerState extends State<QuearnBanner> {
  static const _refreshMs = 60000;
  static const _tickMs = 500;

  late final AdVisibilityProbe _probe = AdVisibilityProbe(context);
  QuearnAd? _ad;
  Timer? _timer;
  bool _loading = false;
  bool _started = false;
  int _lastLoadAt = 0;
  int _lastTickAt = 0;

  @override
  void initState() {
    super.initState();
    _lastTickAt = QuearnNet.nowMs;
    _timer = Timer.periodic(const Duration(milliseconds: _tickMs), (_) => _tick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _probe.update();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void didUpdateWidget(QuearnBanner old) {
    super.didUpdateWidget(old);
    if (old.unit != widget.unit || old.size != widget.size) {
      _ad = null;
      _lastLoadAt = 0;
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _probe.dispose();
    super.dispose();
  }

  double get _width => widget.size == QuearnAdSize.adaptive
      ? MediaQuery.sizeOf(context).width
      : widget.size.width.toDouble();

  double get _height {
    if (widget.size != QuearnAdSize.adaptive) return widget.size.height.toDouble();
    return _width >= 468 ? 90 : 50;
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    _lastLoadAt = QuearnNet.nowMs;
    final unit = widget.unit;
    try {
      final ad = await QuearnNet.load(
        unit,
        QuearnAdKind.banner,
        size: widget.size.wire,
        width: _width.round(),
        height: _height.round(),
      );
      if (!mounted || unit != widget.unit) return;
      setState(() => _ad = ad);
      widget.onLoaded?.call();
    } on QuearnAdException catch (e) {
      if (mounted) widget.onFailed?.call(e.code);
    } finally {
      _loading = false;
    }
  }

  void _tick() {
    if (!mounted) return;
    final now = QuearnNet.nowMs;
    final dt = (now - _lastTickAt).clamp(0, 1000).toInt();
    _lastTickAt = now;
    final f = _probe.fraction();
    _ad?.session.tick(f, dt);
    if (f >= 0.5 && !_loading && now - _lastLoadAt >= _refreshMs) _load();
  }

  void _click(QuearnAd ad) {
    ad.registerClick();
    widget.onClicked?.call();
  }

  Widget _picture(QuearnAd ad) {
    return QuearnAdMedia(
      key: ValueKey(ad.token),
      ad: ad,
      fit: BoxFit.contain,
      onShown: ad.session.shown,
      onError: () {
        if (mounted && _ad == ad) {
          setState(() => _ad = null);
          widget.onFailed?.call('media_error');
        }
      },
    );
  }

  Widget _text(QuearnAd ad) {
    final logo = ad.advertiserLogo ?? (ad.format == 'anchor' ? ad.mediaUrl : null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ad.session.shown();
    });
    return Container(
      color: const Color(0xFFF4F4F5),
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
      child: Row(
        children: [
          if (logo != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(logo, width: 32, height: 32, fit: BoxFit.cover,
                    errorBuilder: (c, e, s) => const SizedBox(width: 32, height: 32)),
              ),
            ),
          Expanded(
            child: Text(
              ad.headline.isEmpty ? ad.advertiserName : ad.headline,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF111111)),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFF1B6CB3), borderRadius: BorderRadius.circular(14)),
            child: Text(ad.cta, style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null) return const SizedBox.shrink();
    final pictured = ad.mediaUrl != null && ad.format != 'native' && ad.format != 'anchor';
    return Semantics(
      container: true,
      label: 'Advertisement',
      child: SizedBox(
        width: _width,
        height: _height,
        child: ClipRect(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _click(ad),
                  child: pictured ? _picture(ad) : _text(ad),
                ),
              ),
              const Positioned(left: 0, top: 0, child: QuearnAdLabel()),
              Positioned(
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: const BoxDecoration(color: Color(0xCCFFFFFF)),
                  child: QuearnAboutLink(ad: ad, color: const Color(0xFF555555), fontSize: 9),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
