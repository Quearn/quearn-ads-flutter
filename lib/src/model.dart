import 'package:flutter/widgets.dart';

import 'ads.dart';
import 'net.dart';

String _s(Map<String, dynamic> m, String k, [String d = '']) {
  final v = m[k];
  return v is String ? v : d;
}

String? _sn(Map<String, dynamic> m, String k) {
  final v = m[k];
  return v is String && v.isNotEmpty ? v : null;
}

int? _i(Object? v) => v is num ? v.round() : null;

double _d(Object? v, double d) => v is num ? v.toDouble() : d;

/// A loaded ad. Draw it with your own widgets in [QuearnNative]; call [registerClick] when the viewer taps it.
class QuearnAd {
  QuearnAd._({
    required this.id,
    required this.token,
    required this.format,
    required this.headline,
    required this.body,
    required this.cta,
    required this.advertiserName,
    required this.advertiserDomain,
    required this.advertiserLogo,
    required this.mediaUrl,
    required this.mediaMime,
    required this.mediaWidth,
    required this.mediaHeight,
    required this.durationMs,
    required this.posterUrl,
    required this.clickUrl,
    required this.eventsUrl,
    required this.aboutUrl,
    required this.expiresIn,
    required this.viewableArea,
    required this.viewableMs,
    required this.reward,
    required this.rewardSeconds,
    required this.minGapSec,
    required this.isTest,
    required this.width,
    required this.height,
  }) : _loadedAt = QuearnNet.nowMs;

  final String id;
  final String token;

  /// `native`, `image`, `animated`, `video`, `banner`, `anchor`, `interstitial` or `rewarded`.
  final String format;
  final String headline;
  final String body;
  final String cta;
  final String advertiserName;
  final String advertiserDomain;
  final String? advertiserLogo;
  final String? mediaUrl;
  final String? mediaMime;
  final int? mediaWidth;
  final int? mediaHeight;
  final int? durationMs;
  final String? posterUrl;
  final String clickUrl;
  final String eventsUrl;
  final String aboutUrl;
  final int expiresIn;
  final double viewableArea;
  final int viewableMs;
  final QuearnReward? reward;
  final int? rewardSeconds;
  final int? minGapSec;
  final bool isTest;

  /// The creative's size for banners and pictures, or 0.
  final int width;
  final int height;

  final int _loadedAt;
  AdSession? _session;

  /// True when the media is a video.
  bool get isVideo => format == 'video' || (mediaMime?.startsWith('video/') ?? false);

  /// True when the ad is too old to count an impression.
  bool get isExpired => QuearnNet.nowMs - _loadedAt > (expiresIn - 60).clamp(60, 1 << 30).toInt() * 1000;

  AdSession get session => _session ??= AdSession(this);

  /// Call when the viewer taps the ad: counts the click and opens the advertiser's page.
  Future<void> registerClick() => session.click();

  /// Wraps [child] so a tap on it counts as a click.
  Widget clickable(Widget child) =>
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: registerClick, child: child);

  static QuearnAd? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = _s(json, 'id');
    final token = _s(json, 'token');
    final click = _s(json, 'click');
    final events = _s(json, 'events');
    if (id.isEmpty || token.isEmpty || !click.startsWith('http') || !events.startsWith('http')) return null;
    final adv = json['advertiser'] is Map<String, dynamic> ? json['advertiser'] as Map<String, dynamic> : <String, dynamic>{};
    final media = json['media'] is Map<String, dynamic> ? json['media'] as Map<String, dynamic> : null;
    final size = json['size'] is Map<String, dynamic> ? json['size'] as Map<String, dynamic> : null;
    final view = json['viewable'] is Map<String, dynamic> ? json['viewable'] as Map<String, dynamic> : null;
    final rw = json['reward'] is Map<String, dynamic> ? json['reward'] as Map<String, dynamic> : null;
    final about = _s(json, 'about', 'https://quearn.com/advertise/');
    return QuearnAd._(
      id: id,
      token: token,
      format: _s(json, 'format', 'native'),
      headline: _s(json, 'headline'),
      body: _s(json, 'body'),
      cta: _s(json, 'cta', 'Learn more'),
      advertiserName: _s(adv, 'name'),
      advertiserDomain: _s(adv, 'domain'),
      advertiserLogo: _sn(adv, 'logo'),
      mediaUrl: media == null ? null : _sn(media, 'url'),
      mediaMime: media == null ? null : _sn(media, 'mime'),
      mediaWidth: media == null ? null : _i(media['w']),
      mediaHeight: media == null ? null : _i(media['h']),
      durationMs: media == null ? null : _i(media['durationMs']),
      posterUrl: _sn(json, 'poster'),
      clickUrl: click,
      eventsUrl: events,
      aboutUrl: about.startsWith('http') ? about : 'https://quearn.com/advertise/',
      expiresIn: _i(json['expiresIn']) ?? 1800,
      viewableArea: _d(view?['area'], 0.5).clamp(0.1, 1.0).toDouble(),
      viewableMs: _i(view?['ms']) ?? 1000,
      reward: rw == null
          ? null
          : QuearnReward(amount: _i(rw['amount']) ?? 1, label: _s(rw, 'label', 'Reward')),
      rewardSeconds: rw == null ? null : _i(rw['seconds']),
      minGapSec: _i(json['minGapSec']),
      isTest: json['test'] == true,
      width: size == null ? 0 : (_i(size['w']) ?? 0),
      height: size == null ? 0 : (_i(size['h']) ?? 0),
    );
  }
}

/// Sends the events of one ad and handles its clicks.
class AdSession {
  AdSession(this.ad);
  final QuearnAd ad;
  bool impressionSent = false;
  bool viewableSent = false;
  int _visibleMs = 0;
  bool _clicking = false;

  /// The ad was drawn: send the impression, once.
  void shown() {
    if (impressionSent) return;
    impressionSent = true;
    QuearnNet.markShown(ad.id);
    QuearnNet.event(ad, 'impression');
  }

  /// Call on a timer with how much of the ad is on screen (0 to 1) and the milliseconds since the last call.
  void tick(double fraction, int dtMs) {
    if (!impressionSent || viewableSent) return;
    if (fraction >= ad.viewableArea) {
      _visibleMs += dtMs;
      if (_visibleMs >= ad.viewableMs) {
        viewableSent = true;
        QuearnNet.event(ad, 'viewable', ms: _visibleMs);
      }
    } else {
      _visibleMs = 0;
    }
  }

  /// Sends the click event and opens the destination; falls back to the click link after 2.5 seconds.
  Future<void> click() async {
    if (_clicking) return;
    _clicking = true;
    try {
      String? url;
      try {
        final r = await QuearnNet.event(ad, 'click').timeout(const Duration(milliseconds: 2500));
        final u = r?['url'];
        if (u is String && u.isNotEmpty) url = u;
      } catch (_) {
        url = null;
      }
      await QuearnNet.open(url ?? ad.clickUrl);
    } finally {
      _clicking = false;
    }
  }
}
