import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import '../../shared/universal_image.dart';
import 'package:flutter/cupertino.dart';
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
import '../../../core/theme/mornye_theme.dart';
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
import '../audio_stats_dialog.dart';
import '../now_playing_actions.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../player_seekbar.dart';
import '../visualizer_screen.dart';
import '../../settings/settings_screen.dart' show HrirSettingsPage;

String? _mornyePlayingAddonName(
    BuildContext context, AudioPlayerService player, Track track) {
  final id = player.currentProviderAddonId ?? track.addonId;
  if (id == null || id.isEmpty) return null;
  final addons = context.read<AddonService>();
  return addons.installedAddons
      .where((a) => a.id == id)
      .map((a) => addons.displayNameFor(a))
      .firstOrNull;
}

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String _fmtRemaining(Duration pos, Duration total) {
  final rem = total - pos;
  if (rem.isNegative) return '-0:00';
  return '-${_fmt(rem)}';
}

Widget _mornyeArt(String url, double size, double radius, bool isDark) {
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
              errorWidget: (_, __, ___) => _mornyeFallback(size, isDark),
            ),
          )
        : _mornyeFallback(size, isDark),
  );
}

Widget _mornyeFallback(double size, bool isDark) {
  return Container(
    width: size,
    height: size,
    color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
    child: Icon(
      Icons.music_note_rounded,
      size: size * 0.45,
      color: isDark ? Colors.white38 : Colors.black38,
    ),
  );
}

void showMornyeExpandedPlayer(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    constraints: const BoxConstraints(maxWidth: double.infinity),
    backgroundColor: Colors.transparent,
    builder: (_) => const MornyeExpandedMobilePlayer(),
  );
}

void openMornyeDesktopFullscreen(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) => const MornyeDesktopFullscreenPlayer(),
      transitionsBuilder: (_, animation, __, child) {
        final tween = Tween(begin: const Offset(0, 1), end: Offset.zero)
            .chain(CurveTween(curve: Curves.easeOutCubic));
        return SlideTransition(position: animation.drive(tween), child: child);
      },
      transitionDuration: const Duration(milliseconds: 360),
    ),
  );
}

