import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import '../../shared/universal_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/models.dart';
import '../../../core/services/addon_service.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/services/desktop_tray_service.dart';
import '../../../core/services/local_library_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/web_pip.dart';
import '../../../core/theme/aurora_icons.dart';
import '../../../core/theme/aurora_theme.dart';
import '../../../core/utils/device_spec.dart';
import '../../lyrics/lyrics_screen.dart';
import '../../queue/queue_list.dart';
import '../../queue/queue_screen.dart';
import '../../queue/queue_widgets.dart';
import '../../shared/artist_navigation.dart';
import '../../shared/marquee_text.dart';
import '../../shared/track_menu.dart';
import '../../shared/tv_focus_style.dart';
import '../animated_artwork.dart';
import '../artwork_theme.dart';
import '../audio_stats_dialog.dart';
import '../now_playing_actions.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../player_seekbar.dart';
import '../visualizer_screen.dart';
import '../../settings/settings_screen.dart' show HrirSettingsPage;

String? _playingAddonName(
    BuildContext context, AudioPlayerService player, Track track) {
  final id = player.currentProviderAddonId ?? track.addonId;
  if (id == null || id.isEmpty) return null;
  final addons = context.read<AddonService>();
  return addons.installedAddons
      .where((a) => a.id == id)
      .map((a) => addons.displayNameFor(a))
      .firstOrNull;
}

String _fmtDur(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

Widget _auroraArt(String url, double size, double radius, bool isDark) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: url.isNotEmpty
        ? Builder(
            builder: (ctx) => AppArtworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              memCacheWidth: size >= 150
                  ? null
                  : (size * MediaQuery.devicePixelRatioOf(ctx)).round(),
              errorWidget: (_, __, ___) => _auroraFallbackArt(size, isDark),
            ),
          )
        : _auroraFallbackArt(size, isDark),
  );
}

Widget _auroraFallbackArt(double size, bool isDark) {
  return Container(
    width: size,
    height: size,
    color: isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EC),
    child: Icon(
      Icons.music_note_rounded,
      size: size * 0.45,
      color: isDark ? Colors.white38 : Colors.black38,
    ),
  );
}

void showAuroraExpandedPlayer(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    constraints: const BoxConstraints(maxWidth: double.infinity),
    backgroundColor: Colors.transparent,
    builder: (_) => const AuroraExpandedMobilePlayer(),
  );
}

void openAuroraDesktopFullscreen(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) => const AuroraDesktopFullscreenPlayer(),
      transitionsBuilder: (_, animation, __, child) {
        final tween = Tween(begin: const Offset(0, 1), end: Offset.zero)
            .chain(CurveTween(curve: Curves.easeOutCubic));
        return SlideTransition(position: animation.drive(tween), child: child);
      },
      transitionDuration: const Duration(milliseconds: 360),
    ),
  );
}

