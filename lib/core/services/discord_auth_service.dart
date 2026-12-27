import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/safe_secret_store.dart';

/// Stores and validates a Discord user account session for Gateway-based
/// Rich Presence across mobile and desktop.
class DiscordAuthService extends ChangeNotifier {
  static const String appId = '1466686438450925786';
  static const String _apiRoot = 'https://discord.com/api/v10';

  static const String _kTokenKey = 'discord_rpc_token';
  static const String _kUserIdKey = 'discord_rpc_user_id';
  static const String _kUsernameKey = 'discord_rpc_username';
  static const String _kDisplayNameKey = 'discord_rpc_display_name';
  static const String _kAvatarKey = 'discord_rpc_avatar';

  DiscordAuthService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, String> _externalAssetCache = {};
  final Map<String, Future<String?>> _externalAssetInFlight = {};
  Map<String, String>? _appAssetsCache;
  Future<Map<String, String>?>? _appAssetsInFlight;

  String? _token;
  String? _userId;
  String? _username;
  String? _displayName;
  String? _avatarHash;
  String? lastAuthError;

  bool get isAuthenticated => _token != null && _token!.isNotEmpty;
  String? get token => _token;
  String? get userId => _userId;
  String? get username => _username;
  String? get displayName =>
      (_displayName != null && _displayName!.isNotEmpty)
          ? _displayName
          : _username;

  String? get avatarUrl {
    if (_userId == null || _avatarHash == null || _avatarHash!.isEmpty) {
      return null;
    }
    final ext = _avatarHash!.startsWith('a_') ? 'gif' : 'png';
    return 'https://cdn.discordapp.com/avatars/$_userId/$_avatarHash.$ext?size=128';
  }

  Future<void> init() async {
    _token = await SafeSecretStore.read(key: _kTokenKey);
    _userId = await SafeSecretStore.read(key: _kUserIdKey);
    _username = await SafeSecretStore.read(key: _kUsernameKey);
    _displayName = await SafeSecretStore.read(key: _kDisplayNameKey);
    _avatarHash = await SafeSecretStore.read(key: _kAvatarKey);
    notifyListeners();
  }

