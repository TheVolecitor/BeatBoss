import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../discovery/discovery_models.dart';
import '../models/addon_models.dart';
import '../utils/app_toast.dart';
import 'addon_service.dart';

enum ShareEntityType {
  track,
  playlist,
  album,
  artist;

  static ShareEntityType fromString(String? raw) {
    switch (raw?.toLowerCase()) {
      case 'playlist':
        return ShareEntityType.playlist;
      case 'album':
        return ShareEntityType.album;
      case 'artist':
        return ShareEntityType.artist;
      default:
        return ShareEntityType.track;
    }
  }

  String get label {
    switch (this) {
      case ShareEntityType.track:
        return 'Track';
      case ShareEntityType.playlist:
        return 'Playlist';
      case ShareEntityType.album:
        return 'Album';
      case ShareEntityType.artist:
        return 'Artist';
    }
  }
}

class SharePayload {
  final int version;
  final ShareEntityType type;
  final String id;
  final String addonId;
  final String addonName;
  final String title;
  final String artist;
  final String? album;
  final String? artworkUrl;
  final int? durationSeconds;
  final String? browseId;

  const SharePayload({
    this.version = 1,
    required this.type,
    required this.id,
    required this.addonId,
    required this.addonName,
    required this.title,
    required this.artist,
    this.album,
    this.artworkUrl,
    this.durationSeconds,
    this.browseId,
  });

  bool get isDiscoveryAddon => addonId.startsWith('discovery:');

  DiscoveryProviderId? get discoveryProvider {
    if (!isDiscoveryAddon) return null;
    final key = addonId.substring('discovery:'.length);
    return DiscoveryProviderId.fromString(key);
  }

  Map<String, dynamic> toJson() => {
        'v': version,
        't': type.name,
        'id': id,
        'aid': addonId,
        'an': addonName,
        'ti': title,
        'ar': artist,
        if (album != null && album!.isNotEmpty) 'al': album,
        if (artworkUrl != null && artworkUrl!.isNotEmpty) 'img': artworkUrl,
        if (durationSeconds != null && durationSeconds! > 0)
          'dur': durationSeconds,
        if (browseId != null && browseId!.isNotEmpty) 'bid': browseId,
      };

  factory SharePayload.fromJson(Map<String, dynamic> json) {
    return SharePayload(
      version: (json['v'] as num?)?.toInt() ?? 1,
      type: ShareEntityType.fromString(json['t']?.toString()),
      id: json['id']?.toString() ?? '',
      addonId: json['aid']?.toString() ?? '',
      addonName: json['an']?.toString() ?? 'BeatBoss',
      title: json['ti']?.toString() ?? '',
      artist: json['ar']?.toString() ?? '',
      album: json['al']?.toString(),
      artworkUrl: json['img']?.toString(),
      durationSeconds: (json['dur'] as num?)?.toInt(),
      browseId: json['bid']?.toString(),
    );
  }
}

class ShareService {
  ShareService._();

  static const String webShareBase = 'https://beatboss.thevolecitor.qzz.io/share/';
  static const String deepLinkBase = 'beatboss://share';
  static const MethodChannel deepLinkChannel =
      MethodChannel('com.thevolecitor.beatboss/deep_link');
  static Uri? pendingInitialUri;

