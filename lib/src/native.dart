import 'dart:async';

import 'package:flutter/material.dart';

import 'ads.dart';
import 'media.dart';
import 'model.dart';
import 'net.dart';
import 'visibility.dart';

/// A native ad drawn with your own widgets. Quearn adds the "Ad" mark and the "Ads by Quearn" link above what you
/// build. Call `ad.registerClick()` (or wrap a widget in `ad.clickable(...)`) when the viewer taps it.
class QuearnNative extends StatefulWidget {
  const QuearnNative({
    super.key,
    required this.unit,
    required this.builder,
    this.placeholder,
    this.onLoaded,
    this.onFailed,
  });

  final String unit;
  final Widget Function(BuildContext context, QuearnAd ad) builder;

  /// Shown while loading and when no ad is available. Default: nothing.
  final Widget? placeholder;
  final VoidCallback? onLoaded;
  final ValueChanged<String>? onFailed;

  @override
  State<QuearnNative> createState() => _QuearnNativeState();
}

class _QuearnNativeState extends State<QuearnNative> {
  late final AdVisibilityProbe _probe = AdVisibilityProbe(context);
  QuearnAd? _ad;
  Timer? _timer;
  bool _started = false;
  int _lastTickAt = 0;

  @override
  void initState() {
    super.initState();
    _lastTickAt = QuearnNet.nowMs;
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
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
  void didUpdateWidget(QuearnNative old) {
    super.didUpdateWidget(old);
    if (old.unit != widget.unit) {
      _ad = null;
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _probe.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final unit = widget.unit;
    try {
      final ad = await QuearnNet.load(unit, QuearnAdKind.native);
      if (!mounted || unit != widget.unit) return;
      setState(() => _ad = ad);
      widget.onLoaded?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ad == ad) ad.session.shown();
      });
    } on QuearnAdException catch (e) {
      if (mounted) widget.onFailed?.call(e.code);
    }
  }

  void _tick() {
    if (!mounted) return;
    final now = QuearnNet.nowMs;
    final dt = (now - _lastTickAt).clamp(0, 1000).toInt();
    _lastTickAt = now;
    _ad?.session.tick(_probe.fraction(), dt);
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null) return widget.placeholder ?? const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const QuearnAdLabel(dark: false),
            const Spacer(),
            QuearnAboutLink(ad: ad),
          ],
        ),
        widget.builder(context, ad),
      ],
    );
  }
}
