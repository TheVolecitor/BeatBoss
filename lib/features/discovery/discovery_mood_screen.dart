import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/discovery/discovery_models.dart';
import '../../core/discovery/discovery_service.dart';
import '../../core/models/models.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/fluid_motion.dart';
import '../../core/theme/monolith_theme.dart';
import '../shared/track_list_tile.dart';
import 'discovery_screen.dart';

/// Shared gradient + icon palettes for discovery mood/genre cards.
const List<(Color, Color, IconData)> kDiscoveryMoodPalettes = [
  (Color(0xFF4F46E5), Color(0xFF7C3AED), Icons.headphones_rounded),
  (Color(0xFF0D9488), Color(0xFF059669), Icons.center_focus_strong_rounded),
  (Color(0xFFEA580C), Color(0xFFDC2626), Icons.bolt_rounded),
  (Color(0xFFDB2777), Color(0xFF9333EA), Icons.celebration_rounded),
  (Color(0xFF2563EB), Color(0xFF475569), Icons.water_drop_rounded),
  (Color(0xFF1E293B), Color(0xFF4338CA), Icons.nightlight_round),
  (Color(0xFFD97706), Color(0xFFE11D48), Icons.wb_sunny_rounded),
  (Color(0xFF059669), Color(0xFF0284C7), Icons.graphic_eq_rounded),
];

/// Dedicated grid screen showing all moods or genres stacked as cards.
class DiscoveryAllMoodsScreen extends StatelessWidget {
  final String title;
  final List<DiscoveryMood> items;
  final DiscoveryProviderId provider;
  final bool isGenre;

