import '../models/models.dart';
import 'discovery_models.dart';

abstract class DiscoveryProvider {
  DiscoveryProviderId get id;

  Future<DiscoveryFeed> fetchFeed({
    String? moodId,
    String country = 'US',
  });

  Future<List<Track>> fetchPlaylistTracks(
    DiscoveryPlaylist playlist, {
    String country = 'US',
  });
}

/// Shared curated mood presets used across storefronts when a storefront does
/// not supply dynamic mood chips of its own.
const List<DiscoveryMood> kDefaultDiscoveryMoods = [
  DiscoveryMood(id: 'chill', title: 'Chill', query: 'chill lo-fi ambient', genreId: 116),
  DiscoveryMood(id: 'focus', title: 'Focus', query: 'deep focus instrumental', genreId: 98),
  DiscoveryMood(id: 'workout', title: 'Workout', query: 'workout gym energy', genreId: 113),
  DiscoveryMood(id: 'party', title: 'Party', query: 'party dance hits', genreId: 113),
  DiscoveryMood(id: 'sad', title: 'Melancholy', query: 'sad acoustic indie', genreId: 85),
  DiscoveryMood(id: 'sleep', title: 'Sleep', query: 'sleep peaceful piano', genreId: 98),
  DiscoveryMood(id: 'feelgood', title: 'Feel Good', query: 'feel good happy pop', genreId: 132),
  DiscoveryMood(id: 'hiphop', title: 'Hip-Hop', query: 'hip hop rap', genreId: 116),
];

