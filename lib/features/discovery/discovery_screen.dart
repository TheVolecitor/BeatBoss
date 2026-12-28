import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../core/discovery/discovery_models.dart';
import '../../core/discovery/discovery_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/fluid_motion.dart';
import '../../core/theme/monolith_theme.dart';
import '../shared/addon_detail_screen.dart';
import '../shared/horizontal_scroll_wrapper.dart';
import '../shared/track_list_tile.dart';
import '../shared/universal_image.dart';
import 'discovery_mood_screen.dart';

/// Opens a discovery playlist or album in the standard [AddonDetailScreen].
void openDiscoveryPlaylist(BuildContext context, DiscoveryPlaylist playlist) {
  final discovery = context.read<DiscoveryService>();
  final isAlbum = playlist.browseId == 'album';
  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      builder: (_) => AddonDetailScreen(
        id: playlist.id,
        type: isAlbum ? AddonDetailType.album : AddonDetailType.playlist,
        addonId: playlist.provider.addonTag,
        initialTitle: playlist.title,
        initialArtwork: playlist.coverUrl,
        initialSubtitle: '${playlist.provider.label} · ${playlist.subtitle}',
        customTrackLoader: () => discovery.loadPlaylistTracks(playlist),
      ),
    ),
  );
}

class DiscoveryScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigate;

  const DiscoveryScreen({super.key, this.onNavigate});

  @override
  State<DiscoveryScreen> createState() => DiscoveryScreenState();
}

class DiscoveryScreenState extends State<DiscoveryScreen> {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  final HeroController _heroController = HeroController();

  bool handleBack() {
    final nav = _navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _heroController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HeroControllerScope(
      controller: _heroController,
      child: Navigator(
        key: _navKey,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => _DiscoveryHomeView(onNavigate: widget.onNavigate),
        ),
      ),
    );
  }
}

class _DiscoveryHomeView extends StatefulWidget {
  final ValueChanged<int>? onNavigate;

  const _DiscoveryHomeView({this.onNavigate});

  @override
  State<_DiscoveryHomeView> createState() => _DiscoveryHomeViewState();
}

class _DiscoveryHomeViewState extends State<_DiscoveryHomeView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = context.read<SettingsService>();
      final discovery = context.read<DiscoveryService>();
      final desired = DiscoveryProviderId.fromString(settings.discoveryProvider);
      if (discovery.activeProvider != desired) {
        discovery.setProvider(desired);
      } else if (discovery.currentFeed == null && !discovery.isLoading) {
        discovery.loadFeed();
      }
    });
  }

  void _openAllMoods(
    String title,
    List<DiscoveryMood> items,
    DiscoveryProviderId provider,
    bool isGenre,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiscoveryAllMoodsScreen(
          title: title,
          items: items,
          provider: provider,
          isGenre: isGenre,
        ),
      ),
    );
  }

  void _openMood(
    DiscoveryMood mood,
    DiscoveryProviderId provider,
    (Color, Color, IconData) palette,
    String heroTag,
  ) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, __, ___) => DiscoveryMoodScreen(
          mood: mood,
          provider: provider,
          palette: palette,
          heroTag: heroTag,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final discovery = context.watch<DiscoveryService>();
    final settings = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Color(settings.accentColorValue);
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final feed = discovery.currentFeed;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        isMonolith ? 'DISCOVER' : 'Discover',
                        style: isMonolith
                            ? MonolithTheme.displayStyle(
                                isDark: isDark,
                                fontSize: 24,
                                letterSpacing: 1.2,
                              )
                            : const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                      ),
                      const SizedBox(width: 12),
                      _StorefrontDropdown(
                        active: discovery.activeProvider,
                        uiStyle: settings.uiStyle,
                        isDark: isDark,
                        accent: accent,
                        onSelect: (p) async {
                          await settings.setDiscoveryProvider(p.name);
                          await discovery.setProvider(p);
                        },
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Refresh',
                        onPressed: discovery.isLoading
                            ? null
                            : () => discovery.loadFeed(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  if (discovery.isLoading && feed != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        color: accent,
                        backgroundColor: accent.withValues(alpha: 0.15),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (feed != null && feed.moods.isNotEmpty)
            SliverToBoxAdapter(
              child: _MoodCardsSection(
                title: 'Moods',
                moods: feed.moods,
                provider: discovery.activeProvider,
                isMonolith: isMonolith,
                onOpenMood: (mood, pal, tag) =>
                    _openMood(mood, discovery.activeProvider, pal, tag),
                onOpenAll: () => _openAllMoods(
                    'Moods', feed.moods, discovery.activeProvider, false),
              ),
            ),
          if (feed != null && feed.genres.isNotEmpty)
            SliverToBoxAdapter(
              child: _GenresSection(
                genres: feed.genres,
                provider: discovery.activeProvider,
                accent: accent,
                isDark: isDark,
                isMonolith: isMonolith,
                onOpenGenre: (genre, pal, tag) =>
                    _openMood(genre, discovery.activeProvider, pal, tag),
                onOpenAll: () => _openAllMoods(
                    'Genres', feed.genres, discovery.activeProvider, true),
              ),
            ),
          if (discovery.isLoading && feed == null)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (discovery.error != null &&
              (feed == null || feed.sections.isEmpty))
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.explore_off_rounded,
                        size: 44,
                        color: isDark ? Colors.white38 : Colors.black38,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        discovery.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () => discovery.loadFeed(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (feed != null)
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, idx) {
                  final section = feed.sections[idx];
                  return DiscoverySectionView(
                    section: section,
                    isMonolith: isMonolith,
                    isDark: isDark,
                    onOpenPlaylist: (pl) => openDiscoveryPlaylist(context, pl),
                  );
                },
                childCount: feed.sections.length,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
      ),
    );
  }
}

