import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Banner sizes, in logical pixels. They match the sizes you pick for a banner unit in your publisher account.
enum QuearnAdSize {
  banner320x50(320, 50),
  banner320x100(320, 100),
  banner300x250(300, 250),
  banner728x90(728, 90),
  banner300x600(300, 600),
  banner970x250(970, 250),

  /// The full width of the screen, with a height that suits it (50 to 90).
  adaptive(0, 0);

  const QuearnAdSize(this.width, this.height);
  final int width;
  final int height;

  /// The size as the serve endpoint names it ("320x50"); null for adaptive.
  String? get wire => this == adaptive ? null : '${width}x$height';
}

/// Picks the ad unit for the platform the app runs on.
class QuearnUnit {
  QuearnUnit._();

  /// `QuearnUnit.of(android: 'qpub-…/…', ios: 'qpub-…/…')`. An app on both stores has one unit per store.
  /// On Flutter web the [web] id is used when given.
  static String of({String? android, String? ios, String? web}) {
    if (kIsWeb) return web ?? android ?? ios ?? '';
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return ios ?? android ?? web ?? '';
      case TargetPlatform.android:
        return android ?? ios ?? web ?? '';
      default:
        return android ?? ios ?? web ?? '';
    }
  }
}

/// What the viewer earned for watching a rewarded ad.
@immutable
class QuearnReward {
  const QuearnReward({required this.amount, required this.label});
  final int amount;
  final String label;
  @override
  String toString() => 'QuearnReward($amount $label)';
}

/// Privacy choices, sent with every request. Quearn ads are contextual; with [storage] false no viewer id is sent.
@immutable
class QuearnConsent {
  const QuearnConsent({this.gdpr, this.tcf, this.usp, this.storage = true});

  /// True when consent law applies to this viewer.
  final bool? gdpr;

  /// The TCF consent string, if you use a consent platform.
  final String? tcf;

  /// The US privacy string.
  final String? usp;

  /// May the SDK keep a random id for frequency caps?
  final bool storage;
}

/// Thrown by `load` and `show`. [code] is the serve endpoint's reason (`no_fill`, `unknown_unit`, `property_pending`,
/// `wrong_app`, `capped`, …) or one of the SDK's own codes.
class QuearnAdException implements Exception {
  const QuearnAdException(this.code);
  final String code;

  static const noFill = 'no_fill';
  static const invalidUnit = 'invalid_unit';
  static const notInitialized = 'not_initialized';
  static const unsupportedPlatform = 'unsupported_platform';
  static const wrongFormat = 'wrong_format';
  static const slowDown = 'slow_down';
  static const badResponse = 'bad_response';
  static const serverError = 'server_error';
  static const networkError = 'network_error';
  static const timeout = 'timeout';
  static const capped = 'capped';
  static const expired = 'expired';
  static const alreadyShown = 'already_shown';
  static const alreadyShowing = 'already_showing';
  static const notMounted = 'not_mounted';

  /// A plain-English explanation, for logs.
  String get message {
    switch (code) {
      case noFill:
        return 'Nothing to show right now. Try again later.';
      case invalidUnit:
        return 'The ad unit ID is not qpub-<16 digits>/<10 digits>.';
      case notInitialized:
        return 'Call QuearnAds.initialize() first.';
      case unsupportedPlatform:
        return 'Quearn ads run on Android, iPhone and the web.';
      case wrongFormat:
        return 'The unit is a different kind of ad than the one you asked for.';
      case slowDown:
        return 'Too many requests from this address. Ads pause for a moment.';
      case networkError:
        return 'quearn.com could not be reached.';
      case capped:
        return 'Full-screen ads keep a gap between them.';
      case expired:
        return 'This ad was loaded too long ago. Load a new one.';
      case alreadyShown:
        return 'Each loaded ad shows once.';
      case alreadyShowing:
        return 'Another full-screen ad is on screen.';
      case 'property_pending':
        return 'The app is still in review: only test ads show.';
      case 'wrong_app':
        return 'The app id does not match the one in your Quearn account.';
      case 'network_off':
        return 'The Quearn network is switched off for now.';
      default:
        return code;
    }
  }

