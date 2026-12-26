/// Track model matching DAB API response structure
class Track {
  final String id;
  final String title;
  final String artist;
  final String? albumTitle;
  final String? albumCover;
  final String? albumId;
  final String? artistId;
  final int? duration; // Seconds
  final AudioQuality? audioQuality;
  final Map<String, dynamic>?
      rawData; // Store original API response for fidelity
  // Addon tracking - identifies which addon owns this track
  final String? addonId;
  final String? addonTrackId; // Original track ID within the addon
  final String?
      streamURL; // Pre-resolved stream URL (Eclipse spec optional field)
  final String? isrc; // ISRC code for cross-addon matching & metadata
  final String? infoText; // Extra info text to display next to artist
  final bool isPodcast;

  Track({
    required this.id,
    required this.title,
    required this.artist,
    this.albumTitle,
    this.albumCover,
    this.albumId,
    this.artistId,
    this.duration,
    this.audioQuality,
    this.rawData,
    this.addonId,
    this.addonTrackId,
    this.streamURL,
    this.isrc,
    this.infoText,
    this.isPodcast = false,
  });

  factory Track.fromJson(Map<String, dynamic> json) {
    // Handle both string and int IDs
    final idVal = json['id']?.toString() ?? '';

    return Track(
      id: idVal,
      title: json['title'] ?? 'Unknown Title',
      artist: json['artist'] ?? 'Unknown Artist',
      albumTitle: json['albumTitle'] ?? json['album'],
      // Support both DAB field names and Eclipse spec 'artworkURL' / 'artworkUrl'
      albumCover: json['albumCover'] ??
          json['artworkURL'] ??
          json['artworkUrl'] ??
          json['image'] ??
          json['cover'],
      albumId: json['albumId']?.toString() ?? json['album_id']?.toString(),
      artistId: json['artistId']?.toString() ?? json['artist_id']?.toString(),
      duration: json['duration'] is int
          ? json['duration']
          : int.tryParse(json['duration']?.toString() ?? ''),
      audioQuality: json['audioQuality'] != null
          ? AudioQuality.fromJson(json['audioQuality'])
          : null,
      rawData: json,
      addonId: json['addonId'],
      addonTrackId: json['addonTrackId'],
      streamURL: json['streamURL'] ?? json['url'],
      isrc:
          (json['isrc'] is String && (json['isrc'] as String).trim().isNotEmpty)
              ? (json['isrc'] as String).trim()
              : null,
      infoText: json['infoText'] ?? json['infotext'],
      isPodcast: json['isPodcast'] == true || json['is_podcast'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'albumTitle': albumTitle,
      'albumCover': albumCover,
      'albumId': albumId,
      'artistId': artistId,
      'duration': duration,
      'audioQuality': audioQuality?.toJson(),
      'addonId': addonId,
      'addonTrackId': addonTrackId,
      'streamURL': streamURL,
      if (isrc != null) 'isrc': isrc,
      if (isPodcast) 'isPodcast': true,
    };
  }

  // Helpers for UI which likely expects 'album' and 'image'
  String get displayImage {
    final url = albumCover ?? '';
    if (url.contains('lh3.googleusercontent.com') ||
        url.contains('yt3.ggpht.com') ||
        url.contains('lh3.ggpht.com') ||
        url.contains('yt3.googleusercontent.com')) {
      final resized =
          url.replaceFirst(RegExp(r'=w\d+-h\d+[^?&#]*'), '=w1200-h1200-l90-rj');
      if (resized != url) return resized;
      return url.replaceFirst(RegExp(r'=s\d+[^?&#]*'), '=s1200');
    }
    return url;
  }

  bool get isHiRes => audioQuality?.isHiRes ?? false;
  bool get isUnresolvedDiscovery =>
      addonId != null && addonId!.startsWith('discovery:');
  String? get album => albumTitle;
  String? get image => albumCover;

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? albumTitle,
    String? albumCover,
    String? albumId,
    String? artistId,
    int? duration,
    AudioQuality? audioQuality,
    Map<String, dynamic>? rawData,
    String? addonId,
    String? addonTrackId,
    String? streamURL,
    String? isrc,
    String? infoText,
    bool? isPodcast,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      albumTitle: albumTitle ?? this.albumTitle,
      albumCover: albumCover ?? this.albumCover,
      albumId: albumId ?? this.albumId,
      artistId: artistId ?? this.artistId,
      duration: duration ?? this.duration,
      audioQuality: audioQuality ?? this.audioQuality,
      rawData: rawData ?? this.rawData,
      addonId: addonId ?? this.addonId,
      addonTrackId: addonTrackId ?? this.addonTrackId,
      streamURL: streamURL ?? this.streamURL,
      isrc: isrc ?? this.isrc,
      infoText: infoText ?? this.infoText,
      isPodcast: isPodcast ?? this.isPodcast,
    );
  }
}

