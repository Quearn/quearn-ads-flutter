import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'ads.dart';

/// Measures how much of a widget is on screen, with no extra package: its paint bounds against the screen and the
/// scrollables around it. Also says "not visible" while the app is in the background, the route is covered or the
/// tab is off screen. Create it in `initState`, call [update] from `didChangeDependencies`, call [dispose] in `dispose`.
class AdVisibilityProbe {
  AdVisibilityProbe(this._context) {
    final s = WidgetsBinding.instance.lifecycleState;
    _resumed = s == null || s == AppLifecycleState.resumed;
    _life = AppLifecycleListener(onStateChange: (s) => _resumed = s == AppLifecycleState.resumed);
  }

  final BuildContext _context;
  late final AppLifecycleListener _life;
  bool _resumed = true;
  ModalRoute<dynamic>? _route;
  ValueListenable<bool>? _ticker;
  ui.FlutterView? _view;

  void update() {
    _route = ModalRoute.of(_context);
    _ticker = TickerMode.getNotifier(_context);
    _view = View.maybeOf(_context);
  }

  void dispose() => _life.dispose();

  /// 0 to 1.
  double fraction() {
    try {
      if (!_resumed || !_context.mounted) return 0;
      if (!(_ticker?.value ?? true)) return 0;
      final route = _route;
      if (route != null && !route.isCurrent) return 0;
      final ro = _context.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) return 0;
      final size = ro.size;
      if (size.isEmpty) return 0;
      var rect = ro.localToGlobal(Offset.zero) & size;
      _context.visitAncestorElements((e) {
        if (e.widget is Scrollable) {
          final o = e.renderObject;
          if (o is RenderBox && o.attached && o.hasSize) {
            rect = rect.intersect(o.localToGlobal(Offset.zero) & o.size);
          }
        }
        return true;
      });
      final v = _view;
      final screen = v == null ? QuearnAds.screenSize() : v.physicalSize / v.devicePixelRatio;
      rect = rect.intersect(Offset.zero & screen);
      if (rect.isEmpty) return 0;
      return ((rect.width * rect.height) / (size.width * size.height)).clamp(0.0, 1.0).toDouble();
    } catch (_) {
      return 0;
    }
  }
}
