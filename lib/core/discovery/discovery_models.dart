import 'package:flutter/foundation.dart' show kIsWeb;

import '../models/models.dart';

enum DiscoveryProviderId {
  ytmusic,
  deezer,
  apple,
  tidal;

  String get label {
    switch (this) {
      case DiscoveryProviderId.ytmusic:
        return 'YouTube Music';
      case DiscoveryProviderId.deezer:
        return 'Deezer';
      case DiscoveryProviderId.apple:
        return 'Apple Music';
      case DiscoveryProviderId.tidal:
        return 'Tidal';
    }
  }

  String get subtitle {
    switch (this) {
      case DiscoveryProviderId.ytmusic:
        return 'Moods, charts & curated mixes';
      case DiscoveryProviderId.deezer:
        return 'Open charts, genres & ISRC metadata';
      case DiscoveryProviderId.apple:
        return 'Editorial charts & Apple storefront';
      case DiscoveryProviderId.tidal:
        return 'Hi-res editorial moods & playlists';
    }
  }

  String get addonTag => 'discovery:$name';

  static List<DiscoveryProviderId> get availableValues => kIsWeb
      ? const [DiscoveryProviderId.apple, DiscoveryProviderId.tidal]
      : values;

  static DiscoveryProviderId fromString(String? raw) {
    final list = availableValues;
    return list.firstWhere(
      (e) => e.name == raw,
      orElse: () => list.first,
    );
  }
}

class DiscoveryMood {
  final String id;
  final String title;
  final String query;
  final int? genreId;
  final String? browseId;
  final String? params;

  const DiscoveryMood({
    required this.id,
    required this.title,
    required this.query,
    this.genreId,
    this.browseId,
    this.params,
  });
}

class DiscoveryPlaylist {
  final String id;
  final String title;
  final String subtitle;
  final String? coverUrl;
  final DiscoveryProviderId provider;
  final int? trackCount;
  final String? browseId;

  const DiscoveryPlaylist({
    required this.id,
    required this.title,
    required this.subtitle,
    this.coverUrl,
    required this.provider,
    this.trackCount,
    this.browseId,
  });
}

class DiscoverySection {
  final String id;
  final String title;
  final String? subtitle;
  final List<Track> tracks;
  final List<DiscoveryPlaylist> playlists;

  const DiscoverySection({
    required this.id,
    required this.title,
    this.subtitle,
    this.tracks = const [],
    this.playlists = const [],
  });

  bool get isEmpty => tracks.isEmpty && playlists.isEmpty;
}

class DiscoveryFeed {
  final DiscoveryProviderId provider;
  final String? moodId;
  final List<DiscoveryMood> moods;
  final List<DiscoveryMood> genres;
  final List<DiscoverySection> sections;
  final DateTime fetchedAt;

  const DiscoveryFeed({
    required this.provider,
    this.moodId,
    required this.moods,
    this.genres = const [],
    required this.sections,
    required this.fetchedAt,
  });
}