  /// Encodes [payload] into a compact, URL-safe unpadded base64url string.
  static String encodePayload(SharePayload payload) {
    final jsonStr = jsonEncode(payload.toJson());
    final bytes = utf8.encode(jsonStr);
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Decodes a base64url string produced by [encodePayload].
  static SharePayload? decodePayload(String raw) {
    if (raw.isEmpty) return null;
    try {
      var normalized = raw.trim();
      final mod = normalized.length % 4;
      if (mod != 0) {
        normalized += '=' * (4 - mod);
      }
      final bytes = base64Url.decode(normalized);
      final map = jsonDecode(utf8.decode(bytes));
      if (map is! Map<String, dynamic>) return null;
      final payload = SharePayload.fromJson(map);
      if (payload.title.isEmpty && payload.id.isEmpty) return null;
      return payload;
    } catch (_) {
      return null;
    }
  }

  static String buildShareUrl(SharePayload payload) {
    final encoded = encodePayload(payload);
    return '$webShareBase?d=$encoded';
  }

  static String buildDeepLink(SharePayload payload) {
    final encoded = encodePayload(payload);
    return '$deepLinkBase?d=$encoded';
  }

  /// Parses `beatboss://share?d=...`, `https://beatboss.thevolecitor.qzz.io/share/?d=...`,
  /// or `#...` fragment URLs into a [SharePayload].
  static SharePayload? parseUri(Uri uri) {
    final d = uri.queryParameters['d'];
    if (d != null && d.isNotEmpty) {
      return decodePayload(d);
    }
    if (uri.fragment.isNotEmpty) {
      final frag = uri.fragment.startsWith('d=')
          ? uri.fragment.substring(2)
          : uri.fragment;
      return decodePayload(frag);
    }
    return null;
  }

  static String discoveryAddonId(DiscoveryProviderId provider) =>
      'discovery:${provider.name}';

  static String _resolveAddonName(
    AddonService addonService,
    String addonId,
  ) {
    if (addonId.startsWith('discovery:')) {
      final key = addonId.substring('discovery:'.length);
      return DiscoveryProviderId.fromString(key).label;
    }
    if (addonId == 'com.beatboss.ytmusic') return 'YouTube Music';
    if (addonId == 'local') return 'Local Library';
    final match = addonService.installedAddons
        .where((a) => a.id == addonId)
        .firstOrNull;
    if (match != null) return match.name;
    return addonId.isNotEmpty ? addonId : 'BeatBoss';
  }

  /// Shares a track, playlist, album, or artist following BeatBoss's rules:
  /// - [fromSearch] -> uses the active addon automatically (no popup).
  /// - [fromDiscovery] or `discovery:*` [sourceAddonId] -> uses discovery provider ID (no popup).
  /// - Otherwise (Home, Recs, Library, Player, etc.) -> shows an addon picker dialog
  ///   defaulting to the active addon.
  static Future<void> shareEntity(
    BuildContext context, {
    required ShareEntityType type,
    required String id,
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    int? durationSeconds,
    String? browseId,
    String? sourceAddonId,
    bool fromSearch = false,
    bool fromDiscovery = false,
  }) async {
    final addonService = context.read<AddonService>();
    final isDiscovery = fromDiscovery ||
        (sourceAddonId != null && sourceAddonId.startsWith('discovery:'));

    if (fromSearch || isDiscovery) {
      final resolvedId = isDiscovery
          ? (sourceAddonId ?? discoveryAddonId(DiscoveryProviderId.ytmusic))
          : (addonService.activeAddonId ??
              sourceAddonId ??
              (addonService.installedAddons.isNotEmpty
                  ? addonService.installedAddons.first.id
                  : 'com.beatboss.ytmusic'));
      final resolvedName = _resolveAddonName(addonService, resolvedId);
      final payload = SharePayload(
        type: type,
        id: id,
        addonId: resolvedId,
        addonName: resolvedName,
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artworkUrl,
        durationSeconds: durationSeconds,
        browseId: browseId,
      );
      await _dispatchShare(context, payload);
      return;
    }

    // Non-search, non-discovery: show addon picker dialog defaulting to active addon
    final addons = addonService.installedAddons;
    if (addons.isEmpty) {
      final payload = SharePayload(
        type: type,
        id: id,
        addonId: sourceAddonId ?? 'com.beatboss.ytmusic',
        addonName: _resolveAddonName(
            addonService, sourceAddonId ?? 'com.beatboss.ytmusic'),
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artworkUrl,
        durationSeconds: durationSeconds,
        browseId: browseId,
      );
      await _dispatchShare(context, payload);
      return;
    }

    final defaultAddonId =
        addons.any((a) => a.id == addonService.activeAddonId)
            ? addonService.activeAddonId!
            : (sourceAddonId != null && addons.any((a) => a.id == sourceAddonId)
                ? sourceAddonId
                : addons.first.id);

    final picked = await showDialog<({AddonManifest addon, bool copyOnly})>(
      context: context,
      builder: (ctx) => _ShareAddonPickerDialog(
        title: title,
        subtitle: artist,
        type: type,
        addons: addons,
        initialAddonId: defaultAddonId,
      ),
    );
    if (picked == null || !context.mounted) return;

    final payload = SharePayload(
      type: type,
      id: id,
      addonId: picked.addon.id,
      addonName: picked.addon.name,
      title: title,
      artist: artist,
      album: album,
      artworkUrl: artworkUrl,
      durationSeconds: durationSeconds,
      browseId: browseId,
    );
    if (picked.copyOnly) {
      await Clipboard.setData(ClipboardData(text: buildShareUrl(payload)));
      if (context.mounted) {
        AppToast.show(context, 'Share link copied');
      }
    } else {
      await _dispatchShare(context, payload);
    }
  }

  static Future<void> registerLinuxAppImageSchemeIfNeeded() async {
    if (kIsWeb || !Platform.isLinux) return;
    try {
      final appImagePath = Platform.environment['APPIMAGE'];
      if (appImagePath == null || appImagePath.isEmpty) return;
      final home = Platform.environment['HOME'];
      if (home == null || home.isEmpty) return;

      final appsDir = Directory('$home/.local/share/applications');
      if (!await appsDir.exists()) {
        await appsDir.create(recursive: true);
      }
      final desktopFile = File('${appsDir.path}/beatboss.desktop');
      final execLine = appImagePath.contains(' ')
          ? 'Exec="$appImagePath" %U'
          : 'Exec=$appImagePath %U';

      if (await desktopFile.exists()) {
        final existing = await desktopFile.readAsString();
        if (existing.contains(execLine) &&
            existing.contains('x-scheme-handler/beatboss;')) {
          return;
        }
      }

      final content = '''[Desktop Entry]
Type=Application
Name=BeatBoss
$execLine
Icon=beatboss
Terminal=false
Categories=AudioVideo;Audio;
MimeType=x-scheme-handler/beatboss;
''';
      await desktopFile.writeAsString(content);
      await Process.run('update-desktop-database', [appsDir.path]);
      await Process.run(
        'xdg-mime',
        ['default', 'beatboss.desktop', 'x-scheme-handler/beatboss'],
      );
    } catch (_) {}
  }

  static Future<void> _dispatchShare(
    BuildContext context,
    SharePayload payload,
  ) async {
    final url = buildShareUrl(payload);
    final label = payload.artist.isNotEmpty
        ? '${payload.title} — ${payload.artist}'
        : payload.title;
    try {
      await SharePlus.instance.share(
        ShareParams(text: '$label\n$url', subject: payload.title),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        AppToast.show(context, 'Share link copied');
      }
    }
  }
}

class _ShareAddonPickerDialog extends StatefulWidget {
  final String title;
  final String subtitle;
  final ShareEntityType type;
  final List<AddonManifest> addons;
  final String initialAddonId;

