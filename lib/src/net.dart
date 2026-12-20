import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'model.dart';

enum QuearnAdKind { banner, native, interstitial, rewarded }

/// Talks to the serve and event endpoints, with the network's manners (30 s after a no-fill, a pause after slow_down).
class QuearnNet {
  QuearnNet._();

  @visibleForTesting
  static http.Client client = http.Client();

  static final Stopwatch _clock = Stopwatch()..start();
  static int get nowMs => _clock.elapsedMilliseconds;

  static final Map<String, int> _noFillAt = {};
  static final Map<String, int> _lastFullScreen = {};
  static final List<String> _shown = [];
  static int _quietUntil = 0;

  /// True while a full-screen ad is on screen.
  static bool fullScreenUp = false;

  static void markShown(String id) {
    _shown.remove(id);
    _shown.add(id);
    while (_shown.length > 12) {
      _shown.removeAt(0);
    }
  }

  static Map<String, String> _headers() => {
        'Content-Type': 'text/plain;charset=UTF-8',
        'Accept': 'application/json',
        if (!kIsWeb) 'User-Agent': QuearnAds.userAgent,
      };

  /// Loads one ad or throws a [QuearnAdException].
  static Future<QuearnAd> load(
    String unit,
    QuearnAdKind kind, {
    String? size,
    int? width,
    int? height,
  }) async {
    final id = unit.trim();
    if (!QuearnAds.isInitialized) throw const QuearnAdException(QuearnAdException.notInitialized);
    if (!QuearnAds.isUnit(id)) throw const QuearnAdException(QuearnAdException.invalidUnit);
    final platform = QuearnAds.platform;
    if (platform == 'unsupported') throw const QuearnAdException(QuearnAdException.unsupportedPlatform);
    final now = nowMs;
    if (now < _quietUntil) throw const QuearnAdException(QuearnAdException.slowDown);
    final key = '$id|${kind.name}';
    final at = _noFillAt[key];
    if (at != null && now - at < 30000) throw const QuearnAdException(QuearnAdException.noFill);

    var w = width;
    var h = height;
    if (kind == QuearnAdKind.interstitial || kind == QuearnAdKind.rewarded) {
      final s = QuearnAds.screenSize();
      w = s.width.round();
      h = s.height.round();
    }
    final consent = QuearnAds.consent;
    final viewer = QuearnAds.viewerId;
    final body = <String, Object>{
      'unit': id,
      'platform': platform,
      'sdk': QuearnAds.sdk,
      if (kIsWeb) 'url': Uri.base.toString() else 'bundle': QuearnAds.bundleId ?? '',
      if (size != null) 'size': size,
      if (w != null && w >= 50 && w <= 4000) 'width': w,
      if (h != null && h >= 50 && h <= 4000) 'height': h,
      if (viewer != null) 'viewer': viewer,
      if (consent.gdpr != null || consent.tcf != null || consent.usp != null || !consent.storage)
        'consent': <String, Object>{
          if (consent.gdpr != null) 'gdpr': consent.gdpr!,
          if (consent.tcf != null) 'tcf': consent.tcf!,
          if (consent.usp != null) 'usp': consent.usp!,
          'storage': consent.storage,
        },
      if (_shown.isNotEmpty) 'exclude': List<String>.of(_shown),
      'lang': ui.PlatformDispatcher.instance.locale.toLanguageTag(),
      if (QuearnAds.testMode) 'test': true,
    };

    http.Response res;
    try {
      res = await client
          .post(Uri.parse('${QuearnAds.baseUrl}/api/net/v1/serve/'), headers: _headers(), body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const QuearnAdException(QuearnAdException.timeout);
    } catch (_) {
      throw const QuearnAdException(QuearnAdException.networkError);
    }

    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      data = null;
    }
    final map = data is Map<String, dynamic> ? data : null;
    if (res.statusCode == 429) {
      final retry = map?['retryAfter'];
      final secs = retry is num ? retry.toInt().clamp(1, 600).toInt() : 30;
      _quietUntil = nowMs + secs * 1000;
      throw const QuearnAdException(QuearnAdException.slowDown);
    }
    if (map == null) {
      throw QuearnAdException(res.statusCode == 200 ? QuearnAdException.badResponse : QuearnAdException.serverError);
    }
    final adJson = map['ad'];
    if (adJson == null) {
      final reason = map['reason'] is String ? map['reason'] as String : QuearnAdException.noFill;
      if (reason == QuearnAdException.noFill) _noFillAt[key] = nowMs;
      throw QuearnAdException(reason);
    }
    final ad = QuearnAd.fromJson(adJson);
    if (ad == null) throw const QuearnAdException(QuearnAdException.badResponse);
    if (!_fits(ad, kind)) throw const QuearnAdException(QuearnAdException.wrongFormat);
    return ad;
  }

  static bool _fits(QuearnAd ad, QuearnAdKind kind) {
    switch (kind) {
      case QuearnAdKind.rewarded:
        return ad.reward != null || ad.format == 'rewarded';
      case QuearnAdKind.interstitial:
        return ad.format != 'banner' && ad.format != 'anchor' && ad.format != 'rewarded';
      case QuearnAdKind.banner:
      case QuearnAdKind.native:
        return ad.format != 'interstitial' && ad.format != 'rewarded';
    }
  }

  /// Sends an event. Returns the answer, or null when it failed (impressions and viewables just try once).
  static Future<Map<String, dynamic>?> event(QuearnAd ad, String type, {int? ms}) async {
    try {
      final res = await client
          .post(
            Uri.parse(ad.eventsUrl),
            headers: _headers(),
            body: jsonEncode(<String, Object>{'token': ad.token, 'type': type, if (ms != null) 'ms': ms}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      return d is Map<String, dynamic> ? d : null;
    } catch (_) {
      return null;
    }
  }

  /// Opens a link in the in-app browser view, or the system browser when there is none.
  static Future<void> open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView, webOnlyWindowName: '_blank');
      if (ok) return;
    } catch (_) {}
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    } catch (_) {}
  }

  /// True when enough time has passed since the last full-screen ad of this unit (at least 60 s, or the unit's own gap).
  static bool fullScreenAllowed(String unit, QuearnAd ad) {
    if (ad.isTest) return true;
    final gap = ((ad.minGapSec ?? 0) < 60 ? 60 : ad.minGapSec!) * 1000;
    final last = _lastFullScreen[unit];
    return last == null || nowMs - last >= gap;
  }

  static void noteFullScreen(String unit) => _lastFullScreen[unit] = nowMs;
}
