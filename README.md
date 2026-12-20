<p align="center"><a href="https://quearn.com/advertise/publishers/"><img src="https://quearn.com/quearn-logo.png" width="180" alt="Quearn"></a></p>

<p align="center"><strong>Ads for your Flutter app or game, from the Quearn publisher network.</strong></p>

# quearn_ads

Show Quearn network ads in Flutter apps and games: banner, native, interstitial and rewarded. One package for
Android, iPhone and Flutter web. Pure Dart: it uses `http`, `video_player`, `package_info_plus` and `url_launcher`.

> **Beta.** Written to the network's wire contract; not yet compiled or run on a device by the Quearn team.
> Please report anything odd.

## Install

Straight from GitHub, in your app's `pubspec.yaml`:

```yaml
dependencies:
  quearn_ads:
    git:
      url: https://github.com/Quearn/quearn-ads-flutter.git
      ref: 1.0.0
```

When the package is listed on pub.dev, `flutter pub add quearn_ads` does the same.

Android: make sure `android/app/src/main/AndroidManifest.xml` has
`<uses-permission android:name="android.permission.INTERNET"/>` (Flutter adds it in debug builds only).
Android 11+ apps that open links should also list `https` in `<queries>` for `url_launcher` (see its README).

## Use

```dart
import 'package:quearn_ads/quearn_ads.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await QuearnAds.initialize(publisherId: 'qpub-…');
  runApp(const MyApp());
}

// An app on both stores has one ad unit per store. Pick by platform:
final unit = QuearnUnit.of(android: 'qpub-…/…', ios: 'qpub-…/…');

QuearnBanner(unit: unit, size: QuearnAdSize.banner320x50)

final ad = await QuearnInterstitial.load(unit);
await ad.show(context);

final ad = await QuearnRewarded.load(unit);
await ad.show(context, onReward: (reward) { /* grant */ });

QuearnNative(unit: unit, builder: (context, ad) => ad.clickable(MyCard(ad)))
```

`load` throws `QuearnAdException` with a reason code (`no_fill`, `property_pending`, `wrong_app`, `capped`, …);
`QuearnAdException.message` explains it. Banners and native ads report it through `onFailed`.

## Rules the package follows

- **Test mode** is on in debug builds (`kDebugMode`). Override with `QuearnAds.initialize(testMode: …)`. Test ads
  never earn and are the only ads served before your app is approved.
- The app id (`bundle`) comes from `package_info_plus` and must match the one in your Quearn account. On Flutter web
  the page URL is sent instead.
- No ask again for the same slot within 30 seconds after a no-fill; banners refresh every 60 seconds, only while
  on screen; `429 slow_down` pauses ads.
- Impression when the ad is drawn, viewable after half the ad has been on screen for a second. Clicks go through
  the click event, then open in the in-app browser view (system browser as the fallback).
- Rewarded: the reward is given only when Quearn answers `rewarded: true`; closing early asks "Leave without
  your reward?". Interstitials can be closed after 5 seconds, and two full-screen ads of one unit are at least 60
  seconds apart (test ads are exempt).
- Every ad carries "Ad" and "Ads by Quearn". No cookies, no advertising ids. A random viewer id (kept in memory
  while the app runs) is sent only when `QuearnConsent.storage` is true and the app is not `childDirected`.
- `QuearnAds.reduceMotion = true` turns off video autoplay and fades. The device's own setting is not read.
- Sound: use `onShown` and `onClosed` of the full-screen ads to pause and resume your own audio.

## Ownership check

Add the line from your Quearn portal to your app's `app-ads.txt` on your developer website, then press
"Verify" in the portal.

## Example

`example/` is a minimal app with every ad type. Put your own publisher id and unit ids in `example/lib/main.dart`,
then:

```sh
cd example
flutter create --platforms=android,ios,web .
flutter run
```

## Licence

MIT. See [LICENSE](LICENSE).