  const DiscoveryAllMoodsScreen({
    super.key,
    required this.title,
    required this.items,
    required this.provider,
    this.isGenre = false,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final radius = isMonolith ? 0.0 : 16.0;

    return Scaffold(
      backgroundColor: AppTheme.shellBackground(isDark, settings.uiStyle),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          '$title · ${provider.label}',
          style: isMonolith
              ? MonolithTheme.displayStyle(
                  isDark: isDark,
                  fontSize: 20,
                  letterSpacing: 1.0,
                )
              : const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.75,
        ),
        itemCount: items.length,
        itemBuilder: (context, idx) {
          final item = items[idx];
          final pal = kDiscoveryMoodPalettes[idx % kDiscoveryMoodPalettes.length];
          final heroTag =
              'discovery_all_${isGenre ? 'genre' : 'mood'}_${provider.name}_${item.id}';
          return FluidPressScale(
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: () {
                Navigator.of(context).push(
                  PageRouteBuilder<void>(
                    transitionDuration: const Duration(milliseconds: 360),
                    reverseTransitionDuration:
                        const Duration(milliseconds: 260),
                    pageBuilder: (_, __, ___) => DiscoveryMoodScreen(
                      mood: item,
                      provider: provider,
                      palette: pal,
                      heroTag: heroTag,
                    ),
                    transitionsBuilder:
                        (context, animation, secondaryAnimation, child) {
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
              },
              child: Hero(
                tag: heroTag,
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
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
                            size: 46,
                            color: Colors.white.withValues(alpha: 0.18),
                          ),
                        ),
                        Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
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
    );
  }
}

/// Dedicated full-screen page for a selected Discovery mood or genre,
/// animated via a [Hero] card expansion from [DiscoveryScreen].
class DiscoveryMoodScreen extends StatefulWidget {
  final DiscoveryMood mood;
  final DiscoveryProviderId provider;
  final (Color, Color, IconData) palette;
  final String heroTag;

  const DiscoveryMoodScreen({
    super.key,
    required this.mood,
    required this.provider,
    required this.palette,
    required this.heroTag,
  });

  @override
  State<DiscoveryMoodScreen> createState() => _DiscoveryMoodScreenState();
}

class _DiscoveryMoodScreenState extends State<DiscoveryMoodScreen> {
  DiscoveryFeed? _feed;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final discovery = context.read<DiscoveryService>();
      final feed = await discovery.fetchMoodFeed(
        widget.provider,
        widget.mood.id,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _feed = feed;
        _loading = false;
        if (feed.sections.isEmpty) {
          _error =
              'No items available for ${widget.mood.title} from ${widget.provider.label} right now.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load ${widget.mood.title} · ${widget.provider.label}.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final accent = Color(settings.accentColorValue);
    final pal = widget.palette;
    final shellBg = AppTheme.shellBackground(isDark, settings.uiStyle);
    final topPad = MediaQuery.paddingOf(context).top;
    final hsl2 = HSLColor.fromColor(pal.$2);
    final shiftedColor =
        hsl2.withHue((hsl2.hue + 26) % 360).withLightness(0.54).toColor();
    final highlightColor = Color.lerp(pal.$1, Colors.white, 0.30)!;

    final itemTotal = _feed == null
        ? 0
        : _feed!.sections.fold<int>(
            0, (sum, s) => sum + s.playlists.length + s.tracks.length);

    return Scaffold(
      backgroundColor: shellBg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Hero(
              tag: widget.heroTag,
              flightShuttleBuilder: (
                flightContext,
                animation,
                flightDirection,
                fromHeroContext,
                toHeroContext,
              ) {
                return Material(
                  type: MaterialType.transparency,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(isMonolith ? 0 : 16),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            pal.$1.withValues(alpha: 0.92),
                            pal.$2.withValues(alpha: 0.88),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.all(14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.mood.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: Material(
                type: MaterialType.transparency,
                child: ClipRect(
                  child: Stack(
                    children: [
                      // Multi-layer dynamic mood gradient that melts into shellBg
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                pal.$1.withValues(alpha: isDark ? 0.94 : 0.90),
                                pal.$2.withValues(alpha: isDark ? 0.78 : 0.74),
                                shiftedColor.withValues(
                                    alpha: isDark ? 0.42 : 0.36),
                                shellBg,
                              ],
                              stops: const [0.0, 0.42, 0.75, 1.0],
                            ),
                          ),
                        ),
                      ),
                      // Primary radial highlight orb (top-left)
                      Positioned(
                        top: -70,
                        left: -50,
                        child: Container(
                          width: 280,
                          height: 280,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                highlightColor.withValues(alpha: 0.38),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Secondary hue-shifted orb + concentric rings + mood icon (right)
                      Positioned(
                        right: -32,
                        top: -18,
                        child: SizedBox(
                          width: 220,
                          height: 220,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 220,
                                height: 220,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      shiftedColor.withValues(alpha: 0.42),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                width: 170,
                                height: 170,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.12),
                                    width: 1.2,
                                  ),
                                ),
                              ),
                              Container(
                                width: 118,
                                height: 118,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    width: 1.2,
                                  ),
                                  color: Colors.white.withValues(alpha: 0.06),
                                ),
                              ),
                              Icon(
                                pal.$3,
                                size: 62,
                                color: Colors.white.withValues(alpha: 0.28),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Bottom vertical fade into page background
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                shellBg.withValues(alpha: 0.35),
                                shellBg,
                              ],
                              stops: const [0.40, 0.80, 1.0],
                            ),
                          ),
                        ),
                      ),
                      // Foreground header content
                      Padding(
                        padding: EdgeInsets.fromLTRB(20, topPad + 12, 20, 26),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _HeaderCircleButton(
                                  icon: Icons.arrow_back_rounded,
                                  tooltip: 'Back',
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 11, vertical: 5),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.26),
                                      borderRadius: BorderRadius.circular(
                                          isMonolith ? 2 : 999),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.16),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(pal.$3,
                                            size: 13, color: Colors.white),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            widget.provider.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            Text(
                              widget.mood.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: isMonolith
                                  ? MonolithTheme.displayStyle(
                                      isDark: true,
                                      fontSize: 30,
                                      letterSpacing: 1.0,
                                    ).copyWith(color: Colors.white)
                                  : const TextStyle(
                                      color: Colors.white,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.6,
                                      height: 1.1,
                                    ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              itemTotal > 0
                                  ? '${widget.mood.title} · ${widget.provider.label} · $itemTotal picks'
                                  : '${widget.mood.title} · ${widget.provider.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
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
          ),
          if (_loading && _feed == null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: accent),
              ),
            )
          else if (_error != null && (_feed == null || _feed!.sections.isEmpty))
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
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () => _load(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (_feed != null) ...[
            if (_loading)
              SliverToBoxAdapter(
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: accent,
                  backgroundColor: accent.withValues(alpha: 0.15),
                ),
              ),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, idx) {
                  final section = _feed!.sections[idx];
                  return DiscoverySectionView(
                    section: section,
                    isMonolith: isMonolith,
                    isDark: isDark,
                    onOpenPlaylist: (pl) => openDiscoveryPlaylist(context, pl),
                  );
                },
                childCount: _feed!.sections.length,
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}


class _HeaderCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _HeaderCircleButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.26),
      shape: const CircleBorder(),
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white, size: 20),
        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
        padding: EdgeInsets.zero,
      ),
    );
  }
}

/// Dedicated screen showing all tracks in a discovery section when it exceeds 10.
class DiscoveryAllTracksScreen extends StatelessWidget {
  final String title;
  final List<Track> tracks;

  const DiscoveryAllTracksScreen({
    super.key,
    required this.title,
    required this.tracks,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;

    return Scaffold(
      backgroundColor: AppTheme.shellBackground(isDark, settings.uiStyle),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          '$title (${tracks.length})',
          style: isMonolith
              ? MonolithTheme.displayStyle(
                  isDark: isDark,
                  fontSize: 20,
                  letterSpacing: 1.0,
                )
              : const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 110),
        itemCount: tracks.length,
        itemBuilder: (context, idx) {
          return TrackListTile(
            track: tracks[idx],
            tracks: tracks,
            index: idx,
            fromDiscovery: true,
          );
        },
      ),
    );
  }
}