  @override
  String toString() => 'QuearnAdException($code): $message';
}

/// Entry point: call [initialize] once before any ad.
class QuearnAds {
  QuearnAds._();

  static const String sdkVersion = '1.0.0';

  /// The `sdk` field of every request.
  static const String sdk = 'flutter-$sdkVersion';

  /// Where the ad server lives. Only tests change this.
  static String baseUrl = 'https://quearn.com';

  static final RegExp _unitRe = RegExp(r'^qpub-\d{16}/\d{10}$');
  static final RegExp _publisherRe = RegExp(r'^qpub-\d{16}$');

  static bool _initialized = false;
  static String _publisherId = '';
  static String? _bundleId;
  static String? _viewerId;
  static bool _testMode = kDebugMode;
  static bool _reduceMotion = false;
  static bool _childDirected = false;
  static QuearnConsent _consent = const QuearnConsent();

  static bool get isInitialized => _initialized;
  static String get publisherId => _publisherId;
  static String? get bundleId => _bundleId;

  /// Test ads never earn and are the only ads served before an app is approved. On in debug builds.
  static bool get testMode => _testMode;
  static set testMode(bool value) => _testMode = value;

  /// Quearn's own switch for calmer ads: no video autoplay and no fades. Never reads the device setting.
  static bool get reduceMotion => _reduceMotion;
  static set reduceMotion(bool value) => _reduceMotion = value;

  static QuearnConsent get consent => _consent;
  static set consent(QuearnConsent value) {
    _consent = value;
    _updateViewer();
  }

  static bool get childDirected => _childDirected;
  static set childDirected(bool value) {
    _childDirected = value;
    _updateViewer();
  }

  /// The random id for frequency caps, or null when storage is refused or the app is child-directed.
  static String? get viewerId => (_consent.storage && !_childDirected) ? _viewerId : null;

  /// Starts the SDK. [testMode] defaults to `kDebugMode`.
  static Future<void> initialize({
    required String publisherId,
    bool? testMode,
    bool reduceMotion = false,
    bool childDirected = false,
    QuearnConsent consent = const QuearnConsent(),
  }) async {
    if (!_publisherRe.hasMatch(publisherId.trim())) {
      debugPrint('QuearnAds: the publisher ID should look like qpub-1234567890123456.');
    }
    _publisherId = publisherId.trim();
    _testMode = testMode ?? kDebugMode;
    _reduceMotion = reduceMotion;
    _childDirected = childDirected;
    _consent = consent;
    _updateViewer();
    if (!kIsWeb) {
      try {
        _bundleId = (await PackageInfo.fromPlatform()).packageName;
      } catch (_) {
        _bundleId = null;
      }
    }
    _initialized = true;
  }

  static void _updateViewer() {
    if (_viewerId == null) {
      final r = Random.secure();
      const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
      _viewerId = List.generate(16, (_) => chars[r.nextInt(chars.length)]).join();
    }
  }

  static bool isUnit(String unit) => _unitRe.hasMatch(unit);

  /// `android`, `ios` or `web`; `unsupported` elsewhere.
  static String get platform {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'unsupported';
    }
  }

  /// The agent sent on serve and on every event. Browsers send their own on the web.
  static String get userAgent {
    if (platform == 'ios') {
      return 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) QuearnSDK/$sdkVersion (Flutter)';
    }
    return 'Mozilla/5.0 (Linux; Android 14) QuearnSDK/$sdkVersion (Flutter)';
  }

  /// The size of the screen in logical pixels.
  static ui.Size screenSize() {
    final views = ui.PlatformDispatcher.instance.views;
    if (views.isEmpty) return const ui.Size(360, 640);
    final v = views.first;
    return v.physicalSize / v.devicePixelRatio;
  }
}
