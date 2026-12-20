import 'package:flutter/material.dart';
import 'package:quearn_ads/quearn_ads.dart';

// Replace these with your own IDs from the Quearn publisher portal.
const publisherId = 'qpub-4821930475610283';
final bannerUnit = QuearnUnit.of(
  android: 'qpub-4821930475610283/1938475602',
  ios: 'qpub-4821930475610283/1938475602',
);
const interstitialUnit = 'qpub-4821930475610283/1938475603';
const rewardedUnit = 'qpub-4821930475610283/1938475604';
const nativeUnit = 'qpub-4821930475610283/1938475605';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Test mode is on in debug builds by itself. Pass testMode: true/false to override.
  await QuearnAds.initialize(publisherId: publisherId);
  runApp(const MaterialApp(home: Home()));
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int coins = 0;
  String status = '';

  Future<void> showInterstitial() async {
    try {
      final ad = await QuearnInterstitial.load(interstitialUnit);
      if (!mounted) return;
      await ad.show(context);
    } on QuearnAdException catch (e) {
      setState(() => status = e.toString());
    }
  }

  Future<void> showRewarded() async {
    try {
      final ad = await QuearnRewarded.load(rewardedUnit);
      if (!mounted) return;
      await ad.show(context, onReward: (reward) => setState(() => coins += reward.amount));
    } on QuearnAdException catch (e) {
      setState(() => status = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quearn ads')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(child: QuearnBanner(unit: bannerUnit, size: QuearnAdSize.banner320x50)),
          const SizedBox(height: 16),
          QuearnNative(
            unit: nativeUnit,
            builder: (context, ad) => ad.clickable(
              Card(
                child: ListTile(
                  title: Text(ad.headline),
                  subtitle: Text(ad.body),
                  trailing: FilledButton(onPressed: ad.registerClick, child: Text(ad.cta)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: showInterstitial, child: const Text('Show interstitial')),
          const SizedBox(height: 8),
          FilledButton(onPressed: showRewarded, child: const Text('Watch for coins')),
          const SizedBox(height: 8),
          Text('Coins: $coins'),
          if (status.isNotEmpty) Text(status),
        ],
      ),
    );
  }
}