/// Mornye floating frosted-glass mobile mini-player.
class MornyeMobileMiniBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;

  const MornyeMobileMiniBar({
    super.key,
    required this.track,
    required this.player,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final snap = context
        .select<AudioPlayerService, ({bool isPlaying, bool isBuffering})>(
      (p) => (isPlaying: p.isPlaying, isBuffering: p.isBuffering),
    );
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;

    return GestureDetector(
      onTap: () => showMornyeExpandedPlayer(context),
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -280) {
          showMornyeExpandedPlayer(context);
        } else if ((details.primaryVelocity ?? 0) > 320) {
          player.clearQueue();
        }
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: MornyeTheme.glassBlur(
          sigma: 28,
          child: Container(
            decoration: BoxDecoration(
              color: MornyeTheme.glassFill(isDark),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: MornyeTheme.hairlineBorder(isDark),
                width: 0.8,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        _mornyeArt(
                          track.displayImage,
                          40,
                          MornyeTheme.radiusCover,
                          isDark,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MarqueeText(
                                track.title,
                                style: TextStyle(
                                  color: fg,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              MarqueeText(
                                track.artist,
                                style: TextStyle(color: muted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: snap.isBuffering
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: fg,
                                  ),
                                )
                              : Icon(
                                  snap.isPlaying
                                      ? CupertinoIcons.pause_fill
                                      : CupertinoIcons.play_fill,
                                  color: fg,
                                  size: 26,
                                ),
                          onPressed: player.togglePlayPause,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          constraints: const BoxConstraints(),
                        ),
                        IconButton(
                          icon: Icon(
                            CupertinoIcons.forward_fill,
                            color: fg,
                            size: 24,
                          ),
                          onPressed: player.nextTrack,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                  ),
                ),
                ValueListenableBuilder<Duration>(
                  valueListenable: player.positionNotifier,
                  builder: (_, __, ___) => LinearProgressIndicator(
                    value: (player.sliderValue / 1000).clamp(0.0, 1.0),
                    minHeight: 2,
                    backgroundColor: Colors.transparent,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      fg.withValues(alpha: 0.75),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mornye floating frosted-glass desktop player bar.
class MornyeDesktopBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;
  final bool isLyricsOpen;
  final VoidCallback onLyricsTap;
  final VoidCallback onCloseLyrics;

  const MornyeDesktopBar({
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
    final accent = Theme.of(context).colorScheme.primary;

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: MornyeTheme.glassBlur(
        sigma: 28,
        child: Container(
          decoration: BoxDecoration(
            color: MornyeTheme.glassFill(isDark),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: MornyeTheme.hairlineBorder(isDark),
              width: 0.8,
            ),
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
                        openMornyeDesktopFullscreen(context);
                      },
                      child: _mornyeArt(
                        track.displayImage,
                        46,
                        MornyeTheme.radiusCover,
                        isDark,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          onCloseLyrics();
                          openMornyeDesktopFullscreen(context);
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MarqueeText(
                              track.title,
                              style: TextStyle(
                                color: fg,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                                letterSpacing: -0.2,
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
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            color: isFav ? accent : muted,
                            size: 19,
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
                          icon: const Icon(CupertinoIcons.shuffle, size: 18),
                          color: snap.shuffleEnabled ? accent : muted,
                          onPressed: player.toggleShuffle,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 16),
                        IconButton(
                          icon: const Icon(CupertinoIcons.backward_fill,
                              size: 24),
                          color: fg,
                          onPressed: player.previousTrack,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 14),
                        InkWell(
                          onTap: player.togglePlayPause,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: MornyeTheme.controlFill(isDark),
                            ),
                            child: snap.isBuffering
                                ? Center(
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: fg,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    snap.isPlaying
                                        ? CupertinoIcons.pause_fill
                                        : CupertinoIcons.play_fill,
                                    color: fg,
                                    size: 22,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        IconButton(
                          icon:
                              const Icon(CupertinoIcons.forward_fill, size: 24),
                          color: fg,
                          onPressed: player.nextTrack,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                        const SizedBox(width: 16),
                        IconButton(
                          icon: Icon(
                            snap.loopMode == LoopMode.one
                                ? CupertinoIcons.repeat_1
                                : CupertinoIcons.repeat,
                            size: 18,
                          ),
                          color: snap.loopMode != LoopMode.off ? accent : muted,
                          onPressed: player.toggleLoop,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    ValueListenableBuilder<Duration>(
                      valueListenable: player.positionNotifier,
                      builder: (_, pos, __) => Row(
                        children: [
                          Text(
                            _fmt(pos),
                            style: TextStyle(color: muted, fontSize: 10.5),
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
                                accentColor: fg,
                                trackHeight: 2.5,
                                wavyAmplitude: settings.wavyAmplitude,
                                onChanged: player.seekToSlider,
                              ),
                            ),
                          ),
                          Text(
                            _fmtRemaining(pos, player.duration),
                            style: TextStyle(color: muted, fontSize: 10.5),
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
                          color: MornyeTheme.controlFill(isDark),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          snap.qualityLabel ?? 'Lossless',
                          style: TextStyle(
                            color: fg,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  IconButton(
                    icon: Icon(
                      CupertinoIcons.text_badge_plus,
                      color: muted,
                      size: 21,
                    ),
                    tooltip: AppStrings.of(context).addToLibrary,
                    onPressed: () =>
                        showAddTracksToLibrarySheet(context, [track]),
                  ),
                  IconButton(
                    icon: Icon(
                      CupertinoIcons.quote_bubble,
                      color: isLyricsOpen ? accent : muted,
                      size: 20,
                    ),
                    onPressed: onLyricsTap,
                  ),
                  IconButton(
                    icon: Icon(CupertinoIcons.list_bullet,
                        color: muted, size: 20),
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
                    icon: Icon(Icons.open_in_full_rounded,
                        color: muted, size: 19),
                    onPressed: () {
                      onCloseLyrics();
                      openMornyeDesktopFullscreen(context);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mornye Apple-Music-inspired mobile fullscreen player with ambient cover
/// blur, animated play/pause artwork scaling, left-aligned metadata, and
/// open translucent glass transport controls.
class MornyeExpandedMobilePlayer extends StatelessWidget {
  const MornyeExpandedMobilePlayer({super.key});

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
    final accent = Theme.of(context).colorScheme.primary;

    return AnimatedArtworkScope(
      track: track,
      enabled: settings.animatedCoverArt,
      isPlaying: snap.isPlaying,
      builder: (context, animController) => ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(MornyeTheme.radiusSheet),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: MornyeTheme.scaffoldBackground(isDark),
              ),
            ),
            if (track.displayImage.isNotEmpty)
              Positioned.fill(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 56, sigmaY: 56),
                  child: Opacity(
                    opacity: isDark ? 0.55 : 0.35,
                    child: CachedNetworkImage(
                      imageUrl: track.displayImage,
                      fit: BoxFit.cover,
                      memCacheWidth: 160,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      (isDark ? Colors.black : Colors.white)
                          .withValues(alpha: 0.25),
                      (isDark ? Colors.black : Colors.white)
                          .withValues(alpha: 0.72),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: isLandscapeMobile
                  ? EdgeInsets.fromLTRB(20 + pad.left, 10 + pad.top,
                      20 + pad.right, 10 + pad.bottom)
                  : EdgeInsets.fromLTRB(26, 6 + pad.top, 26, 18 + pad.bottom),
              child: Builder(
                builder: (context) {
                  final topBar = Row(
                    children: [
                      IconButton(
                        icon: Icon(CupertinoIcons.chevron_down,
                            color: fg, size: 28),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      if (settings.showQualityBadges)
                        GestureDetector(
                          onTap: () => showAudioStatsDialog(context),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: MornyeTheme.controlFill(isDark),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              snap.qualityLabel ?? 'Lossless',
                              style: TextStyle(
                                color: fg,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      if (_mornyePlayingAddonName(context, player, track)
                          case final src?) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: MornyeTheme.controlFill(isDark),
                            borderRadius: BorderRadius.circular(8),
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
                        icon: Icon(CupertinoIcons.ellipsis, color: fg),
                        onSelected: (value) {
                          if (value == 'share') {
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
                                  Icon(CupertinoIcons.share, size: 18),
                                  SizedBox(width: 10),
                                  Text('Share'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'artist',
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.person, size: 18),
                                  const SizedBox(width: 10),
                                  Text(s.goToArtist),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'download',
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.arrow_down_circle,
                                      size: 18),
                                  const SizedBox(width: 10),
                                  Text(s.downloadLabel),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'sleep_timer',
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.moon_zzz, size: 18),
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
                                    Icon(Icons.surround_sound_outlined,
                                        size: 18),
                                    SizedBox(width: 10),
                                    Text('Immersive 3D Audio'),
                                  ],
                                ),
                              ),
                            PopupMenuItem(
                              value: 'radio',
                              child: Row(
                                children: [
                                  Icon(
                                    CupertinoIcons.dot_radiowaves_left_right,
                                    size: 18,
                                    color: radioActive ? accent : null,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                      radioActive ? s.stopRadio : s.startRadio),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'cast',
                              child: Row(
                                children: [
                                  const Icon(
                                      CupertinoIcons
                                          .antenna_radiowaves_left_right,
                                      size: 18),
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

                  final artworkBox = AnimatedScale(
                    scale: snap.isPlaying ? 1.0 : 0.90,
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    child: Container(
                      width: artSize,
                      height: artSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.42),
                            blurRadius: 32,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _mornyeArt(track.displayImage, artSize, 12, isDark),
                          AnimatedArtworkSurface(
                            controller: animController,
                            fit: BoxFit.cover,
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ],
                      ),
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
                                fontSize: isLandscapeMobile ? 18.5 : 21,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 3),
                            GestureDetector(
                              onTap: () =>
                                  openArtistByName(context, track.artist),
                              child: MarqueeText(
                                track.artist,
                                style: TextStyle(
                                  color: muted,
                                  fontSize: isLandscapeMobile ? 14 : 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Consumer<LocalLibraryService>(
                        builder: (context, lib, _) {
                          final isFav = lib.isFavourite(track.id);
                          return InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => lib.toggleFavourite(
                              track,
                              addonService: context.read<AddonService>(),
                            ),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: MornyeTheme.controlFill(isDark),
                              ),
                              child: Icon(
                                isFav
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: isFav ? accent : fg,
                                size: 20,
                              ),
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
                        _MornyeLevelSlider(
                          value: player.sliderValue,
                          bufferedValue: player.bufferedSliderValue,
                          activeColor: fg,
                          inactiveColor: fg.withValues(alpha: 0.22),
                          onChanged: player.seekToSlider,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_fmt(pos),
                                style: TextStyle(color: muted, fontSize: 11.5)),
                            Text(_fmtRemaining(pos, player.duration),
                                style: TextStyle(color: muted, fontSize: 11.5)),
                          ],
                        ),
                      ],
                    ),
                  );

                  final transportRow = Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        icon: const Icon(CupertinoIcons.shuffle, size: 21),
                        color: snap.shuffleEnabled ? accent : muted,
                        onPressed: player.toggleShuffle,
                      ),
                      IconButton(
                        icon: Icon(CupertinoIcons.backward_fill,
                            size: isLandscapeMobile ? 28 : 32, color: fg),
                        onPressed: player.previousTrack,
                      ),
                      IconButton(
                        iconSize: isLandscapeMobile ? 44 : 54,
                        onPressed: player.togglePlayPause,
                        icon: snap.isBuffering
                            ? SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: fg,
                                ),
                              )
                            : Icon(
                                snap.isPlaying
                                    ? CupertinoIcons.pause_fill
                                    : CupertinoIcons.play_fill,
                                color: fg,
                              ),
                      ),
                      IconButton(
                        icon: Icon(CupertinoIcons.forward_fill,
                            size: isLandscapeMobile ? 32 : 38, color: fg),
                        onPressed: player.nextTrack,
                      ),
                      IconButton(
                        icon: Icon(
                          snap.loopMode == LoopMode.one
                              ? CupertinoIcons.repeat_1
                              : CupertinoIcons.repeat,
                          size: 22,
                        ),
                        color: snap.loopMode != LoopMode.off ? accent : muted,
                        onPressed: player.toggleLoop,
                      ),
                    ],
                  );

                  final bottomRow = Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      IconButton(
                        icon: Icon(CupertinoIcons.quote_bubble,
                            color: muted, size: 22),
                        onPressed: () => showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => const LyricsScreen(),
                        ),
                      ),
                      IconButton(
                        icon: Icon(CupertinoIcons.text_badge_plus,
                            color: muted, size: 24),
                        tooltip: AppStrings.of(context).addToLibrary,
                        onPressed: () =>
                            showAddTracksToLibrarySheet(context, [track]),
                      ),
                      IconButton(
                        icon:
                            Icon(Icons.airplay_rounded, color: muted, size: 22),
                        onPressed: () => openCastOutputSwitcher(context),
                      ),
                      IconButton(
                        icon: Icon(Icons.format_list_bulleted_rounded,
                            color: muted, size: 22),
                        onPressed: () => showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => const QueueScreen(),
                        ),
                      ),
                    ],
                  );

                  if (isLandscapeMobile) {
                    return Row(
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
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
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
                    );
                  }

                  return Column(
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 38,
                            height: 4.5,
                            decoration: BoxDecoration(
                              color: fg.withValues(alpha: 0.28),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 8),
                          topBar,
                        ],
                      ),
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
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mornye landscape desktop fullscreen player with frosted-glass right panel.
class MornyeDesktopFullscreenPlayer extends StatefulWidget {
  const MornyeDesktopFullscreenPlayer({super.key});

  @override
  State<MornyeDesktopFullscreenPlayer> createState() =>
      _MornyeDesktopFullscreenPlayerState();
}

class _MornyeDesktopFullscreenPlayerState
    extends State<MornyeDesktopFullscreenPlayer> {
  int _tab = 1; // 0 = Queue, 1 = Lyrics
  double? _dragProportion;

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
    final accent = Theme.of(context).colorScheme.primary;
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
      child: Scaffold(
        backgroundColor: MornyeTheme.scaffoldBackground(isDark),
        body: AnimatedArtworkScope(
          track: track,
          enabled: settings.animatedCoverArt,
          isPlaying: snap.isPlaying,
          builder: (context, animController) => Stack(
            children: [
              if (track.displayImage.isNotEmpty)
                Positioned.fill(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 64, sigmaY: 64),
                    child: Opacity(
                      opacity: isDark ? 0.50 : 0.30,
                      child: CachedNetworkImage(
                        imageUrl: track.displayImage,
                        fit: BoxFit.cover,
                        memCacheWidth: 160,
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: ColoredBox(
                  color: (isDark ? Colors.black : Colors.white)
                      .withValues(alpha: 0.45),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      24, 24 + MediaQuery.viewPaddingOf(context).top, 24, 24),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final rawProp = _dragProportion ??
                          settings.fullscreenLeftPaneProportion;
                      final proportion =
                          DeviceSpec.isTv ? rawProp.clamp(0.44, 0.56) : rawProp;
                      final paneW = (constraints.maxWidth * proportion) - 12;
                      final compact =
                          DeviceSpec.isTv || constraints.maxHeight < 620;
                      final artSize = compact
                          ? (constraints.maxHeight * 0.42).clamp(150.0, 280.0)
                          : null;
                      final artBox = AnimatedScale(
                        scale: snap.isPlaying ? 1.0 : 0.92,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: compact ? 24 : 36,
                                offset: Offset(0, compact ? 10 : 16),
                              ),
                            ],
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _mornyeArt(track.displayImage, 420, 14, isDark),
                              AnimatedArtworkSurface(
                                controller: animController,
                                fit: BoxFit.cover,
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ],
                          ),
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
                                      onActivate: () =>
                                          Navigator.of(context).pop(),
                                      child: IconButton(
                                        padding: compact
                                            ? EdgeInsets.zero
                                            : const EdgeInsets.all(8),
                                        constraints: compact
                                            ? const BoxConstraints()
                                            : null,
                                        icon: Icon(CupertinoIcons.chevron_down,
                                            size: compact ? 24 : 32, color: fg),
                                        onPressed: () =>
                                            Navigator.of(context).pop(),
                                      ),
                                    ),
                                  ],
                                ),
                                if (!compact) const Spacer(),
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
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              if (settings.showQualityBadges)
                                                GestureDetector(
                                                  onTap: () =>
                                                      showAudioStatsDialog(
                                                          context),
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 4),
                                                    decoration: BoxDecoration(
                                                      color: MornyeTheme
                                                          .controlFill(isDark),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: Text(
                                                      snap.qualityLabel ??
                                                          'Lossless',
                                                      style: TextStyle(
                                                        color: fg,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              if (_mornyePlayingAddonName(
                                                      context, player, track)
                                                  case final src?) ...[
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10,
                                                      vertical: 5),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        MornyeTheme.controlFill(
                                                            isDark),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  child: Text(
                                                    src,
                                                    style: TextStyle(
                                                      color: fg.withValues(
                                                          alpha: 0.85),
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              TvFocusable(
                                                showBorder: false,
                                                onActivate: () =>
                                                    showAddTracksToLibrarySheet(
                                                        context, [track]),
                                                child: IconButton(
                                                  icon: Icon(
                                                      CupertinoIcons
                                                          .text_badge_plus,
                                                      color: muted),
                                                  tooltip:
                                                      AppStrings.of(context)
                                                          .addToLibrary,
                                                  onPressed: () =>
                                                      showAddTracksToLibrarySheet(
                                                          context, [track]),
                                                ),
                                              ),
                                              if (!kIsWeb)
                                                TvFocusable(
                                                  showBorder: false,
                                                  onActivate: () =>
                                                      Navigator.of(context)
                                                          .push(
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          const VisualizerScreen(),
                                                    ),
                                                  ),
                                                  child: IconButton(
                                                    tooltip: 'Visualiser',
                                                    icon: Icon(
                                                      Icons.graphic_eq_rounded,
                                                      color: muted,
                                                    ),
                                                    onPressed: () =>
                                                        Navigator.of(context)
                                                            .push(
                                                      MaterialPageRoute(
                                                        builder: (_) =>
                                                            const VisualizerScreen(),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              if (!DeviceSpec.isTv &&
                                                  (context
                                                          .read<
                                                              DesktopTrayService>()
                                                          .isSupported ||
                                                      kIsWeb))
                                                TvFocusable(
                                                  showBorder: false,
                                                  onActivate: () {
                                                    if (kIsWeb) {
                                                      WebPipService.toggle(
                                                          player);
                                                    } else {
                                                      context
                                                          .read<
                                                              DesktopTrayService>()
                                                          .enterMiniPlayer();
                                                    }
                                                  },
                                                  child: IconButton(
                                                    icon: Icon(
                                                      Icons
                                                          .picture_in_picture_alt_rounded,
                                                      color: muted,
                                                    ),
                                                    onPressed: () {
                                                      if (kIsWeb) {
                                                        WebPipService.toggle(
                                                            player);
                                                      } else {
                                                        context
                                                            .read<
                                                                DesktopTrayService>()
                                                            .enterMiniPlayer();
                                                      }
                                                    },
                                                  ),
                                                ),
                                              PopupMenuButton<String>(
                                                icon: Icon(
                                                    CupertinoIcons.ellipsis,
                                                    color: muted),
                                                onSelected: (value) {
                                                  if (value == 'share') {
                                                    shareCurrentTrack(
                                                        context, track);
                                                  } else if (value == 'artist') {
                                                    openArtistForTrack(
                                                        context, track);
                                                  } else if (value == 'album') {
                                                    openAlbumForTrack(
                                                        context, track);
                                                  } else if (value ==
                                                      'download') {
                                                    downloadTrackWithFeedback(
                                                        context, track);
                                                  } else if (value == 'radio') {
                                                    toggleRadio(
                                                        context, player, track);
                                                  } else if (value == 'cast') {
                                                    openCastOutputSwitcher(
                                                        context);
                                                  } else if (value ==
                                                      'sleep_timer') {
                                                    showSleepTimerSheet(
                                                        context);
                                                  } else if (value ==
                                                      'binaural') {
                                                    Navigator.of(context).push(
                                                      MaterialPageRoute(
                                                          builder: (_) =>
                                                              const HrirSettingsPage()),
                                                    );
                                                  }
                                                },
                                                itemBuilder: (ctx) {
                                                  final s = AppStrings.of(ctx);
                                                  final radioActive =
                                                      player.radioSeed != null;
                                                  return [
                                                    const PopupMenuItem(
                                                      value: 'share',
                                                      child: Row(
                                                        children: [
                                                          Icon(
                                                              CupertinoIcons
                                                                  .share,
                                                              size: 18),
                                                          SizedBox(width: 10),
                                                          Text('Share'),
                                                        ],
                                                      ),
                                                    ),
                                                    PopupMenuItem(
                                                      value: 'artist',
                                                      child: Row(
                                                        children: [
                                                          const Icon(
                                                              CupertinoIcons
                                                                  .person,
                                                              size: 18),
                                                          const SizedBox(
                                                              width: 10),
                                                          Text(s.goToArtist),
                                                        ],
                                                      ),
                                                    ),
                                                    PopupMenuItem(
                                                      value: 'album',
                                                      enabled:
                                                          trackHasAlbum(track),
                                                      child: Row(
                                                        children: [
                                                          const Icon(
                                                              CupertinoIcons
                                                                  .music_albums,
                                                              size: 18),
                                                          const SizedBox(
                                                              width: 10),
                                                          Text(s.goToAlbum),
                                                        ],
                                                      ),
                                                    ),
                                                    PopupMenuItem(
                                                      value: 'sleep_timer',
                                                      child: Row(
                                                        children: [
                                                          const Icon(
                                                              CupertinoIcons
                                                                  .moon_zzz,
                                                              size: 18),
                                                          const SizedBox(
                                                              width: 10),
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
                                                            Text(
                                                                'Immersive 3D Audio'),
                                                          ],
                                                        ),
                                                      ),
                                                    if (canDownloadTrack(
                                                        ctx, track))
                                                      PopupMenuItem(
                                                        value: 'download',
                                                        child: Row(
                                                          children: [
                                                            const Icon(
                                                                CupertinoIcons
                                                                    .arrow_down_circle,
                                                                size: 18),
                                                            const SizedBox(
                                                                width: 10),
                                                            Text(s
                                                                .downloadLabel),
                                                          ],
                                                        ),
                                                      ),
                                                    PopupMenuItem(
                                                      value: 'radio',
                                                      child: Row(
                                                        children: [
                                                          Icon(
                                                              CupertinoIcons
                                                                  .dot_radiowaves_left_right,
                                                              size: 18,
                                                              color: radioActive
                                                                  ? accent
                                                                  : null),
                                                          const SizedBox(
                                                              width: 10),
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
                                                          const Icon(
                                                              CupertinoIcons
                                                                  .antenna_radiowaves_left_right,
                                                              size: 18),
                                                          const SizedBox(
                                                              width: 10),
                                                          Text(s.castOutput),
                                                        ],
                                                      ),
                                                    ),
                                                  ];
                                                },
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    MarqueeText(
                                                      track.title,
                                                      style: TextStyle(
                                                        color: fg,
                                                        fontSize:
                                                            compact ? 18 : 24,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        letterSpacing: -0.3,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    GestureDetector(
                                                      onTap: () =>
                                                          openArtistForTrack(
                                                              context, track),
                                                      child: MarqueeText(
                                                        track.artist,
                                                        style: TextStyle(
                                                            color: muted,
                                                            fontSize: compact
                                                                ? 13
                                                                : 16),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Consumer<LocalLibraryService>(
                                                builder: (context, lib, _) {
                                                  final isFav =
                                                      lib.isFavourite(track.id);
                                                  return TvFocusable(
                                                    showBorder: false,
                                                    onActivate: () =>
                                                        lib.toggleFavourite(
                                                      track,
                                                      addonService: context
                                                          .read<AddonService>(),
                                                    ),
                                                    child: IconButton(
                                                      icon: Icon(
                                                        isFav
                                                            ? Icons.star_rounded
                                                            : Icons
                                                                .star_border_rounded,
                                                        color:
                                                            isFav ? accent : fg,
                                                        size: 26,
                                                      ),
                                                      onPressed: () =>
                                                          lib.toggleFavourite(
                                                        track,
                                                        addonService:
                                                            context.read<
                                                                AddonService>(),
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                                            ],
                                          ),
                                          SizedBox(height: compact ? 8 : 16),
                                          ValueListenableBuilder<Duration>(
                                            valueListenable:
                                                player.positionNotifier,
                                            builder: (_, pos, __) => Row(
                                              children: [
                                                Text(_fmt(pos),
                                                    style: TextStyle(
                                                        color: muted,
                                                        fontSize: 12)),
                                                Expanded(
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10),
                                                    child: PlayerSeekBar(
                                                      style:
                                                          settings.seekbarStyle,
                                                      value: player.sliderValue,
                                                      bufferedValue: player
                                                          .bufferedSliderValue,
                                                      seed: track.id,
                                                      isDark: isDark,
                                                      isPlaying: snap.isPlaying,
                                                      accentColor: fg,
                                                      trackHeight: 3.0,
                                                      wavyAmplitude: settings
                                                          .wavyAmplitude,
                                                      onChanged:
                                                          player.seekToSlider,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                    _fmtRemaining(
                                                        pos, player.duration),
                                                    style: TextStyle(
                                                        color: muted,
                                                        fontSize: 12)),
                                              ],
                                            ),
                                          ),
                                          SizedBox(height: compact ? 8 : 16),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                TvFocusable(
                                                  showBorder: false,
                                                  onActivate:
                                                      player.toggleShuffle,
                                                  child: IconButton(
                                                    icon: Icon(
                                                        CupertinoIcons.shuffle,
                                                        size:
                                                            compact ? 20 : 22),
                                                    color: snap.shuffleEnabled
                                                        ? accent
                                                        : muted,
                                                    onPressed:
                                                        player.toggleShuffle,
                                                  ),
                                                ),
                                                SizedBox(
                                                    width: compact ? 12 : 18),
                                                TvFocusable(
                                                  showBorder: false,
                                                  onActivate:
                                                      player.previousTrack,
                                                  child: IconButton(
                                                    icon: Icon(
                                                        CupertinoIcons
                                                            .backward_fill,
                                                        size: compact ? 30 : 40,
                                                        color: fg),
                                                    onPressed:
                                                        player.previousTrack,
                                                  ),
                                                ),
                                                SizedBox(
                                                    width: compact ? 12 : 18),
                                                TvFocusable(
                                                  showBorder: false,
                                                  autofocus: true,
                                                  onActivate:
                                                      player.togglePlayPause,
                                                  child: IconButton(
                                                    iconSize: compact ? 44 : 56,
                                                    onPressed:
                                                        player.togglePlayPause,
                                                    icon: snap.isBuffering
                                                        ? SizedBox(
                                                            width: compact
                                                                ? 26
                                                                : 32,
                                                            height: compact
                                                                ? 26
                                                                : 32,
                                                            child:
                                                                CircularProgressIndicator(
                                                              strokeWidth: 3,
                                                              color: fg,
                                                            ),
                                                          )
                                                        : Icon(
                                                            snap.isPlaying
                                                                ? CupertinoIcons
                                                                    .pause_fill
                                                                : CupertinoIcons
                                                                    .play_fill,
                                                            color: fg,
                                                          ),
                                                  ),
                                                ),
                                                SizedBox(
                                                    width: compact ? 12 : 18),
                                                TvFocusable(
                                                  showBorder: false,
                                                  onActivate: player.nextTrack,
                                                  child: IconButton(
                                                    icon: Icon(
                                                        CupertinoIcons
                                                            .forward_fill,
                                                        size: compact ? 30 : 40,
                                                        color: fg),
                                                    onPressed: player.nextTrack,
                                                  ),
                                                ),
                                                SizedBox(
                                                    width: compact ? 12 : 18),
                                                TvFocusable(
                                                  showBorder: false,
                                                  onActivate: player.toggleLoop,
                                                  child: IconButton(
                                                    icon: Icon(
                                                      snap.loopMode ==
                                                              LoopMode.one
                                                          ? CupertinoIcons
                                                              .repeat_1
                                                          : CupertinoIcons
                                                              .repeat,
                                                      size: compact ? 20 : 22,
                                                    ),
                                                    color: snap.loopMode !=
                                                            LoopMode.off
                                                        ? accent
                                                        : muted,
                                                    onPressed:
                                                        player.toggleLoop,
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
                                    children: [
                                      for (final item in [
                                        (
                                          idx: 1,
                                          label: s.lyrics,
                                          icon: CupertinoIcons.quote_bubble
                                        ),
                                        (
                                          idx: 0,
                                          label: s.queue,
                                          icon: CupertinoIcons.list_bullet
                                        ),
                                      ])
                                        TvFocusable(
                                          showBorder: false,
                                          radius: 10,
                                          onActivate: () =>
                                              setState(() => _tab = item.idx),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            onTap: () =>
                                                setState(() => _tab = item.idx),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 8),
                                              decoration: BoxDecoration(
                                                color: _tab == item.idx
                                                    ? fg.withValues(alpha: 0.16)
                                                    : MornyeTheme.controlFill(
                                                        isDark),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: _tab == item.idx
                                                      ? accent.withValues(
                                                          alpha: 0.6)
                                                      : MornyeTheme
                                                          .hairlineBorder(
                                                              isDark),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    item.icon,
                                                    size: 16,
                                                    color: _tab == item.idx
                                                        ? fg
                                                        : muted,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    item.label,
                                                    style: TextStyle(
                                                      color: _tab == item.idx
                                                          ? fg
                                                          : muted,
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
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
                                    (newWidth / constraints.maxWidth)
                                        .clamp(0.3, 0.7);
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
                                      color:
                                          (isDark ? Colors.white : Colors.black)
                                              .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: MornyeTheme.glassBlur(
                                sigma: 28,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: MornyeTheme.glassFill(isDark),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: MornyeTheme.hairlineBorder(isDark),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      if (!DeviceSpec.isTv)
                                        Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.all(3),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        MornyeTheme.controlFill(
                                                            isDark),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      for (final item in [
                                                        (
                                                          idx: 1,
                                                          label: s.lyrics
                                                        ),
                                                        (
                                                          idx: 0,
                                                          label: s.queue
                                                        ),
                                                      ])
                                                        Expanded(
                                                          child:
                                                              GestureDetector(
                                                            onTap: () =>
                                                                setState(() =>
                                                                    _tab = item
                                                                        .idx),
                                                            child: Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      vertical:
                                                                          8),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: _tab ==
                                                                        item.idx
                                                                    ? fg.withValues(
                                                                        alpha:
                                                                            0.14)
                                                                    : Colors
                                                                        .transparent,
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            8),
                                                              ),
                                                              child: Center(
                                                                child: Text(
                                                                  item.label,
                                                                  style:
                                                                      TextStyle(
                                                                    color: _tab ==
                                                                            item.idx
                                                                        ? fg
                                                                        : muted,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w600,
                                                                    fontSize:
                                                                        13,
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              if (_tab == 0 &&
                                                  player.internalQueue.length >
                                                      1) ...[
                                                const SizedBox(width: 8),
                                                TextButton(
                                                  onPressed: player
                                                      .clearQueueKeepCurrent,
                                                  child: Text(s.clearQueue),
                                                ),
                                              ],
                                            ],
                                          ),
                                        )
                                      else if (_tab == 0)
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                              16, 12, 12, 4),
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
                                              if (player.internalQueue.length >
                                                  1)
                                                TvFocusable(
                                                  showBorder: false,
                                                  radius: 10,
                                                  onActivate: player
                                                      .clearQueueKeepCurrent,
                                                  child: TextButton(
                                                    onPressed: player
                                                        .clearQueueKeepCurrent,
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
                                                    horizontal: 14,
                                                    vertical: 4),
                                                header: Padding(
                                                  padding: EdgeInsets.only(
                                                      bottom: 8),
                                                  child: QueueControls(),
                                                ),
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mornye compact desktop mini-player window.
class MornyeMiniPlayerView extends StatelessWidget {
  const MornyeMiniPlayerView({super.key});

  @override
  Widget build(BuildContext context) {
    final tray = context.read<DesktopTrayService>();
    final player = context.read<AudioPlayerService>();
    final isDark = context.select<SettingsService, bool>((s) => s.isDarkMode);
    final snap = context.select<AudioPlayerService,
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

    return Scaffold(
      backgroundColor: MornyeTheme.cardBackground(isDark),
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
                      _mornyeArt(
                        track?.displayImage ?? '',
                        48,
                        MornyeTheme.radiusCover,
                        isDark,
                      ),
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
                                fontWeight: FontWeight.w600,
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
                        icon: Icon(CupertinoIcons.backward_fill, color: fg),
                        onPressed: track != null ? player.previousTrack : null,
                      ),
                      IconButton(
                        icon: Icon(
                          snap.isPlaying
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_fill,
                          color: fg,
                          size: 28,
                        ),
                        onPressed:
                            track != null ? player.togglePlayPause : null,
                      ),
                      IconButton(
                        icon: Icon(CupertinoIcons.forward_fill, color: fg),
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
                    minHeight: 2,
                    backgroundColor: Colors.transparent,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      fg.withValues(alpha: 0.75),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Mornye sleek level slider: 3.5px resting pill track that expands to 8px on drag.
class _MornyeLevelSlider extends StatefulWidget {
  final int value; // 0..1000
  final int bufferedValue; // 0..1000
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<int> onChanged;

  const _MornyeLevelSlider({
    required this.value,
    required this.bufferedValue,
    required this.activeColor,
    required this.inactiveColor,
    required this.onChanged,
  });

  @override
  State<_MornyeLevelSlider> createState() => _MornyeLevelSliderState();
}

class _MornyeLevelSliderState extends State<_MornyeLevelSlider> {
  bool _dragging = false;

  void _seekFromLocal(Offset localPos, double width) {
    if (width <= 0) return;
    final next = (localPos.dx / width).clamp(0.0, 1.0);
    widget.onChanged((next * 1000).round().clamp(0, 1000));
  }

  @override
  Widget build(BuildContext context) {
    final val = (widget.value / 1000).clamp(0.0, 1.0);
    final buf = (widget.bufferedValue / 1000).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _seekFromLocal(d.localPosition, w),
          onHorizontalDragStart: (d) {
            setState(() => _dragging = true);
            _seekFromLocal(d.localPosition, w);
          },
          onHorizontalDragUpdate: (d) => _seekFromLocal(d.localPosition, w),
          onHorizontalDragEnd: (_) => setState(() => _dragging = false),
          onHorizontalDragCancel: () => setState(() => _dragging = false),
          child: SizedBox(
            height: 22,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                height: _dragging ? 8.0 : 3.5,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: widget.inactiveColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: [
                    FractionallySizedBox(
                      widthFactor: buf,
                      child: Container(
                        color: widget.activeColor.withValues(alpha: 0.28),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: val,
                      child: Container(
                        decoration: BoxDecoration(
                          color: widget.activeColor,
                          borderRadius: BorderRadius.circular(8),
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
