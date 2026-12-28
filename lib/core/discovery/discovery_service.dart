import 'package:flutter/foundation.dart';

import '../models/models.dart';
import 'apple_discovery_provider.dart';
import 'deezer_discovery_provider.dart';
import 'discovery_models.dart';
import 'discovery_provider.dart';
import 'tidal_discovery_provider.dart';
import 'ytmusic_discovery_provider.dart';

class DiscoveryService extends ChangeNotifier {
  static const Duration _cacheTtl = Duration(minutes: 15);

  final Map<DiscoveryProviderId, DiscoveryProvider> _providers;
  final Map<String, DiscoveryFeed> _cache = {};

  DiscoveryProviderId _activeProvider =
      kIsWeb ? DiscoveryProviderId.apple : DiscoveryProviderId.ytmusic;
  String? _selectedMoodId;
  DiscoveryFeed? _currentFeed;
  bool _isLoading = false;
  String? _error;

  DiscoveryService({
    Map<DiscoveryProviderId, DiscoveryProvider>? providers,
    DiscoveryProviderId? initialProvider,
  })  : _providers = providers ??
            {
              DiscoveryProviderId.ytmusic: YtmDiscoveryProvider(),
              DiscoveryProviderId.deezer: DeezerDiscoveryProvider(),
              DiscoveryProviderId.apple: AppleDiscoveryProvider(),
              DiscoveryProviderId.tidal: TidalDiscoveryProvider(),
            },
        _activeProvider = initialProvider ??
            (kIsWeb ? DiscoveryProviderId.apple : DiscoveryProviderId.ytmusic);

  DiscoveryProviderId get activeProvider => _activeProvider;
  String? get selectedMoodId => _selectedMoodId;
  DiscoveryFeed? get currentFeed => _currentFeed;
  bool get isLoading => _isLoading;
  String? get error => _error;

  String _cacheKey(DiscoveryProviderId provider, String? moodId) =>
      '${provider.name}|${moodId ?? 'home'}';

  Future<void> setProvider(DiscoveryProviderId provider) async {
    if (kIsWeb &&
        (provider == DiscoveryProviderId.ytmusic ||
            provider == DiscoveryProviderId.deezer)) {
      provider = DiscoveryProviderId.apple;
    }
    if (_activeProvider == provider && _currentFeed != null) return;
    _activeProvider = provider;
    await loadFeed();
  }

  Future<void> setMood(String? moodId) async {
    final normalized = (moodId != null && moodId.isEmpty) ? null : moodId;
    if (_selectedMoodId == normalized && _currentFeed != null) return;
    _selectedMoodId = normalized;
    await loadFeed();
  }

  Future<void> loadFeed({bool forceRefresh = false}) async {
    final key = _cacheKey(_activeProvider, _selectedMoodId);
    if (!forceRefresh) {
      final cached = _cache[key];
      if (cached != null &&
          DateTime.now().difference(cached.fetchedAt) <= _cacheTtl) {
        _currentFeed = cached;
        _error = null;
        notifyListeners();
        return;
      }
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final provider = _providers[_activeProvider]!;
      final feed = await provider.fetchFeed(moodId: _selectedMoodId);
      _cache[key] = feed;
      _currentFeed = feed;
      if (feed.sections.isEmpty) {
        _error = 'No discovery items available from ${provider.id.label} right now.';
      }
    } catch (e) {
      _error = 'Failed to load ${activeProvider.label} discovery.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<DiscoveryFeed> fetchMoodFeed(
    DiscoveryProviderId providerId,
    String moodId, {
    bool forceRefresh = false,
  }) async {
    final key = _cacheKey(providerId, moodId);
    if (!forceRefresh) {
      final cached = _cache[key];
      if (cached != null &&
          DateTime.now().difference(cached.fetchedAt) <= _cacheTtl) {
        return cached;
      }
    }
    final provider = _providers[providerId]!;
    final feed = await provider.fetchFeed(moodId: moodId);
    _cache[key] = feed;
    return feed;
  }

  Future<List<Track>> loadPlaylistTracks(DiscoveryPlaylist playlist) async {
    final provider = _providers[playlist.provider];
    if (provider == null) return const [];
    return provider.fetchPlaylistTracks(playlist);
  }

  void clearCache() {
    _cache.clear();
  }
}

