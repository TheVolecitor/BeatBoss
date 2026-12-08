import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/addon_models.dart';
import '../../core/recommendations/track_matching.dart';
import '../../core/services/addon_service.dart';
import '../../core/utils/app_toast.dart';
import 'addon_detail_screen.dart';

/// Splits a comma-separated artist string into distinct trimmed names.
List<String> splitArtists(String raw) {
  final parts = raw.split(',');
  final seen = <String>{};
  final out = <String>[];
  for (final p in parts) {
    final trimmed = p.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) {
      out.add(trimmed);
    }
  }
  return out;
}

/// Shows a picker dialog when [artists] has multiple comma-separated names.
Future<String?> showArtistPickerDialog(
  BuildContext context,
  List<String> artists,
) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(AppStrings.of(ctx).goToArtist),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      content: SizedBox(
        width: 320,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: artists.length,
          itemBuilder: (itemCtx, index) {
            final artist = artists[index];
            return ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(ctx).pop(artist),
            );
          },
        ),
      ),
    ),
  );
}

/// Picks the search result that best fits [name]: an exact (normalised) name
/// match if there is one, otherwise the first artist. Null when [artists] is
/// empty.
AddonArtist? pickArtist(List<AddonArtist> artists, String name) {
  if (artists.isEmpty) return null;
  final wanted = normalizeForMatch(name);
  for (final a in artists) {
    if (normalizeForMatch(a.name) == wanted) return a;
  }
  return artists.first;
}

/// Opens the page of an artist the addon knows by id.
void openArtistPage(
  BuildContext context, {
  required String id,
  required String addonId,
  required String name,
  String? artwork,
}) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AddonDetailScreen(
        id: id,
        type: AddonDetailType.artist,
        addonId: addonId,
        initialTitle: name,
        initialArtwork: artwork,
      ),
    ),
  );
}

/// Opens the page for the artist called [name], looking it up in the active
/// addon first. Returns false when the addon has no such artist, so the
/// caller can do something else (like start a radio).
Future<bool> openArtistByName(BuildContext context, String name) async {
  final artists = splitArtists(name);
  String target = name.trim();
  if (artists.length > 1) {
    final picked = await showArtistPickerDialog(context, artists);
    if (picked == null || !context.mounted) return true;
    target = picked;
  } else if (artists.length == 1) {
    target = artists.first;
  }

  final addons = context.read<AddonService>();
  AddonSearchResult? result;
  try {
    result = await addons.search(target, limit: 10);
  } catch (e) {
    print('openArtistByName: search failed for "$target": $e');
  }
  final artist = pickArtist(result?.artists ?? const [], target);
  if (artist == null ||
      normalizeForMatch(artist.name) != normalizeForMatch(target) ||
      !context.mounted) {
    if (artists.length > 1 && context.mounted) {
      AppToast.show(
        context,
        AppStrings.of(context).noArtistPageFound(target),
        isError: true,
      );
      return true;
    }
    return false;
  }
  openArtistPage(
    context,
    id: artist.id,
    addonId: artist.addonId,
    name: artist.name,
    artwork: artist.artworkURL,
  );
  return true;
}

/// Opens the page of an album the addon knows by id.
void openAlbumPage(
  BuildContext context, {
  required String id,
  required String addonId,
  required String title,
  String? artwork,
}) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AddonDetailScreen(
        id: id,
        type: AddonDetailType.album,
        addonId: addonId,
        initialTitle: title,
        initialArtwork: artwork,
      ),
    ),
  );
}

/// Opens the page for the album called [albumTitle], looking it up in the
/// active addon. Returns false when no matching album is found.
Future<bool> openAlbumByName(
  BuildContext context,
  String albumTitle, {
  String? artistName,
}) async {
  final target = albumTitle.trim();
  if (target.isEmpty) return false;
  final addons = context.read<AddonService>();
  AddonSearchResult? result;
  try {
    result = await addons.search(target, limit: 15);
  } catch (e) {
    print('openAlbumByName: search failed for "$target": $e');
  }
  final albums = result?.albums ?? const <AddonAlbum>[];
  if (albums.isEmpty || !context.mounted) return false;
  final wantedAlbum = normalizeForMatch(target);
  final wantedArtist =
      artistName != null ? normalizeForMatch(artistName) : '';
  AddonAlbum? match;
  for (final a in albums) {
    if (normalizeForMatch(a.title) == wantedAlbum) {
      if (wantedArtist.isEmpty ||
          normalizeForMatch(a.artist).contains(wantedArtist) ||
          wantedArtist.contains(normalizeForMatch(a.artist))) {
        match = a;
        break;
      }
      match ??= a;
    }
  }
  match ??= albums.firstWhere(
    (a) => normalizeForMatch(a.title) == wantedAlbum,
    orElse: () => albums.first,
  );
  if (normalizeForMatch(match.title) != wantedAlbum || !context.mounted) {
    return false;
  }
  openAlbumPage(
    context,
    id: match.id,
    addonId: match.addonId,
    title: match.title,
    artwork: match.artworkURL,
  );
  return true;
}

/// Renders comma-separated artist names where each artist is individually
/// tappable to open that specific artist's page.
class ClickableArtistText extends StatefulWidget {
  final String artist;
  final TextStyle? style;
  final TextAlign textAlign;
  final int maxLines;

  const ClickableArtistText(
    this.artist, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
    this.maxLines = 1,
  });

  @override
  State<ClickableArtistText> createState() => _ClickableArtistTextState();
}

class _ClickableArtistTextState extends State<ClickableArtistText> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  Future<void> _openSingle(String name) async {
    if (!await openArtistByName(context, name) && mounted) {
      AppToast.show(
        context,
        AppStrings.of(context).noArtistPageFound(name),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final parts = splitArtists(widget.artist);
    if (parts.length <= 1) {
      final single = parts.isEmpty ? widget.artist : parts.first;
      return GestureDetector(
        onTap: () => _openSingle(single),
        child: Text(
          widget.artist,
          maxLines: widget.maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: widget.textAlign,
          style: widget.style,
        ),
      );
    }

    final spans = <InlineSpan>[];
    for (var i = 0; i < parts.length; i++) {
      final name = parts[i];
      final rec = TapGestureRecognizer()..onTap = () => _openSingle(name);
      _recognizers.add(rec);
      spans.add(TextSpan(text: name, recognizer: rec));
      if (i < parts.length - 1) {
        spans.add(const TextSpan(text: ', '));
      }
    }

    return Text.rich(
      TextSpan(children: spans, style: widget.style),
      maxLines: widget.maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: widget.textAlign,
    );
  }
}
