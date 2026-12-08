import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../core/models/models.dart';
import '../../core/services/animated_artwork_service.dart';
import '../../core/utils/platform_helper.dart';

/// Manages fetching and playing the animated cover art HLS stream for [track],
/// exposing a single shared [VideoPlayerController] to [builder] so both the
/// cover art frame and the fullscreen bloom backdrop stay in sync.
class AnimatedArtworkScope extends StatefulWidget {
  final Track track;
  final bool enabled;
  final bool isPlaying;
  final Widget Function(BuildContext context, VideoPlayerController? controller)
      builder;

  const AnimatedArtworkScope({
    super.key,
    required this.track,
    required this.enabled,
    required this.isPlaying,
    required this.builder,
  });

  @override
  State<AnimatedArtworkScope> createState() => _AnimatedArtworkScopeState();
}

class _AnimatedArtworkScopeState extends State<AnimatedArtworkScope> {
  VideoPlayerController? _controller;
  String? _activeRequestKey;
  int _generation = 0;

  bool get _isPlatformSupported => kIsWeb || !PlatformHelper.isLinux;

  String _trackKey(Track t) => '${t.id}|${t.artist}|${t.album}|${t.title}';

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AnimatedArtworkScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keyChanged = _trackKey(oldWidget.track) != _trackKey(widget.track);
    final enabledChanged = oldWidget.enabled != widget.enabled;

    if (keyChanged || enabledChanged) {
      _sync();
    } else if (oldWidget.isPlaying != widget.isPlaying) {
      _syncPlaybackState();
    }
  }

  void _syncPlaybackState() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (widget.isPlaying) {
      if (!controller.value.isPlaying) {
        controller.play();
      }
    } else {
      if (controller.value.isPlaying) {
        controller.pause();
      }
    }
  }

  void _disposeController() {
    final old = _controller;
    _controller = null;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          old.dispose();
        } catch (_) {}
      });
    }
  }

  Future<void> _sync() async {
    final gen = ++_generation;
    final key = _trackKey(widget.track);

    if (!widget.enabled || !_isPlatformSupported) {
      _activeRequestKey = null;
      if (_controller != null) {
        _disposeController();
        if (mounted) setState(() {});
      }
      return;
    }

    if (_activeRequestKey == key && _controller != null) {
      _syncPlaybackState();
      return;
    }

    _activeRequestKey = key;
    if (_controller != null) {
      _disposeController();
      if (mounted) setState(() {});
    }

    final service = context.read<AnimatedArtworkService>();
    final result = await service.fetchForTrack(widget.track);
    if (!mounted || gen != _generation || !widget.enabled) return;

    final streamUrl = result?.preferredSquareUrl;
    if (streamUrl == null) return;

    VideoPlayerController? nextController;
    try {
      nextController = VideoPlayerController.networkUrl(
        Uri.parse(streamUrl),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await nextController.initialize();
      debugPrint(
          '[AnimatedArt] Video initialized: size=${nextController.value.size}, playing=${widget.isPlaying}');
      if (!mounted || gen != _generation || !widget.enabled) {
        await nextController.dispose();
        return;
      }
      await nextController.setVolume(0.0);
      await nextController.setLooping(true);
      if (widget.isPlaying) {
        await nextController.play();
      }
      if (!mounted || gen != _generation || !widget.enabled) {
        await nextController.dispose();
        return;
      }
      setState(() => _controller = nextController);
    } catch (e) {
      debugPrint('AnimatedArtworkScope: video init failed ($e)');
      await nextController?.dispose();
    }
  }

  @override
  void dispose() {
    _generation++;
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}

/// Renders an initialized [VideoPlayerController] smoothly faded in over static
/// artwork, clipped to [borderRadius].
class AnimatedArtworkSurface extends StatelessWidget {
  final VideoPlayerController? controller;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  const AnimatedArtworkSurface({
    super.key,
    required this.controller,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final ready = c != null &&
        c.value.isInitialized &&
        c.value.size.width > 0 &&
        c.value.size.height > 0;

    Widget child = ready
        ? RepaintBoundary(
            child: IgnorePointer(
              child: FittedBox(
                fit: fit,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: c.value.size.width,
                  height: c.value.size.height,
                  child: VideoPlayer(c),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    if (borderRadius != null) {
      child = ClipRRect(
        borderRadius: borderRadius!,
        child: child,
      );
    }

    return RepaintBoundary(
      child: AnimatedOpacity(
        opacity: ready ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
        child: child,
      ),
    );
  }
}

