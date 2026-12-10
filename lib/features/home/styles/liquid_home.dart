import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';
import 'package:silky_scroll/silky_scroll.dart';
import '../../shared/universal_image.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/models.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/theme/liquid_theme.dart';
import '../home_controller.dart';
import '../widgets/home_sections.dart';
import '../widgets/shelf_cards.dart';

const _liquidGap = SizedBox(height: 26);

/// Liquid Glass Home powered by `liquid_glass_widgets`:
/// Subtle playing-track artwork bleed, floating glass header capsule & hero
/// card, and all BeatBoss horizontal shelves & recommendation categories.
class LiquidHomeView extends StatelessWidget {
  final HomeController controller;
  final List<Track> recent;
  final ValueChanged<int>? onNavigate;

  const LiquidHomeView({
    super.key,
    required this.controller,
    required this.recent,
    this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final s = AppStrings.of(context);
    final player = context.read<AudioPlayerService>();
    final currentTrack =
        context.select<AudioPlayerService, Track?>((p) => p.currentTrack);
    final bleedUrl = currentTrack?.displayImage ??
        (recent.isNotEmpty ? recent.first.displayImage : '');

    return Stack(
      children: [
        // Subtle ambient artwork bleed behind glass chrome
        if (bleedUrl.isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 360,
            child: IgnorePointer(
              child: ShaderMask(
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.transparent],
                ).createShader(rect),
                blendMode: BlendMode.dstIn,
                child: Opacity(
                  opacity: isDark ? 0.28 : 0.16,
                  child: AppArtworkImage(
                    imageUrl: bleedUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: 96,
                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),

        RefreshIndicator(
          onRefresh: () => controller.refresh(force: true),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final c = controller;
              final loggedOut = !c.personal;
              final heroTrack = currentTrack ??
                  (recent.isNotEmpty
                      ? recent.first
                      : c.recommended.items
                          .map((e) => e.track)
                          .whereType<Track>()
                          .firstOrNull);

              return SilkyScroll(
                builder: (context, scrollController, physics, _) =>
                    CustomScrollView(
                  controller: scrollController,
                  cacheExtent: 350,
                  physics: AlwaysScrollableScrollPhysics(parent: physics),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        MediaQuery.paddingOf(context).top > 14
                            ? MediaQuery.paddingOf(context).top + 6
                            : 16,
                        20,
                        LiquidGlassTheme.scrollBottomClearance(context,
                            base: 32),
                      ),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          // Liquid Glass Header + Floating Glass Pill Toolbar
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  s.home,
                                  style: const TextStyle(
                                    fontFamily: 'Google Sans Flex',
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                              ),
                              AdaptiveLiquidGlassLayer(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    GlassIconButton(
                                      icon: const Icon(CupertinoIcons.search,
                                          size: 19),
                                      onPressed: () => onNavigate?.call(3),
                                    ),
                                    const SizedBox(width: 6),
                                    GlassIconButton(
                                      icon: const Icon(
                                          CupertinoIcons.music_albums,
                                          size: 19),
                                      onPressed: () => onNavigate?.call(1),
                                    ),
                                    const SizedBox(width: 6),
                                    GlassIconButton(
                                      icon: const Icon(CupertinoIcons.gear_alt,
                                          size: 19),
                                      onPressed: () => onNavigate?.call(2),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          // Glass Hero Card
                          if (heroTrack != null) ...[
                            const SizedBox(height: 18),
                            RepaintBoundary(
                              child: GlassContainer.card(
                                quality: GlassQuality.minimal,
                                surfaceStyle: GlassSurfaceStyle.solid,
                                padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                        LiquidGlassTheme.radiusArtwork),
                                    child: heroTrack.displayImage.isNotEmpty
                                        ? AppArtworkImage(
                                            imageUrl: heroTrack.displayImage,
                                            width: 72,
                                            height: 72,
                                            fit: BoxFit.cover,
                                            memCacheWidth: (72 *
                                                    MediaQuery
                                                        .devicePixelRatioOf(
                                                            context))
                                                .round(),
                                          )
                                        : Container(
                                            width: 72,
                                            height: 72,
                                            color: scheme.surfaceContainerHigh,
                                            child: Icon(Icons.music_note,
                                                color: scheme.primary),
                                          ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          currentTrack != null
                                              ? 'NOW PLAYING'
                                              : 'JUMP BACK IN',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.1,
                                            color: scheme.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          heroTrack.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          heroTrack.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  GlassButton.custom(
                                    onTap: () {
                                      if (currentTrack != null) {
                                        player.togglePlayPause();
                                      } else {
                                        final queue = recent.isNotEmpty
                                            ? recent
                                            : [heroTrack];
                                        player.playAll(queue);
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(
                                        currentTrack != null && player.isPlaying
                                            ? CupertinoIcons.pause_fill
                                            : CupertinoIcons.play_fill,
                                        color: isDark
                                            ? Colors.white
                                            : Colors.black,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ),
                          ],

                          const SizedBox(height: 22),
                          QuickPicksSection(controller: c, recent: recent),
                          if (c.sourceEnabled) ...[
                            _liquidGap,
                            if (loggedOut) ...[
                              ChartsSection(controller: c),
                              _liquidGap,
                            ],
                            MadeForYouSection(controller: c),
                            _liquidGap,
                            for (final shelf in c.because) ...[
                              TrackShelfSection(shelf: shelf, loading: false),
                              _liquidGap,
                            ],
                            if (c.fans case final fans?
                                when !fans.isEmpty) ...[
                              FansSection(shelf: fans, artist: c.fansArtist),
                              _liquidGap,
                            ],
                          ],
                          RecentlyPlayedSection(recent: recent),
                          if (recent.isNotEmpty) _liquidGap,
                          AddonCatalogSection(controller: c),
                          if (c.sourceEnabled && !loggedOut)
                            ChartsSection(controller: c),
                          TagSections(controller: c),

                          if (!c.hasAnyContent &&
                              recent.isEmpty &&
                              !c.loading)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 50),
                              child: RepaintBoundary(
                                child: GlassContainer.card(
                                  quality: GlassQuality.minimal,
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    children: [
                                      Icon(CupertinoIcons.music_note_2,
                                          size: 48, color: scheme.primary),
                                      const SizedBox(height: 14),
                                      Text(
                                        'Start playing music!',
                                        style: TextStyle(
                                          color: scheme.onSurfaceVariant,
                                          fontSize: 17,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

