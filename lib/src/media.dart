import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'ads.dart';
import 'model.dart';
import 'net.dart';

/// The small "Ad" mark every ad carries.
class QuearnAdLabel extends StatelessWidget {
  const QuearnAdLabel({super.key, this.dark = true});

  /// A dark chip with white text (default), or a light chip with dark text.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: dark ? const Color(0xCC000000) : const Color(0xCCFFFFFF),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        'Ad',
        style: TextStyle(
          fontSize: 10,
          height: 1.3,
          fontWeight: FontWeight.w700,
          color: dark ? Colors.white : Colors.black87,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }
}

/// The "Ads by Quearn" link.
class QuearnAboutLink extends StatelessWidget {
  const QuearnAboutLink({super.key, required this.ad, this.color = const Color(0xFF8A8A8A), this.fontSize = 10});

  final QuearnAd ad;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => QuearnNet.open(ad.aboutUrl),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          'Ads by Quearn',
          style: TextStyle(
            fontSize: fontSize,
            color: color,
            decoration: TextDecoration.underline,
            decorationColor: color,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

/// Draws an ad's picture or video: a picture scaled to fit, or a muted video that autoplays (poster first).
/// With [QuearnAds.reduceMotion] on, videos show their poster and nothing autoplays.
class QuearnAdMedia extends StatefulWidget {
  const QuearnAdMedia({
    super.key,
    required this.ad,
    this.fit = BoxFit.contain,
    this.onShown,
    this.onError,
    this.onPlaying,
    this.onVideoFailed,
    this.showSoundButton = true,
  });

  final QuearnAd ad;
  final BoxFit fit;

  /// Called once, when the first frame is drawn.
  final VoidCallback? onShown;

  /// Called when nothing could be drawn at all.
  final VoidCallback? onError;

  /// Called with true when a video starts playing and false when it stops.
  final ValueChanged<bool>? onPlaying;

  /// Called when a video cannot play (the poster or picture is shown instead).
  final VoidCallback? onVideoFailed;
  final bool showSoundButton;

  @override
  State<QuearnAdMedia> createState() => _QuearnAdMediaState();
}

class _QuearnAdMediaState extends State<QuearnAdMedia> {
  VideoPlayerController? _video;
  bool _videoReady = false;
  bool _videoFailed = false;
  bool _muted = true;
  bool _lastPlaying = false;
  bool _shown = false;
  bool _failed = false;

  bool get _wantsVideo => widget.ad.isVideo && widget.ad.mediaUrl != null && !QuearnAds.reduceMotion;

  @override
  void initState() {
    super.initState();
    if (_wantsVideo) {
      _startVideo();
    } else if (widget.ad.mediaUrl == null && widget.ad.posterUrl == null) {
      _markShown();
    }
  }

  Future<void> _startVideo() async {
    final c = VideoPlayerController.networkUrl(
      Uri.parse(widget.ad.mediaUrl!),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _video = c;
    try {
      await c.initialize();
      if (!mounted) return;
      await c.setVolume(0);
      await c.setLooping(true);
      c.addListener(_onVideo);
      await c.play();
      if (!mounted) return;
      setState(() => _videoReady = true);
      _markShown();
    } catch (_) {
      if (!mounted) return;
      setState(() => _videoFailed = true);
      widget.onVideoFailed?.call();
      if (widget.ad.posterUrl == null) {
        _fail();
      }
    }
  }

  void _onVideo() {
    final c = _video;
    if (c == null || !mounted) return;
    if (c.value.hasError) {
      c.removeListener(_onVideo);
      setState(() => _videoFailed = true);
      if (_lastPlaying) {
        _lastPlaying = false;
        widget.onPlaying?.call(false);
      }
      widget.onVideoFailed?.call();
      return;
    }
    final p = c.value.isPlaying;
    if (p != _lastPlaying) {
      _lastPlaying = p;
      widget.onPlaying?.call(p);
    }
  }

  void _markShown() {
    if (_shown) return;
    _shown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onShown?.call();
    });
  }

  void _fail() {
    if (_failed) return;
    _failed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onError?.call();
    });
  }

  @override
  void dispose() {
    _video?.removeListener(_onVideo);
    _video?.dispose();
    super.dispose();
  }

  Widget _picture(String url) {
    return Image.network(
      url,
      fit: widget.fit,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) {
        if (frame != null || sync) _markShown();
        return child;
      },
      errorBuilder: (context, error, stack) {
        _fail();
        return const SizedBox.shrink();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad;
    final c = _video;
    if (_wantsVideo && !_videoFailed) {
      final poster = ad.posterUrl;
      return Stack(
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [
          if (_videoReady && c != null)
            FittedBox(
              fit: widget.fit,
              child: SizedBox(
                width: c.value.size.width <= 0 ? 16 : c.value.size.width,
                height: c.value.size.height <= 0 ? 9 : c.value.size.height,
                child: VideoPlayer(c),
              ),
            )
          else if (poster != null)
            _picture(poster),
          if (_videoReady && widget.showSoundButton)
            Positioned(
              left: 8,
              bottom: 8,
              child: Semantics(
                button: true,
                label: _muted ? 'Turn sound on' : 'Turn sound off',
                child: GestureDetector(
                  onTap: () {
                    setState(() => _muted = !_muted);
                    c?.setVolume(_muted ? 0 : 1);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: Icon(_muted ? Icons.volume_off : Icons.volume_up, size: 16, color: Colors.white),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    // A video that cannot play, or one with reduced motion, shows its poster.
    final url = ad.isVideo ? ad.posterUrl : (ad.mediaUrl ?? ad.posterUrl);
    if (url == null) {
      if (ad.isVideo) _fail();
      return const SizedBox.shrink();
    }
    return _picture(url);
  }
}