class _StorefrontDropdown extends StatelessWidget {
  final DiscoveryProviderId active;
  final AppUiStyle uiStyle;
  final bool isDark;
  final Color accent;
  final ValueChanged<DiscoveryProviderId> onSelect;

  const _StorefrontDropdown({
    required this.active,
    required this.uiStyle,
    required this.isDark,
    required this.accent,
    required this.onSelect,
  });

  Widget _logoFor(DiscoveryProviderId id) {
    switch (id) {
      case DiscoveryProviderId.ytmusic:
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.asset(
            'assets/yt_music_icon.png',
            width: 16,
            height: 16,
            fit: BoxFit.cover,
          ),
        );
      case DiscoveryProviderId.deezer:
        return Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: const Color(0xFFA238FF),
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Icon(
            CupertinoIcons.heart_fill,
            size: 11,
            color: Colors.white,
          ),
        );
      case DiscoveryProviderId.apple:
        return Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFC5C7D), Color(0xFFFA243C)],
            ),
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Icon(
            Icons.apple_rounded,
            size: 13,
            color: Colors.white,
          ),
        );
      case DiscoveryProviderId.tidal:
        return Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: isDark ? Colors.white : Colors.black,
            borderRadius: BorderRadius.circular(5),
          ),
          child: CustomPaint(
            painter: _TidalLogoPainter(
              color: isDark ? Colors.black : Colors.white,
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMonolith = uiStyle == AppUiStyle.monolith;
    final label = isMonolith ? active.label.toUpperCase() : active.label;
    final fg = isDark ? Colors.white70 : Colors.black87;

    final pill = uiStyle == AppUiStyle.liquid
        ? GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 17),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _logoFor(active),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600, color: fg),
                ),
                const SizedBox(width: 4),
                Icon(CupertinoIcons.chevron_down, size: 13, color: fg),
              ],
            ),
          )
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isMonolith
                  ? (isDark ? const Color(0xFF0A0A0A) : Colors.white)
                  : (isDark ? Colors.white10 : Colors.black12),
              borderRadius: BorderRadius.circular(isMonolith ? 0.0 : 16.0),
              border: Border.all(
                color: isMonolith
                    ? (isDark
                        ? const Color(0xFF2A2A2A)
                        : const Color(0xFFD0D0D0))
                    : accent.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _logoFor(active),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    letterSpacing: isMonolith ? 0.6 : 0,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_drop_down, size: 18, color: fg),
              ],
            ),
          );

    return PopupMenuButton<DiscoveryProviderId>(
      tooltip: 'Switch discovery storefront',
      initialValue: active,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(isMonolith ? 0 : 14),
      ),
      onSelected: onSelect,
      itemBuilder: (_) => [
        for (final p in DiscoveryProviderId.availableValues)
          PopupMenuItem<DiscoveryProviderId>(
            value: p,
            child: Row(
              children: [
                _logoFor(p),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isMonolith ? p.label.toUpperCase() : p.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          p == active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (p == active) Icon(Icons.check_rounded, size: 16, color: accent),
              ],
            ),
          ),
      ],
      child: pill,
    );
  }
}

class _TidalLogoPainter extends CustomPainter {
  final Color color;
  const _TidalLogoPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final w = size.width;
    final h = size.height;
    final d = w * 0.14;

    void diamond(double cx, double cy) {
      final path = Path()
        ..moveTo(cx, cy - d)
        ..lineTo(cx + d, cy)
        ..lineTo(cx, cy + d)
        ..lineTo(cx - d, cy)
        ..close();
      canvas.drawPath(path, paint);
    }

    final topY = h * 0.37;
    diamond(w * 0.25, topY);
    diamond(w * 0.50, topY);
    diamond(w * 0.75, topY);
    diamond(w * 0.50, h * 0.63);
  }

  @override
  bool shouldRepaint(covariant _TidalLogoPainter old) => old.color != color;
}

class _MoodCardsSection extends StatelessWidget {
  final String title;
  final List<DiscoveryMood> moods;
  final DiscoveryProviderId provider;
  final bool isMonolith;
  final VoidCallback onOpenAll;
  final void Function(
    DiscoveryMood mood,
    (Color, Color, IconData) palette,
    String heroTag,
  ) onOpenMood;

