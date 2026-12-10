import 'dart:async';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:waveforms_audio/waveforms_audio.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/models/models.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/utils/platform_helper.dart';
import 'artwork_theme.dart';
import 'player_seekbar.dart';
import 'widgets/audio_visualizer_layer.dart';

/// Dedicated fullscreen audio visualiser with live style & motion options.
class VisualizerScreen extends StatefulWidget {
  const VisualizerScreen({super.key});

  @override
  State<VisualizerScreen> createState() => _VisualizerScreenState();
}

class _VisualizerScreenState extends State<VisualizerScreen> {
  AudioMotionPreset _motionPreset = AudioMotionPreset.music;
  bool _showControls = true;
  bool _chromeVisible = true;
  bool _isOsFullscreen = false;
  Timer? _inactivityTimer;

  bool get _isDesktop =>
      !kIsWeb &&
      (PlatformHelper.isWindows ||
          PlatformHelper.isLinux ||
          PlatformHelper.isMacOS);

  @override
  void initState() {
    super.initState();
    if (_isDesktop) {
      unawaited(windowManager.isFullScreen().then((fs) {
        if (mounted) setState(() => _isOsFullscreen = fs);
      }));
    }
    _resetInactivityTimer();
  }

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _chromeVisible) {
        setState(() => _chromeVisible = false);
      }
    });
  }

  void _onUserActivity() {
    if (!_chromeVisible && mounted) {
      setState(() => _chromeVisible = true);
    }
    _resetInactivityTimer();
  }

  Future<void> _toggleOsFullscreen() async {
    if (!_isDesktop) return;
    final next = !_isOsFullscreen;
    await windowManager.setFullScreen(next);
    if (mounted) setState(() => _isOsFullscreen = next);
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    if (_isDesktop && _isOsFullscreen) {
      unawaited(windowManager.setFullScreen(false));
    }
    super.dispose();
  }

  static final List<VisualizerStyleOption> _activeStyles =
      AudioVisualizerView.styles.where((s) => s.id != 'off').toList();

  @override
  Widget build(BuildContext context) {
    final mediaSize = MediaQuery.sizeOf(context);
    final isCompactLandscape =
        mediaSize.width > mediaSize.height && mediaSize.shortestSide < 700;
    final track =
        context.select<AudioPlayerService, Track?>((p) => p.currentTrack);
    final settings = context.watch<SettingsService>();
    final currentStyle =
        settings.visualizerStyle == 'off' ? 'orb' : settings.visualizerStyle;

    return ArtworkTheme(
      imageUrl: track?.albumCover,
      enabled: settings.useDynamicPlayerColors,
      builder: (context, scheme) {
        final colors = <Color>[
          scheme.primary,
          scheme.secondary,
          scheme.tertiary,
        ];

        return Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent || event is KeyRepeatEvent) {
              _onUserActivity();
            }
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.keyF) {
              _toggleOsFullscreen();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            onHover: (_) => _onUserActivity(),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _onUserActivity(),
              onPointerMove: (_) => _onUserActivity(),
              child: Scaffold(
                backgroundColor: const Color(0xFF090A0F),
                body: Stack(
                  fit: StackFit.expand,
                  children: [
              if (track?.albumCover != null && track!.albumCover!.isNotEmpty)
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.22,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
                      child: CachedNetworkImage(
                        imageUrl: track.albumCover!,
                        fit: BoxFit.cover,
                        memCacheWidth: 200,
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 1.1,
                      colors: [
                        scheme.primary.withValues(alpha: 0.14),
                        const Color(0xCC090A0F),
                        const Color(0xF206070B),
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.only(
                      top: MediaQuery.viewPaddingOf(context).top),
                  child: Column(
                    children: [
                      // Top Bar (auto-hides after 5s of inactivity)
                      AnimatedOpacity(
                        opacity: _chromeVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: !_chromeVisible,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
                            child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 32,
                              color: Colors.white,
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                          if (track?.albumCover != null &&
                              track!.albumCover!.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: CachedNetworkImage(
                                imageUrl: track.albumCover!,
                                width: 38,
                                height: 38,
                                fit: BoxFit.cover,
                                memCacheWidth: 100,
                              ),
                            ),
                          ],
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  track?.title ?? 'Audio Visualiser',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (track != null)
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 12.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          // Motion preset picker
                          PopupMenuButton<AudioMotionPreset>(
                            tooltip: 'Motion Preset',
                            icon: const Icon(Icons.tune_rounded,
                                color: Colors.white70),
                            initialValue: _motionPreset,
                            onSelected: (preset) =>
                                setState(() => _motionPreset = preset),
                            itemBuilder: (_) => [
                              for (final p in AudioMotionPreset.values)
                                PopupMenuItem(
                                  value: p,
                                  child: Row(
                                    children: [
                                      Icon(
                                        _motionPreset == p
                                            ? Icons.check_rounded
                                            : Icons.circle_outlined,
                                        size: 16,
                                        color: _motionPreset == p
                                            ? scheme.primary
                                            : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        p.name[0].toUpperCase() +
                                            p.name.substring(1),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          IconButton(
                            tooltip:
                                _showControls ? 'Hide options' : 'Show options',
                            icon: Icon(
                              _showControls
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: Colors.white70,
                            ),
                            onPressed: () =>
                                setState(() => _showControls = !_showControls),
                          ),
                          if (_isDesktop)
                            IconButton(
                              tooltip: _isOsFullscreen
                                  ? 'Exit Fullscreen'
                                  : 'Fullscreen',
                              icon: Icon(
                                _isOsFullscreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                                color: Colors.white70,
                              ),
                              onPressed: _toggleOsFullscreen,
                            ),
                        ],
                      ),
                    ),
                        ),
                      ),

                    // Fullscreen Visualiser Canvas
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _showControls = !_showControls),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 8),
                          child: AudioVisualizerView(
                            styleOverride: currentStyle,
                            motionPreset: _motionPreset,
                            showWhenOff: true,
                            colors: colors,
                          ),
                        ),
                      ),
                    ),

                    // Style options + playback controls
                    if (_showControls)
                      AnimatedOpacity(
                        opacity: _chromeVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: !_chromeVisible,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                height: isCompactLandscape ? 36 : 44,
                                child: ListView.separated(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20),
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _activeStyles.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (context, index) {
                                    final style = _activeStyles[index];
                                    final selected = currentStyle == style.id;
                                    return ChoiceChip(
                                      label: Text(style.label),
                                      selected: selected,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.08),
                                      selectedColor: scheme.primary
                                          .withValues(alpha: 0.28),
                                      side: BorderSide(
                                        color: selected
                                            ? scheme.primary
                                            : Colors.white
                                                .withValues(alpha: 0.12),
                                      ),
                                      labelStyle: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? Colors.white
                                            : Colors.white70,
                                      ),
                                      onSelected: (_) =>
                                          settings.setVisualizerStyle(style.id),
                                    );
                                  },
                                ),
                              ),
                              SizedBox(height: isCompactLandscape ? 4 : 10),
                              _VisualizerBottomControls(
                                accentColor: scheme.primary,
                                seekbarStyle: settings.seekbarStyle,
                                seekbarHeight: settings.seekbarHeight,
                                wavyAmplitude: settings.wavyAmplitude,
                                compact: isCompactLandscape,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                ),
              ),
            ],
          ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VisualizerBottomControls extends StatelessWidget {
  final Color accentColor;
  final String seekbarStyle;
  final double seekbarHeight;
  final double wavyAmplitude;
  final bool compact;

  const _VisualizerBottomControls({
    required this.accentColor,
    required this.seekbarStyle,
    required this.seekbarHeight,
    required this.wavyAmplitude,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    final state = context.select<AudioPlayerService,
        ({bool isPlaying, String trackId})>(
      (p) => (
        isPlaying: p.isPlaying,
        trackId: p.currentTrack?.id.toString() ?? 'vis',
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, compact ? 6 : 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<Duration>(
            valueListenable: player.positionNotifier,
            builder: (_, __, ___) => PlayerSeekBar(
              style: seekbarStyle,
              value: player.sliderValue,
              bufferedValue: player.bufferedSliderValue,
              seed: state.trackId,
              isDark: true,
              isPlaying: state.isPlaying,
              accentColor: accentColor,
              trackHeight: seekbarHeight,
              wavyAmplitude: wavyAmplitude,
              onChanged: player.seekToSlider,
            ),
          ),
          SizedBox(height: compact ? 2 : 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(Icons.skip_previous_rounded,
                    color: Colors.white, size: compact ? 26 : 32),
                onPressed: player.previousTrack,
              ),
              const SizedBox(width: 20),
              IconButton(
                icon: Icon(
                  state.isPlaying
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_filled_rounded,
                  color: Colors.white,
                  size: compact ? 38 : 50,
                ),
                onPressed: player.togglePlayPause,
              ),
              const SizedBox(width: 20),
              IconButton(
                icon: Icon(Icons.skip_next_rounded,
                    color: Colors.white, size: compact ? 26 : 32),
                onPressed: player.nextTrack,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