class AudioQuality {
  final bool isHiRes;
  final int? maximumBitDepth;
  final double? maximumSamplingRate;

  AudioQuality({
    this.isHiRes = false,
    this.maximumBitDepth,
    this.maximumSamplingRate,
  });

  factory AudioQuality.fromJson(Map<String, dynamic> json) {
    return AudioQuality(
      isHiRes: json['isHiRes'] ?? false,
      maximumBitDepth: json['maximumBitDepth'],
      maximumSamplingRate: json['maximumSamplingRate']?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'isHiRes': isHiRes,
        'maximumBitDepth': maximumBitDepth,
        'maximumSamplingRate': maximumSamplingRate,
      };

  String get displayText =>
      isHiRes && maximumBitDepth != null && maximumSamplingRate != null
          ? '${maximumBitDepth}bit / ${maximumSamplingRate}kHz'
          : '';
}

/// Album model
class Album {
  final String id;
  final String title;
  final String artist;
  final String? cover;
  final int? trackCount;

  Album({
    required this.id,
    required this.title,
    required this.artist,
    this.cover,
    this.trackCount,
  });

  factory Album.fromJson(Map<String, dynamic> json) {
    return Album(
      id: json['id']?.toString() ?? '',
      title: json['title'] ?? 'Unknown Album',
      artist: json['artist'] ?? json['artistName'] ?? 'Unknown Artist',
      cover: json['cover'] ?? json['image'],
      trackCount: json['trackCount'] ?? json['numberOfTracks'],
    );
  }
}

/// Library (Collection) model
class MusicLibrary {
  final String id;
  final String name;
  final int? trackCount;

  MusicLibrary({
    required this.id,
    required this.name,
    this.trackCount,
  });

  factory MusicLibrary.fromJson(Map<String, dynamic> json) {
    return MusicLibrary(
      id: json['id']?.toString() ?? '',
      name: json['name'] ?? 'Unnamed Library',
      trackCount: json['trackCount'],
    );
  }
}

/// Search results model
class SearchResults {
  final List<Track> tracks;
  final List<Album> albums;
  final Pagination? pagination;

  SearchResults({
    this.tracks = const [],
    this.albums = const [],
    this.pagination,
  });

  factory SearchResults.fromJson(Map<String, dynamic> json) {
    return SearchResults(
      tracks: (json['tracks'] as List<dynamic>?)
              ?.map((t) => Track.fromJson(t))
              .toList() ??
          [],
      albums: (json['albums'] as List<dynamic>?)
              ?.map((a) => Album.fromJson(a))
              .toList() ??
          [],
      pagination: json['pagination'] != null
          ? Pagination.fromJson(json['pagination'])
          : null,
    );
  }

  bool get isEmpty => tracks.isEmpty && albums.isEmpty;
}

/// Pagination model
class Pagination {
  final int page;
  final int limit;
  final int total;
  final bool hasMore;

  Pagination({
    required this.page,
    required this.limit,
    required this.total,
    required this.hasMore,
  });

  factory Pagination.fromJson(Map<String, dynamic> json) {
    return Pagination(
      page: json['page'] ?? 1,
      limit: json['limit'] ?? 20,
      total: json['total'] ?? 0,
      hasMore: json['hasMore'] ?? false,
    );
  }
}

/// User model
class User {
  final int id; // Changed to int per spec
  final String email;
  final String? username;
  final String? token; // Client-side logic only

  User({
    required this.id,
    required this.email,
    this.username,
    this.token,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    // Handle id safely
    int parsedId = 0;
    if (json['id'] is int) {
      parsedId = json['id'];
    } else if (json['id'] is String) {
      parsedId = int.tryParse(json['id']) ?? 0;
    }

    return User(
      id: parsedId,
      email: json['email'] ?? '',
      username: json['username'],
      token: json['token'],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'username': username,
        'token': token,
      };
}

/// YouTube playlist item model
class YouTubePlaylistItem {
  final String videoId;
  final String title;
  final String channel;

  YouTubePlaylistItem({
    required this.videoId,
    required this.title,
    required this.channel,
  });
}

/// Word-level timing inside a [LyricLine] (for karaoke / word-synced lyrics).
class LyricWord {
  final Duration start;
  final Duration? end;
  final String text;

  const LyricWord({
    required this.start,
    this.end,
    required this.text,
  });
}

/// Lyrics line model
class LyricLine {
  final Duration timestamp;
  final Duration? endTimestamp;
  final String text;
  final List<LyricWord> words;

  LyricLine({
    required this.timestamp,
    this.endTimestamp,
    required this.text,
    this.words = const [],
  });

  bool get hasWordSync => words.isNotEmpty;
}