  const _MoodCardsSection({
    required this.title,
    required this.moods,
    required this.provider,
    required this.isMonolith,
    required this.onOpenAll,
    required this.onOpenMood,
  });

  @override
  Widget build(BuildContext context) {
    final radius = isMonolith ? 0.0 : 16.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: HorizontalScrollWrapper(
        title: title,
        titleStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        itemWidth: 152,
        itemSpacing: 12,
        listHeight: 84,
        trailing: TextButton(
          onPressed: onOpenAll,
          child: const Text('All'),
        ),
        builder: (context, controller) => ListView.separated(
          controller: controller,
          scrollDirection: Axis.horizontal,
          itemCount: moods.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, idx) {
            final mood = moods[idx];
            final pal =
                kDiscoveryMoodPalettes[idx % kDiscoveryMoodPalettes.length];
            final heroTag = 'discovery_mood_${provider.name}_${mood.id}';
            return FluidPressScale(
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                onTap: () => onOpenMood(mood, pal, heroTag),
                child: Hero(
                  tag: heroTag,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Container(
                      width: 152,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            pal.$1.withValues(alpha: 0.88),
                            pal.$2.withValues(alpha: 0.84),
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                          width: 1,
                        ),
                      ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            right: -4,
                            bottom: -6,
                            child: Icon(
                              pal.$3,
                              size: 42,
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                          ),
                          Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              mood.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _GenresSection extends StatelessWidget {
  final List<DiscoveryMood> genres;
  final DiscoveryProviderId provider;
  final Color accent;
  final bool isDark;
  final bool isMonolith;
  final VoidCallback onOpenAll;
  final void Function(
    DiscoveryMood genre,
    (Color, Color, IconData) palette,
    String heroTag,
  ) onOpenGenre;

  const _GenresSection({
    required this.genres,
    required this.provider,
    required this.accent,
    required this.isDark,
    required this.isMonolith,
    required this.onOpenAll,
    required this.onOpenGenre,
  });

  @override
  Widget build(BuildContext context) {
    final radius = isMonolith ? 0.0 : 12.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: HorizontalScrollWrapper(
        title: 'Genres',
        titleStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        itemWidth: 120,
        itemSpacing: 10,
        listHeight: 46,
        trailing: TextButton(
          onPressed: onOpenAll,
          child: const Text('All'),
        ),
        builder: (context, controller) => ListView.separated(
          controller: controller,
          scrollDirection: Axis.horizontal,
          itemCount: genres.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, idx) {
            final g = genres[idx];
            final pal =
                kDiscoveryMoodPalettes[idx % kDiscoveryMoodPalettes.length];
            final heroTag = 'discovery_genre_${provider.name}_${g.id}';
            return FluidPressScale(
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                onTap: () => onOpenGenre(g, pal, heroTag),
                child: Hero(
                  tag: heroTag,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.07)
                            : Colors.black.withValues(alpha: 0.05),
                        border: Border.all(
                          color: isDark ? Colors.white12 : Colors.black12,
                          width: 1,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          g.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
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

class DiscoverySectionView extends StatelessWidget {
  final DiscoverySection section;
  final bool isMonolith;
  final bool isDark;
  final ValueChanged<DiscoveryPlaylist> onOpenPlaylist;

  const DiscoverySectionView({
    super.key,
    required this.section,
    required this.isMonolith,
    required this.isDark,
    required this.onOpenPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (section.playlists.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: HorizontalScrollWrapper(
              title: section.title,
              subtitle: section.subtitle,
              titleStyle:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              itemWidth: 148,
              itemSpacing: 14,
              listHeight: 204,
              builder: (context, controller) => ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                itemCount: section.playlists.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final pl = section.playlists[index];
                return FluidPressScale(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(isMonolith ? 0 : 12),
                    onTap: () => onOpenPlaylist(pl),
                    child: SizedBox(
                      width: 148,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius:
                                BorderRadius.circular(isMonolith ? 0 : 12),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: pl.coverUrl != null &&
                                      pl.coverUrl!.isNotEmpty
                                  ? UniversalImage(
                                      imageUrl: pl.coverUrl!,
                                      width: 148,
                                      height: 148,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(
                                      color: isDark
                                          ? Colors.white10
                                          : Colors.black12,
                                      child: const Icon(
                                        Icons.queue_music_rounded,
                                        size: 40,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            pl.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            pl.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (section.subtitle != null && section.subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      section.subtitle!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (section.tracks.isNotEmpty) ...[
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount:
                section.tracks.length > 10 ? 10 : section.tracks.length,
            itemBuilder: (context, idx) {
              return TrackListTile(
                track: section.tracks[idx],
                tracks: section.tracks,
                index: idx,
                fromDiscovery: true,
              );
            },
          ),
          if (section.tracks.length > 10)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DiscoveryAllTracksScreen(
                          title: section.title,
                          tracks: section.tracks,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.queue_music_rounded, size: 18),
                  label: Text('Load more · All (${section.tracks.length})'),
                ),
              ),
            ),
        ],
      ],
    );
  }
}