/// Aurora floating tinted mobile mini-player.
class AuroraMobileMiniBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;

  const AuroraMobileMiniBar({
    super.key,
    required this.track,
    required this.player,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final snap = context.select<AudioPlayerService, ({bool isPlaying, bool isBuffering})>(
      (p) => (isPlaying: p.isPlaying, isBuffering: p.isBuffering),
    );
    final textColor = isDark ? Colors.white : Colors.black;
    final subColor = isDark ? Colors.white60 : Colors.black54;

    return ArtworkTheme(
      imageUrl: track.displayImage,
      enabled: false,
      builder: (context, scheme) {
        final cardBg = Color.alphaBlend(
          scheme.primary.withValues(alpha: isDark ? 0.20 : 0.14),
          AuroraTheme.cardBackground(isDark, scheme.primary),
        );
        return GestureDetector(
          onTap: () => showAuroraExpandedPlayer(context),
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -280) {
              showAuroraExpandedPlayer(context);
            } else if ((details.primaryVelocity ?? 0) > 320) {
              player.clearQueue();
            }
          },
          child: Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.28),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          _auroraArt(track.displayImage, 42, 11, isDark),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MarqueeText(
                                  track.title,
                                  style: TextStyle(
                                    color: textColor,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                MarqueeText(
                                  track.artist,
                                  style: TextStyle(color: subColor, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          Consumer<LocalLibraryService>(
                            builder: (context, lib, _) {
                              final isFav = lib.isFavourite(track.id);
                              return IconButton(
                                icon: Icon(
                                  isFav
                                      ? Broken.heart_filled
                                      : Broken.heart,
                                  color: isFav ? scheme.primary : subColor,
                                  size: 20,
                                ),
                                onPressed: () => lib.toggleFavourite(
                                  track,
                                  addonService: context.read<AddonService>(),
                                ),
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                constraints: const BoxConstraints(),
                              );
                            },
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: player.togglePlayPause,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: snap.isBuffering
                                  ? Center(
                                      child: SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: scheme.onPrimary,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      snap.isPlaying
                                          ? Broken.pause
                                          : Broken.play,
                                      color: scheme.onPrimary,
                                      size: 22,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ValueListenableBuilder<Duration>(
                    valueListenable: player.positionNotifier,
                    builder: (_, __, ___) => LinearProgressIndicator(
                      value: (player.sliderValue / 1000).clamp(0.0, 1.0),
                      minHeight: 3,
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Aurora tinted floating desktop player bar.
class AuroraDesktopBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;
  final bool isLyricsOpen;
  final VoidCallback onLyricsTap;
  final VoidCallback onCloseLyrics;

  const AuroraDesktopBar({
    super.key,
    required this.track,
    required this.player,
    required this.isDark,
    required this.isLyricsOpen,
    required this.onLyricsTap,
    required this.onCloseLyrics,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final snap = context.select<
        AudioPlayerService,
        ({
          bool isPlaying,
          bool isBuffering,
          bool shuffleEnabled,
          LoopMode loopMode,
          String? qualityLabel,
        })>(
      (p) => (
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffleEnabled: p.shuffleEnabled,
        loopMode: p.loopMode,
        qualityLabel: p.qualityLabel,
      ),
    );
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;

    return ArtworkTheme(
      imageUrl: track.displayImage,
      enabled: false,
      builder: (context, scheme) {
        final barBg = Color.alphaBlend(
          scheme.primary.withValues(alpha: isDark ? 0.16 : 0.12),
          AuroraTheme.cardBackground(isDark, scheme.primary),
        );
        return Container(
          decoration: BoxDecoration(
            color: barBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: scheme.primary.withValues(alpha: 0.24),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.24),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              SizedBox(
                width: 260,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        onCloseLyrics();
                        openAuroraDesktopFullscreen(context);
                      },
                      child: _auroraArt(track.displayImage, 48, 12, isDark),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          onCloseLyrics();
                          openAuroraDesktopFullscreen(context);
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MarqueeText(
                              track.title,
                              style: TextStyle(
                                color: fg,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            MarqueeText(
                              track.artist,
                              style: TextStyle(color: muted, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Consumer<LocalLibraryService>(
                      builder: (context, lib, _) {
                        final isFav = lib.isFavourite(track.id);
                        return IconButton(
                          icon: Icon(
                            isFav
                                ? Broken.heart_filled
                                : Broken.heart,
                            color: isFav ? scheme.primary : muted,
                            size: 20,
                          ),
                          onPressed: () => lib.toggleFavourite(
                            track,
                            addonService: context.read<AddonService>(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: const Icon(Broken.shuffle, size: 19),
                          color: snap.shuffleEnabled ? scheme.primary : muted,
                          onPressed: player.toggleShuffle,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 16),
                        IconButton(
                          icon: const Icon(Broken.previous, size: 26),
                          color: fg,
                          onPressed: player.previousTrack,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 14),
                        InkWell(
                          onTap: player.togglePlayPause,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: snap.isBuffering
                                ? Center(
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: scheme.onPrimary,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    snap.isPlaying
                                        ? Broken.pause
                                        : Broken.play,
                                    color: scheme.onPrimary,
                                    size: 22,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        IconButton(
                          icon: const Icon(Broken.next, size: 26),
                          color: fg,
                          onPressed: player.nextTrack,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 16),
                        IconButton(
                          icon: Icon(
                            snap.loopMode == LoopMode.one
                                ? Broken.repeate_one
                                : Broken.repeate_music,
                            size: 19,
                          ),
                          color: snap.loopMode != LoopMode.off
                              ? scheme.primary
                              : muted,
                          onPressed: player.toggleLoop,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    ValueListenableBuilder<Duration>(
                      valueListenable: player.positionNotifier,
                      builder: (_, pos, __) => Row(
                        children: [
                          Text(
                            _fmtDur(pos),
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              child: PlayerSeekBar(
                                style: 'normal',
                                value: player.sliderValue,
                                bufferedValue: player.bufferedSliderValue,
                                seed: track.id,
                                isDark: isDark,
                                isPlaying: snap.isPlaying,
                                accentColor: scheme.primary,
                                trackHeight:
                                    math.max(settings.seekbarHeight, 4.5),
                                wavyAmplitude: settings.wavyAmplitude,
                                onChanged: player.seekToSlider,
                              ),
                            ),
                          ),
                          Text(
                            _fmtDur(player.duration),
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                    if (settings.showQualityBadges)
                      GestureDetector(
                        onTap: () => showAudioStatsDialog(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            snap.qualityLabel ?? 'Audio',
                            style: TextStyle(
                              color: scheme.primary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      icon: Icon(
                        Broken.music_playlist,
                        color: muted,
                        size: 21,
                      ),
                      tooltip: AppStrings.of(context).addToLibrary,
                      onPressed: () =>
                          showAddTracksToLibrarySheet(context, [track]),
                    ),
                    IconButton(
                      icon: Icon(
                        Broken.message_text,
                        color: isLyricsOpen ? scheme.primary : muted,
                        size: 20,
                      ),
                      onPressed: onLyricsTap,
                    ),
                    IconButton(
                      icon: Icon(Broken.row_vertical, color: muted, size: 20),
                      onPressed: () {
                        onCloseLyrics();
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => const QueueScreen(),
                        );
                      },
                    ),
                    if (context.read<DesktopTrayService>().isSupported)
                      IconButton(
                        icon: Icon(
                          Icons.picture_in_picture_alt_rounded,
                          color: muted,
                          size: 19,
                        ),
                        onPressed: () {
                          onCloseLyrics();
                          context.read<DesktopTrayService>().enterMiniPlayer();
                        },
                      ),
                    IconButton(
                      icon: Icon(Icons.open_in_full_rounded, color: muted, size: 19),
                      onPressed: () {
                        onCloseLyrics();
                        openAuroraDesktopFullscreen(context);
                      },
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Aurora mobile fullscreen player with colored aura, squircle transport,
/// left-aligned metadata, and bottom utility pills.
class AuroraExpandedMobilePlayer extends StatelessWidget {
  const AuroraExpandedMobilePlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final snap = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          bool isBuffering,
          bool shuffleEnabled,
          LoopMode loopMode,
          String? qualityLabel,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffleEnabled: p.shuffleEnabled,
        loopMode: p.loopMode,
        qualityLabel: p.qualityLabel,
      ),
    );
    final track = snap.track;
    if (track == null) return const SizedBox.shrink();

    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final pad = MediaQuery.of(context).viewPadding;
    final size = MediaQuery.of(context).size;
    final isLandscapeMobile =
        size.width > size.height && size.shortestSide < 700;
    final artSize = isLandscapeMobile
        ? (size.height - pad.top - pad.bottom - 28).clamp(160.0, 320.0)
        : math.min(
            (size.width - 40).clamp(200.0, 400.0),
            (size.height - pad.top - pad.bottom - 310).clamp(200.0, 400.0),
          );

    return AnimatedArtworkScope(
      track: track,
      enabled: settings.animatedCoverArt,
      isPlaying: snap.isPlaying,
      builder: (context, animController) => ArtworkTheme(
        imageUrl: track.displayImage,
        enabled: settings.useDynamicPlayerColors,
        builder: (context, scheme) {
          final bgTop = Color.alphaBlend(
            scheme.primary.withValues(alpha: isDark ? 0.28 : 0.18),
            AuroraTheme.scaffoldBackground(isDark, scheme.primary),
          );
          final bgBottom = AuroraTheme.scaffoldBackground(isDark, scheme.primary);

          final topBar = Row(
            children: [
              IconButton(
                icon: Icon(Broken.arrow_down_2, color: fg, size: 30),
                onPressed: () => Navigator.of(context).pop(),
              ),
              const Spacer(),
              if (settings.showQualityBadges)
                GestureDetector(
                  onTap: () => showAudioStatsDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      snap.qualityLabel ?? 'Audio',
                      style: TextStyle(
                        color: scheme.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              if (_playingAddonName(context, player, track) case final src?) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    src,
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.85),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (!kIsWeb)
                IconButton(
                  tooltip: 'Visualiser',
                  icon: Icon(Icons.graphic_eq_rounded, color: fg),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const VisualizerScreen(),
                    ),
                  ),
                ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: fg),
                onSelected: (value) {
                  if (value == 'add_library') {
                    showAddTracksToLibrarySheet(context, [track]);
                  } else if (value == 'share') {
                    shareCurrentTrack(context, track);
                  } else if (value == 'artist') {
                    openArtistForTrack(context, track);
                  } else if (value == 'download') {
                    downloadTrackWithFeedback(context, track);
                  } else if (value == 'radio') {
                    toggleRadio(context, player, track);
                  } else if (value == 'cast') {
                    openCastOutputSwitcher(context);
                  } else if (value == 'sleep_timer') {
                    showSleepTimerSheet(context);
                  } else if (value == 'binaural') {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const HrirSettingsPage()),
                    );
                  }
                },
                itemBuilder: (ctx) {
                  final s = AppStrings.of(ctx);
                  final radioActive = player.radioSeed != null;
                  return [
                    const PopupMenuItem(
                      value: 'share',
                      child: Row(
                        children: [
                          Icon(Icons.share_rounded, size: 18),
                          SizedBox(width: 10),
                          Text('Share'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'add_library',
                      child: Row(
                        children: [
                          const Icon(Broken.music_playlist, size: 18),
                          const SizedBox(width: 10),
                          Text(s.addToLibrary),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'artist',
                      child: Row(
                        children: [
                          const Icon(Broken.user, size: 18),
                          const SizedBox(width: 10),
                          Text(s.goToArtist),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'download',
                      child: Row(
                        children: [
                          const Icon(Broken.document_download, size: 18),
                          const SizedBox(width: 10),
                          Text(s.downloadLabel),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'sleep_timer',
                      child: Row(
                        children: [
                          const Icon(Icons.bedtime_outlined, size: 18),
                          const SizedBox(width: 10),
                          Text(s.sleepTimer),
                        ],
                      ),
                    ),
                    if (!kIsWeb)
                      const PopupMenuItem(
                        value: 'binaural',
                        child: Row(
                          children: [
                            Icon(Icons.surround_sound_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('Immersive 3D Audio'),
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      value: 'radio',
                      child: Row(
                        children: [
                          Icon(Broken.radio,
                              size: 18,
                              color: radioActive ? scheme.primary : null),
                          const SizedBox(width: 10),
                          Text(radioActive ? s.stopRadio : s.startRadio),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'cast',
                      child: Row(
                        children: [
                          const Icon(Icons.cast_rounded, size: 18),
                          const SizedBox(width: 10),
                          Text(s.castOutput),
                        ],
                      ),
                    ),
                  ];
                },
              ),
            ],
          );

          final artworkBox = Container(
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.40),
                  blurRadius: 34,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _auroraArt(track.displayImage, artSize, 22, isDark),
                AnimatedArtworkSurface(
                  controller: animController,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.circular(22),
                ),
              ],
            ),
          );

          final titleRow = Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MarqueeText(
                      track.title,
                      style: TextStyle(
                        color: fg,
                        fontSize: isLandscapeMobile ? 19 : 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: () => openArtistByName(context, track.artist),
                      child: MarqueeText(
                        track.artist,
                        style: TextStyle(
                          color: muted,
                          fontSize: isLandscapeMobile ? 13.5 : 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Consumer<LocalLibraryService>(
                builder: (context, lib, _) {
                  final isFav = lib.isFavourite(track.id);
                  return IconButton(
                    icon: Icon(
                      isFav ? Broken.heart_filled : Broken.heart,
                      color: isFav ? scheme.primary : muted,
                      size: 26,
                    ),
                    onPressed: () => lib.toggleFavourite(
                      track,
                      addonService: context.read<AddonService>(),
                    ),
                  );
                },
              ),
            ],
          );

          final seekbarBox = ValueListenableBuilder<Duration>(
            valueListenable: player.positionNotifier,
            builder: (_, pos, __) => Column(
              children: [
                PlayerSeekBar(
                  style: 'wavy',
                  value: player.sliderValue,
                  bufferedValue: player.bufferedSliderValue,
                  seed: track.id,
                  isDark: isDark,
                  isPlaying: snap.isPlaying,
                  accentColor: scheme.primary,
                  trackHeight: 5.5,
                  wavyAmplitude: 4.5,
                  onChanged: player.seekToSlider,
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_fmtDur(pos),
                        style: TextStyle(color: muted, fontSize: 12)),
                    Text(_fmtDur(player.duration),
                        style: TextStyle(color: muted, fontSize: 12)),
                  ],
                ),
              ],
            ),
          );

          final transportRow = Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: const Icon(Broken.shuffle, size: 22),
                color: snap.shuffleEnabled ? scheme.primary : muted,
                onPressed: player.toggleShuffle,
              ),
              IconButton(
                icon: Icon(Broken.previous, size: 30, color: fg),
                onPressed: player.previousTrack,
              ),
              InkWell(
                onTap: player.togglePlayPause,
                borderRadius: BorderRadius.circular(snap.isPlaying ? 20 : 34),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: isLandscapeMobile ? 56 : 68,
                  height: isLandscapeMobile ? 56 : 68,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius:
                        BorderRadius.circular(snap.isPlaying ? 20 : 34),
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: snap.isBuffering
                      ? Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: scheme.onPrimary,
                            ),
                          ),
                        )
                      : Icon(
                          snap.isPlaying ? Broken.pause : Broken.play,
                          color: scheme.onPrimary,
                          size: isLandscapeMobile ? 32 : 38,
                        ),
                ),
              ),
              IconButton(
                icon: Icon(Broken.next, size: 36, color: fg),
                onPressed: player.nextTrack,
              ),
              IconButton(
                icon: Icon(
                  snap.loopMode == LoopMode.one
                      ? Broken.repeate_one
                      : Broken.repeate_music,
                  size: 24,
                ),
                color: snap.loopMode != LoopMode.off ? scheme.primary : muted,
                onPressed: player.toggleLoop,
              ),
            ],
          );

          final bottomRow = Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(Broken.message_text, color: muted, size: 22),
                tooltip: AppStrings.of(context).lyrics,
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => const LyricsScreen(),
                ),
              ),
              const SizedBox(width: 24),
              IconButton(
                icon: Icon(Broken.row_vertical, color: muted, size: 22),
                tooltip: AppStrings.of(context).queue,
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => const QueueScreen(),
                ),
              ),
            ],
          );

          return Container(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bgTop, bgBottom],
              ),
            ),
            padding: isLandscapeMobile
                ? EdgeInsets.fromLTRB(
                    20 + pad.left, 10 + pad.top, 20 + pad.right, 10 + pad.bottom)
                : EdgeInsets.fromLTRB(22, 6 + pad.top, 22, 16 + pad.bottom),
            child: isLandscapeMobile
                ? Row(
                    children: [
                      Center(child: artworkBox),
                      const SizedBox(width: 24),
                      Expanded(
                        child: SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight:
                                  size.height - pad.top - pad.bottom - 20,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                topBar,
                                titleRow,
                                seekbarBox,
                                transportRow,
                                bottomRow,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      topBar,
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            artworkBox,
                            titleRow,
                            seekbarBox,
                            transportRow,
                            bottomRow,
                          ],
                        ),
                      ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// Aurora wide-screen desktop fullscreen player: balanced 2-pane split with
/// tinted card right panel and squircle transport controls.
class AuroraDesktopFullscreenPlayer extends StatefulWidget {
  const AuroraDesktopFullscreenPlayer({super.key});

  @override
  State<AuroraDesktopFullscreenPlayer> createState() =>
      _AuroraDesktopFullscreenPlayerState();
}

class _AuroraDesktopFullscreenPlayerState
    extends State<AuroraDesktopFullscreenPlayer> {
  int _tab = 1; // 0 = Queue, 1 = Lyrics
  double? _dragProportion;
  final GlobalKey<PopupMenuButtonState<String>> _menuKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final player = context.read<AudioPlayerService>();
    final snap = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          bool isBuffering,
          bool shuffleEnabled,
          LoopMode loopMode,
          String? qualityLabel,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffleEnabled: p.shuffleEnabled,
        loopMode: p.loopMode,
        qualityLabel: p.qualityLabel,
      ),
    );
    final track = snap.track;
    if (track == null) return const SizedBox.shrink();

    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final s = AppStrings.of(context);

    return Focus(
      autofocus: !DeviceSpec.isTv,
      canRequestFocus: !DeviceSpec.isTv,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (!DeviceSpec.isTv && event.logicalKey == LogicalKeyboardKey.space) {
          player.togglePlayPause();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).maybePop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedArtworkScope(
        track: track,
        enabled: settings.animatedCoverArt,
        isPlaying: snap.isPlaying,
        builder: (context, animController) => ArtworkTheme(
          imageUrl: track.displayImage,
          enabled: settings.useDynamicPlayerColors,
          builder: (context, scheme) {
            final bg = Color.alphaBlend(
              scheme.primary.withValues(alpha: isDark ? 0.14 : 0.10),
              AuroraTheme.scaffoldBackground(isDark, scheme.primary),
            );
            final panelBg = Color.alphaBlend(
              scheme.primary.withValues(alpha: isDark ? 0.12 : 0.08),
              AuroraTheme.cardBackground(isDark, scheme.primary),
            );

            return Scaffold(
              backgroundColor: bg,
              body: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      24, 24 + MediaQuery.viewPaddingOf(context).top, 24, 24),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final rawProp =
                          _dragProportion ?? settings.fullscreenLeftPaneProportion;
                      final proportion = DeviceSpec.isTv
                          ? rawProp.clamp(0.44, 0.56)
                          : rawProp;
                      final paneW = (constraints.maxWidth * proportion) - 12;
                      final compact =
                          DeviceSpec.isTv || constraints.maxHeight < 620;
                      final artSize = compact
                          ? (constraints.maxHeight * 0.42).clamp(150.0, 280.0)
                          : null;
                      final artBox = Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.36),
                              blurRadius: compact ? 24 : 40,
                              offset: Offset(0, compact ? 10 : 18),
                            ),
                          ],
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _auroraArt(track.displayImage, 420, 24, isDark),
                            AnimatedArtworkSurface(
                              controller: animController,
                              fit: BoxFit.cover,
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ],
                        ),
                      );
                      return Row(
                        children: [
                          SizedBox(
                            width: paneW,
                            child: Column(
                          children: [
                            Row(
                              children: [
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: () => Navigator.of(context).pop(),
                                  child: IconButton(
                                    padding: compact
                                        ? EdgeInsets.zero
                                        : const EdgeInsets.all(8),
                                    constraints: compact
                                        ? const BoxConstraints()
                                        : null,
                                    icon: Icon(Broken.arrow_left_2,
                                        size: compact ? 20 : 24, color: fg),
                                    onPressed: () => Navigator.of(context).pop(),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: compact ? 2 : 6),
                            MarqueeText(
                              track.title,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: fg,
                                fontSize: compact ? 18 : 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: compact ? 2 : 4),
                            GestureDetector(
                              onTap: () => openArtistForTrack(context, track),
                              child: MarqueeText(
                                track.artist,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: muted, fontSize: compact ? 13 : 15),
                              ),
                            ),
                            SizedBox(height: compact ? 8 : 14),
                            if (artSize != null)
                              SizedBox(
                                width: artSize,
                                height: artSize,
                                child: artBox,
                              )
                            else
                              Flexible(
                                flex: 6,
                                child: AspectRatio(
                                  aspectRatio: 1,
                                  child: artBox,
                                ),
                              ),
                            SizedBox(height: compact ? 8 : 12),
                            Expanded(
                              flex: artSize != null ? 1 : 0,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.topCenter,
                                child: SizedBox(
                                  width: paneW,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (settings.showQualityBadges)
                                  GestureDetector(
                                    onTap: () => showAudioStatsDialog(context),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: scheme.primary
                                            .withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        snap.qualityLabel ?? 'Audio',
                                        style: TextStyle(
                                          color: scheme.primary,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_playingAddonName(context, player, track)
                                    case final src?) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: (isDark
                                              ? Colors.white
                                              : Colors.black)
                                          .withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      src,
                                      style: TextStyle(
                                        color: fg.withValues(alpha: 0.85),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: () => showAddTracksToLibrarySheet(
                                      context, [track]),
                                  child: IconButton(
                                    icon: Icon(Broken.music_playlist,
                                        color: muted),
                                    tooltip: AppStrings.of(context).addToLibrary,
                                    onPressed: () => showAddTracksToLibrarySheet(
                                        context, [track]),
                                  ),
                                ),
                                if (!kIsWeb)
                                  TvFocusable(
                                    showBorder: false,
                                    onActivate: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const VisualizerScreen(),
                                      ),
                                    ),
                                    child: IconButton(
                                      tooltip: 'Visualiser',
                                      icon: Icon(
                                        Icons.graphic_eq_rounded,
                                        color: muted,
                                      ),
                                      onPressed: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => const VisualizerScreen(),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (!DeviceSpec.isTv &&
                                    (context
                                            .read<DesktopTrayService>()
                                            .isSupported ||
                                        kIsWeb))
                                  TvFocusable(
                                    showBorder: false,
                                    onActivate: () {
                                      if (kIsWeb) {
                                        WebPipService.toggle(player);
                                      } else {
                                        context
                                            .read<DesktopTrayService>()
                                            .enterMiniPlayer();
                                      }
                                    },
                                    child: IconButton(
                                      icon: Icon(
                                        Icons.picture_in_picture_alt_rounded,
                                        color: muted,
                                      ),
                                      onPressed: () {
                                        if (kIsWeb) {
                                          WebPipService.toggle(player);
                                        } else {
                                          context
                                              .read<DesktopTrayService>()
                                              .enterMiniPlayer();
                                        }
                                      },
                                    ),
                                  ),
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: () =>
                                      _menuKey.currentState?.showButtonMenu(),
                                  child: PopupMenuButton<String>(
                                    key: _menuKey,
                                    icon: Icon(Icons.more_vert_rounded,
                                        color: muted),
                                  onSelected: (value) {
                                    if (value == 'share') {
                                      shareCurrentTrack(context, track);
                                    } else if (value == 'artist') {
                                      openArtistForTrack(context, track);
                                    } else if (value == 'album') {
                                      openAlbumForTrack(context, track);
                                    } else if (value == 'download') {
                                      downloadTrackWithFeedback(context, track);
                                    } else if (value == 'radio') {
                                      toggleRadio(context, player, track);
                                    } else if (value == 'cast') {
                                      openCastOutputSwitcher(context);
                                    } else if (value == 'sleep_timer') {
                                      showSleepTimerSheet(context);
                                    } else if (value == 'binaural') {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                            builder: (_) =>
                                                const HrirSettingsPage()),
                                      );
                                    }
                                  },
                                  itemBuilder: (ctx) {
                                    final s = AppStrings.of(ctx);
                                    final radioActive = player.radioSeed != null;
                                    return [
                                      const PopupMenuItem(
                                        value: 'share',
                                        child: Row(
                                          children: [
                                            Icon(Icons.share_rounded, size: 18),
                                            SizedBox(width: 10),
                                            Text('Share'),
                                          ],
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'artist',
                                        child: Row(
                                          children: [
                                            const Icon(Broken.user, size: 18),
                                            const SizedBox(width: 10),
                                            Text(s.goToArtist),
                                          ],
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'album',
                                        enabled: trackHasAlbum(track),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.album_outlined,
                                                size: 18),
                                            const SizedBox(width: 10),
                                            Text(s.goToAlbum),
                                          ],
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'sleep_timer',
                                        child: Row(
                                          children: [
                                            const Icon(Icons.bedtime_outlined,
                                                size: 18),
                                            const SizedBox(width: 10),
                                            Text(s.sleepTimer),
                                          ],
                                        ),
                                      ),
                                      if (!kIsWeb)
                                        const PopupMenuItem(
                                          value: 'binaural',
                                          child: Row(
                                            children: [
                                              Icon(
                                                  Icons
                                                      .surround_sound_outlined,
                                                  size: 18),
                                              SizedBox(width: 10),
                                              Text('Immersive 3D Audio'),
                                            ],
                                          ),
                                        ),
                                      if (canDownloadTrack(ctx, track))
                                        PopupMenuItem(
                                          value: 'download',
                                          child: Row(
                                            children: [
                                              const Icon(
                                                  Broken.document_download,
                                                  size: 18),
                                              const SizedBox(width: 10),
                                              Text(s.downloadLabel),
                                            ],
                                          ),
                                        ),
                                      PopupMenuItem(
                                        value: 'radio',
                                        child: Row(
                                          children: [
                                            Icon(Broken.radio,
                                                size: 18,
                                                color: radioActive
                                                    ? scheme.primary
                                                    : null),
                                            const SizedBox(width: 10),
                                            Text(radioActive
                                                ? s.stopRadio
                                                : s.startRadio),
                                          ],
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'cast',
                                        child: Row(
                                          children: [
                                            const Icon(Icons.cast_rounded,
                                                size: 18),
                                            const SizedBox(width: 10),
                                            Text(s.castOutput),
                                          ],
                                        ),
                                      ),
                                    ];
                                  },
                                ),
                                ),
                              ],
                            ),
                            SizedBox(height: compact ? 8 : 14),
                            ValueListenableBuilder<Duration>(
                              valueListenable: player.positionNotifier,
                              builder: (_, pos, __) => Row(
                                children: [
                                  Text(_fmtDur(pos),
                                      style:
                                          TextStyle(color: muted, fontSize: 12)),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      child: PlayerSeekBar(
                                        style: settings.seekbarStyle,
                                        value: player.sliderValue,
                                        bufferedValue:
                                            player.bufferedSliderValue,
                                        seed: track.id,
                                        isDark: isDark,
                                        isPlaying: snap.isPlaying,
                                        accentColor: scheme.primary,
                                        trackHeight: math.max(
                                            settings.seekbarHeight, 4.5),
                                        wavyAmplitude: settings.wavyAmplitude,
                                        onChanged: player.seekToSlider,
                                      ),
                                    ),
                                  ),
                                  Text(_fmtDur(player.duration),
                                      style:
                                          TextStyle(color: muted, fontSize: 12)),
                                ],
                              ),
                            ),
                            SizedBox(height: compact ? 10 : 18),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: player.toggleShuffle,
                                  child: IconButton(
                                    icon: Icon(Broken.shuffle,
                                        size: compact ? 20 : 24),
                                    color: snap.shuffleEnabled
                                        ? scheme.primary
                                        : muted,
                                    onPressed: player.toggleShuffle,
                                  ),
                                ),
                                SizedBox(width: compact ? 12 : 18),
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: player.previousTrack,
                                  child: IconButton(
                                    icon: Icon(Broken.previous,
                                        size: compact ? 30 : 40, color: fg),
                                    onPressed: player.previousTrack,
                                  ),
                                ),
                                SizedBox(width: compact ? 12 : 18),
                                TvFocusable(
                                  showBorder: false,
                                  autofocus: true,
                                  onActivate: player.togglePlayPause,
                                  child: InkWell(
                                    onTap: player.togglePlayPause,
                                    borderRadius: BorderRadius.circular(
                                        compact ? 16 : 22),
                                    child: Container(
                                      width: compact ? 52 : 70,
                                      height: compact ? 52 : 70,
                                      decoration: BoxDecoration(
                                        color: scheme.primary,
                                        borderRadius: BorderRadius.circular(
                                            compact ? 16 : 22),
                                      ),
                                      child: snap.isBuffering
                                          ? Center(
                                              child: SizedBox(
                                                width: compact ? 22 : 28,
                                                height: compact ? 22 : 28,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 3,
                                                  color: scheme.onPrimary,
                                                ),
                                              ),
                                            )
                                          : Icon(
                                              snap.isPlaying
                                                  ? Broken.pause
                                                  : Broken.play,
                                              color: scheme.onPrimary,
                                              size: compact ? 30 : 40,
                                            ),
                                    ),
                                  ),
                                ),
                                SizedBox(width: compact ? 12 : 18),
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: player.nextTrack,
                                  child: IconButton(
                                    icon: Icon(Broken.next,
                                        size: compact ? 30 : 40, color: fg),
                                    onPressed: player.nextTrack,
                                  ),
                                ),
                                SizedBox(width: compact ? 12 : 18),
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: player.toggleLoop,
                                  child: IconButton(
                                    icon: Icon(
                                      snap.loopMode == LoopMode.one
                                          ? Broken.repeate_one
                                          : Broken.repeate_music,
                                      size: compact ? 20 : 24,
                                    ),
                                    color: snap.loopMode != LoopMode.off
                                        ? scheme.primary
                                        : muted,
                                    onPressed: player.toggleLoop,
                                  ),
                                ),
                              ],
                            ),
                            ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (DeviceSpec.isTv) ...[
                              SizedBox(height: compact ? 6 : 14),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Consumer<LocalLibraryService>(
                                    builder: (context, lib, _) {
                                      final isFav = lib.isFavourite(track.id);
                                      return TvFocusable(
                                        showBorder: false,
                                        onActivate: () => lib.toggleFavourite(
                                          track,
                                          addonService:
                                              context.read<AddonService>(),
                                        ),
                                        child: IconButton(
                                          icon: Icon(
                                            isFav
                                                ? Broken.heart_filled
                                                : Broken.heart,
                                            color: isFav
                                                ? scheme.primary
                                                : muted,
                                          ),
                                          onPressed: () => lib.toggleFavourite(
                                            track,
                                            addonService:
                                                context.read<AddonService>(),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  for (final item in [
                                    (idx: 1, label: s.lyrics, icon: Broken.message_text),
                                    (idx: 0, label: s.queue, icon: Broken.row_vertical),
                                  ])
                                    TvFocusable(
                                      showBorder: false,
                                      radius: 12,
                                      onActivate: () =>
                                          setState(() => _tab = item.idx),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () =>
                                            setState(() => _tab = item.idx),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: _tab == item.idx
                                                ? scheme.primary
                                                    .withValues(alpha: 0.22)
                                                : (isDark
                                                        ? Colors.white
                                                        : Colors.black)
                                                    .withValues(alpha: 0.08),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: _tab == item.idx
                                                  ? scheme.primary
                                                      .withValues(alpha: 0.65)
                                                  : Colors.transparent,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                item.icon,
                                                size: 16,
                                                color: _tab == item.idx
                                                    ? scheme.primary
                                                    : muted,
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                item.label,
                                                style: TextStyle(
                                                  color: _tab == item.idx
                                                      ? scheme.primary
                                                      : fg,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            const Spacer(),
                          ],
                        ),
                      ),
                      MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragUpdate: (details) {
                            final newWidth =
                                (constraints.maxWidth * proportion) +
                                    details.delta.dx;
                            final newProp =
                                (newWidth / constraints.maxWidth).clamp(0.3, 0.7);
                            setState(() => _dragProportion = newProp);
                          },
                          onHorizontalDragEnd: (_) {
                            if (_dragProportion != null) {
                              context
                                  .read<SettingsService>()
                                  .setFullscreenLeftPaneProportion(
                                      _dragProportion!);
                              setState(() => _dragProportion = null);
                            }
                          },
                          child: SizedBox(
                            width: 24,
                            height: double.infinity,
                            child: Center(
                              child: Container(
                                width: 4,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: (isDark ? Colors.white : Colors.black)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: panelBg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: scheme.primary.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Column(
                            children: [
                              if (!DeviceSpec.isTv)
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      for (final item in [
                                        (idx: 1, label: s.lyrics),
                                        (idx: 0, label: s.queue),
                                      ])
                                        Expanded(
                                          child: GestureDetector(
                                            onTap: () =>
                                                setState(() => _tab = item.idx),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                  vertical: 10),
                                              decoration: BoxDecoration(
                                                color: _tab == item.idx
                                                    ? scheme.primary
                                                        .withValues(alpha: 0.20)
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Center(
                                                child: Text(
                                                  item.label,
                                                  style: TextStyle(
                                                    color: _tab == item.idx
                                                        ? scheme.primary
                                                        : muted,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (_tab == 0 &&
                                          player.internalQueue.length > 1)
                                        TextButton(
                                          onPressed:
                                              player.clearQueueKeepCurrent,
                                          child: Text(s.clearQueue),
                                        ),
                                    ],
                                  ),
                                )
                              else if (_tab == 0)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 12, 12, 4),
                                  child: Row(
                                    children: [
                                      Text(
                                        s.queue,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const Spacer(),
                                      if (player.internalQueue.length > 1)
                                        TvFocusable(
                                          showBorder: false,
                                          radius: 10,
                                          onActivate:
                                              player.clearQueueKeepCurrent,
                                          child: TextButton(
                                            onPressed:
                                                player.clearQueueKeepCurrent,
                                            child: Text(s.clearQueue),
                                          ),
                                        ),
                                    ],
                                  ),
                                )
                              else
                                const SizedBox(height: 6),
                              Expanded(
                                child: _tab == 1
                                    ? LyricsList(
                                        isDark: isDark,
                                        showHeader: false,
                                      )
                                    : const QueueList(
                                        large: true,
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 4),
                                        header: Padding(
                                          padding: EdgeInsets.only(bottom: 8),
                                          child: QueueControls(),
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Aurora compact desktop mini-player window.
class AuroraMiniPlayerView extends StatelessWidget {
  const AuroraMiniPlayerView({super.key});

  @override
  Widget build(BuildContext context) {
    final tray = context.read<DesktopTrayService>();
    final player = context.read<AudioPlayerService>();
    final isDark = context.select<SettingsService, bool>((s) => s.isDarkMode);
    final snap = context.select<
        AudioPlayerService,
        ({Track? track, bool isPlaying, bool isBuffering, Duration duration})>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        duration: p.duration,
      ),
    );
    final track = snap.track;
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;

    return ArtworkTheme(
      imageUrl: track?.displayImage ?? '',
      enabled: false,
      builder: (context, scheme) {
        final bg = Color.alphaBlend(
          scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12),
          AuroraTheme.cardBackground(isDark, scheme.primary),
        );
        return Scaffold(
          backgroundColor: bg,
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => tray.startDragging(),
                  onDoubleTap: tray.exitMiniPlayer,
                ),
              ),
              Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          _auroraArt(
                              track?.displayImage ?? '', 52, 12, isDark),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MarqueeText(
                                  track?.title ?? 'BeatBoss',
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  track?.artist ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: muted, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Broken.previous, color: fg),
                            onPressed: track != null ? player.previousTrack : null,
                          ),
                          InkWell(
                            onTap: track != null ? player.togglePlayPause : null,
                            borderRadius: BorderRadius.circular(11),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                snap.isPlaying
                                    ? Broken.pause
                                    : Broken.play,
                                color: scheme.onPrimary,
                                size: 20,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(Broken.next, color: fg),
                            onPressed: track != null ? player.nextTrack : null,
                          ),
                          IconButton(
                            icon: Icon(Icons.open_in_full_rounded,
                                size: 17, color: muted),
                            onPressed: tray.exitMiniPlayer,
                          ),
                        ],
                      ),
                    ),
                  ),
                  ValueListenableBuilder<Duration>(
                    valueListenable: player.positionNotifier,
                    builder: (_, pos, __) {
                      final total = snap.duration.inMilliseconds;
                      final val = total > 0
                          ? (pos.inMilliseconds / total).clamp(0.0, 1.0)
                          : 0.0;
                      return LinearProgressIndicator(
                        value: val,
                        minHeight: 3,
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