  /// Validates [rawToken] against Discord `/users/@me` and persists the session.
  Future<bool> connect(String rawToken) async {
    var trimmed = rawToken.trim();
    if (trimmed.startsWith('"') && trimmed.endsWith('"') && trimmed.length > 2) {
      trimmed = trimmed.substring(1, trimmed.length - 1).trim();
    }
    if (trimmed.isEmpty) {
      lastAuthError = 'Please enter your Discord token';
      return false;
    }
    lastAuthError = null;
    try {
      final resp = await _client.get(
        Uri.parse('$_apiRoot/users/@me'),
        headers: {'Authorization': trimmed},
      );
      if (resp.statusCode != 200) {
        lastAuthError = resp.statusCode == 401
            ? 'Invalid or expired Discord token'
            : 'Discord login failed (HTTP ${resp.statusCode})';
        return false;
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final id = data['id']?.toString();
      final user = data['username']?.toString();
      if (id == null || id.isEmpty || user == null || user.isEmpty) {
        lastAuthError = 'Could not read Discord account info';
        return false;
      }
      final globalName = data['global_name']?.toString() ?? '';
      final avatar = data['avatar']?.toString() ?? '';

      _token = trimmed;
      _userId = id;
      _username = user;
      _displayName = globalName;
      _avatarHash = avatar;
      _externalAssetCache.clear();

      await SafeSecretStore.write(key: _kTokenKey, value: trimmed);
      await SafeSecretStore.write(key: _kUserIdKey, value: id);
      await SafeSecretStore.write(key: _kUsernameKey, value: user);
      await SafeSecretStore.write(key: _kDisplayNameKey, value: globalName);
      await SafeSecretStore.write(key: _kAvatarKey, value: avatar);

      notifyListeners();
      return true;
    } catch (e) {
      lastAuthError = 'Connection error: $e';
      return false;
    }
  }

  /// Resolves an external image URL to Discord's `mp:external/...` asset path
  /// required by Gateway `op: 3` activities.
  Future<String?> resolveExternalAsset(String imageUrl) async {
    final token = _token;
    if (token == null || token.isEmpty) return null;
    if (!imageUrl.startsWith('http://') && !imageUrl.startsWith('https://')) {
      return imageUrl;
    }
    final cached = _externalAssetCache[imageUrl];
    if (cached != null) return cached;

    final existing = _externalAssetInFlight[imageUrl];
    if (existing != null) return existing;

    final future = _fetchExternalAsset(token, imageUrl);
    _externalAssetInFlight[imageUrl] = future;
    try {
      return await future;
    } finally {
      _externalAssetInFlight.remove(imageUrl);
    }
  }

  String _resizeCoverUrlForDiscord(String imageUrl) {
    var url = imageUrl.trim();
    // Tidal: 1280x1280 -> 640x640
    url = url.replaceAllMapped(
      RegExp(r'/(1280x1280|1080x1080|1000x1000)\.(jpg|jpeg|png|webp)',
          caseSensitive: false),
      (m) => '/640x640.${m.group(2)}',
    );
    // Google / YouTube Music: =w1200-h1200 / =s1200 -> =w512-h512
    url = url.replaceAllMapped(
      RegExp(r'=w\d+-h\d+[^&\s]*'),
      (_) => '=w512-h512-l90-rj',
    );
    // Apple Music: 1200x1200bb -> 512x512bb
    url = url.replaceAllMapped(
      RegExp(r'/\d{4}x\d{4}bb\.', caseSensitive: false),
      (_) => '/512x512bb.',
    );
    // Qobuz: _max.jpg -> _600.jpg
    url = url.replaceAll('_max.jpg', '_600.jpg');
    return url;
  }

  Future<String?> _postExternalAsset(String token, String targetUrl) async {
    try {
      final resp = await _client
          .post(
            Uri.parse('$_apiRoot/applications/$appId/external-assets'),
            headers: {
              'Authorization': token,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'urls': [targetUrl],
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final list = jsonDecode(resp.body);
        if (list is List && list.isNotEmpty) {
          final first = list.first;
          if (first is Map && first['external_asset_path'] != null) {
            final rawPath = first['external_asset_path'].toString();
            if (rawPath.isNotEmpty) {
              return rawPath.startsWith('mp:') ? rawPath : 'mp:$rawPath';
            }
          }
        }
        debugPrint('[DiscordAuth] external-assets empty for $targetUrl: ${resp.body}');
      } else {
        debugPrint('[DiscordAuth] external-assets HTTP ${resp.statusCode} for $targetUrl: ${resp.body}');
      }
    } catch (e) {
      debugPrint('[DiscordAuth] external-assets error for $targetUrl: $e');
    }
    return null;
  }

  Future<String?> _fetchExternalAsset(String token, String imageUrl) async {
    final resizedUrl = _resizeCoverUrlForDiscord(imageUrl);
    var resolved = await _postExternalAsset(token, resizedUrl);
    if (resolved == null && imageUrl.startsWith('http')) {
      final proxyUrl =
          'https://wsrv.nl/?url=${Uri.encodeComponent(imageUrl)}&w=512&h=512&fit=cover&output=jpg';
      resolved = await _postExternalAsset(token, proxyUrl);
    }
    if (resolved != null) {
      if (_externalAssetCache.length > 200) {
        _externalAssetCache.clear();
      }
      _externalAssetCache[imageUrl] = resolved;
    }
    return resolved;
  }

  /// Resolves a named Developer Portal art asset (e.g. `play`, `pause`, `logo`)
  /// to its numeric snowflake asset ID required by Gateway `op: 3`.
  Future<String?> resolveAppAsset(String name) async {
    if (_appAssetsCache == null) {
      _appAssetsInFlight ??= _fetchAppAssets();
      try {
        _appAssetsCache = await _appAssetsInFlight;
      } finally {
        _appAssetsInFlight = null;
      }
    }
    return _appAssetsCache?[name];
  }

  Future<Map<String, String>?> _fetchAppAssets() async {
    try {
      final headers = <String, String>{};
      if (_token != null && _token!.isNotEmpty) {
        headers['Authorization'] = _token!;
      }
      final resp = await _client
          .get(
            Uri.parse('$_apiRoot/oauth2/applications/$appId/assets'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final list = jsonDecode(resp.body);
        if (list is List) {
          final map = <String, String>{};
          for (final item in list) {
            if (item is Map && item['name'] != null && item['id'] != null) {
              map[item['name'].toString()] = item['id'].toString();
            }
          }
          return map;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> logout() async {
    _token = null;
    _userId = null;
    _username = null;
    _displayName = null;
    _avatarHash = null;
    _externalAssetCache.clear();
    await SafeSecretStore.delete(key: _kTokenKey);
    await SafeSecretStore.delete(key: _kUserIdKey);
    await SafeSecretStore.delete(key: _kUsernameKey);
    await SafeSecretStore.delete(key: _kDisplayNameKey);
    await SafeSecretStore.delete(key: _kAvatarKey);
    notifyListeners();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
}