  const _ShareAddonPickerDialog({
    required this.title,
    required this.subtitle,
    required this.type,
    required this.addons,
    required this.initialAddonId,
  });

  @override
  State<_ShareAddonPickerDialog> createState() =>
      _ShareAddonPickerDialogState();
}

class _ShareAddonPickerDialogState extends State<_ShareAddonPickerDialog> {
  late String _selectedAddonId;

  @override
  void initState() {
    super.initState();
    _selectedAddonId = widget.initialAddonId;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selectedAddon = widget.addons.firstWhere(
      (a) => a.id == _selectedAddonId,
      orElse: () => widget.addons.first,
    );

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.share_rounded, color: cs.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text('Share ${widget.type.label}')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (widget.subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Share via addon',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: selectedAddon.id,
              isExpanded: true,
              decoration: InputDecoration(
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              items: widget.addons
                  .map(
                    (a) => DropdownMenuItem<String>(
                      value: a.id,
                      child: Text(
                        a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedAddonId = val);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).pop(
            (addon: selectedAddon, copyOnly: true),
          ),
          icon: const Icon(Icons.copy_rounded, size: 16),
          label: const Text('Copy Link'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(
            (addon: selectedAddon, copyOnly: false),
          ),
          icon: const Icon(Icons.share_rounded, size: 16),
          label: const Text('Share'),
        ),
      ],
    );
  }
}
