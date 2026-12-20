# Addon Development Guide

This guide explains how to develop addons for the application. Addons are external HTTP servers that follow the BeatBoss and Eclipse Music spec that allow developers to extend the application's capabilities by providing search results, metadata, lyrics, and library sync.

---

## 1. Manifest Configuration

Every addon must provide a `manifest.json` at its base URL.

```json
{
  "id": "com.example.addon",
  "name": "Example Music Provider",
  "version": "1.0.0",
  "description": "Provides access to example music streams.",
  "author": "Developer Name",
  "icon": "https://example.com/logo.png",
  "contentType": "music",
  "types": ["track", "album", "artist", "playlist", "podcast"],
  "resources": ["search", "stream", "catalog", "lyrics", "library", "resolve", "isrc", "notifications"]
}
```

### Manifest Fields

| Field | Type | Description |
| :--- | :--- | :--- |
| `id` | String | Unique identifier (e.g., reverse domain notation). |
| `name` | String | Display name of the addon. |
| `version` | String | SemVer version string. |
| `description`| String | (Optional) Short description of the addon. |
| `icon` | String | (Optional) URL to a square icon image. |
| `contentType`| String | `music`, `audiobook`, or `podcast`. Defaults to `music`. |
| `types` | Array | (Optional) Supported types: `track`, `album`, `artist`, `playlist`, `podcast`. |
| `resources` | Array | (Optional) Capabilities: `search`, `stream`, `catalog`, `lyrics`, `library`, `resolve`, `notifications`, `isrc` (or `resolve-isrc`). |

> [!NOTE]
> `types` and `resources` are optional. An addon only needs to implement what it provides. For example, a "stream-only" addon does not need to provide lyrics or catalog data; the application will automatically use other installed addons or built-in services (like the default lyrics provider) as fallbacks.

---

## 2. Search API

**Endpoint**: `GET /search`

**Query Parameters**:
- `q`: The search query string.
- `limit`: (Optional) Maximum number of results to return.

**Response Format**:
The response should contain arrays for the requested types.

```json
{
  "tracks": [
    {
      "id": "track_101",
      "title": "Starlight Harmony",
      "artist": "Echo Voyager",
      "album": "Celestial Echoes",
      "duration": 240,
      "artworkURL": "https://example.com/images/star.jpg",
      "streamURL": "https://example.com/streams/audio_file.mp3",
      "format": "mp3"
    }
  ],
  "albums": [
    {
      "id": "album_201",
      "name": "The Plan",
      "image": "https://example.com/images/plan_cover.jpg",
      "year": "2018"
    },
    {
      "id": "album_202",
      "name": "Retrograde Reality",
      "image": "https://example.com/images/retro_cover.jpg",
      "year": "1993"
    }
  ],
  "artists": [
    {
      "id": "artist_301",
      "name": "The Sound Architects",
      "image": "https://example.com/images/architects.jpg"
    },
    {
      "id": "artist_302",
      "name": "Digital Dreamers",
      "image": "https://example.com/images/dreamers.jpg"
    }
  ],
  "playlists": [],
  "podcasts": [
    {
      "id": "podcast_401",
      "name": "Tech Talk Weekly",
      "image": "https://example.com/images/podcast.jpg",
      "isPodcast": true
    }
  ]
}
```

### Track Object Fields
- `id`: Unique track ID within the addon.
- `title`: Track title.
- `artist`: Artist name.
- `album`: (Optional) Album title.
- `duration`: (Optional) Duration in seconds.
- `artworkURL`: (Optional) URL to cover art. (Aliases: `image`, `cover`, `albumCover`).
- `streamURL`: (Optional) Direct playable URL. If provided, the app skips the `/stream/:id` call.
- `format`: (Optional) `mp3`, `flac`, `aac`, etc.
- `isrc`: (Optional) Track ISRC code.
- `isPodcast`: (Optional, Boolean; alias: `is_podcast`) Set to `true` to mark a track/episode as a podcast so the player shows podcast skip forward/back controls instead of next/previous track buttons. Tracks returned inside `podcasts` playlists or from a `contentType: "podcast"` addon are also treated as podcasts automatically.
- `infoText`: (Optional) A short string displayed as a small pill badge next to the item in search results (e.g., "FLAC", "Explicit"). *Note: This field is also supported on `albums`, `artists`, `playlists`, and `podcasts` objects.*

> [!TIP]
> Podcast playlists can be returned either in a separate `"podcasts"` array (shown in its own Podcasts section) or inside `"playlists"` with `"isPodcast": true`.

---

## 3. Track Resolution API (`resolve-isrc` & `resolve`)

Used by BeatBoss for autoplay, recommendations, and imported playlists when resolving tracks onto your addon.

### Resolve by ISRC (`resolve-isrc` / `isrc`)

When `resources` includes `"resolve-isrc"` (or `"isrc"`) and the user's **Primary resolving method** is set to **ISRC**, BeatBoss calls this endpoint first:

**Endpoint**: `GET /resolve-isrc?isrc={ISRC}`

**Response Format**:
You can return a full track object (recommended, same fields as Search tracks), wrap it in `"track"` / `"tracks"`, or return just `{"id": "..."}` / `{"trackId": "..."}`:
```json
{
  "id": "track_101",
  "title": "Starlight Harmony",
  "artist": "Echo Voyager",
  "album": "Celestial Echoes",
  "duration": 240,
  "isrc": "USUG11904206",
  "artworkURL": "https://example.com/images/star.jpg",
  "streamURL": "https://example.com/streams/audio_file.mp3"
}
```

### Resolve by Metadata (`resolve`)

When `resources` includes `"resolve"`, BeatBoss can ask the addon to match a track directly by metadata:

**Endpoint**: `GET /resolve`

**Query Parameters**:
- `title`: Track title.
- `artist`: Artist name.
- `isrc`: (Optional) ISRC when available and ISRC resolving is enabled.
- `durationMs`: (Optional) Track duration in milliseconds.

**Response Format**:
```json
{
  "item": {
    "id": "track_101",
    "title": "Starlight Harmony",
    "artist": "Echo Voyager",
    "duration": 240,
    "artworkURL": "https://example.com/images/star.jpg"
  }
}
```
Return `{"item": null}` if no match exists. If neither `/resolve-isrc` nor `/resolve` is implemented (or the user selects **Title + Artist**), BeatBoss falls back to `GET /search`.

---

## 4. Stream API

If a track does not provide a `streamURL` in the search results, the app will call this endpoint to resolve a playable link.

**Endpoint**: `GET /stream/:id`

**Response Format**:
```json
{
  "url": "https://server.com/stream.mp3",
  "format": "mp3",
  "quality": "320kbps",
  "expiresAt": 1672531200,
  "headers": {
    "Referer": "https://server.com/",
    "Authorization": "Bearer example_token"
  },
  "decryptionKey": "optional_hex_key"
}
```

### Optional Stream Fields
- `headers`: (Optional, Object) Custom HTTP request headers (`Map<String, String>`) sent when opening and caching the stream.
  - Header values have CR, LF, `,`, and NUL characters stripped for `libmpv` compatibility.
- `decryptionKey`: (Optional, String; alias: `decryption_key`) Passed to the demuxer as `demuxerLavfOptions: { "decryption_key": ... }` for encrypted streams.

---

## 5. Catalog API

Provides detailed metadata for specific entities, as well as general catalog browsing.

- `GET /catalog` (Returns a generic browse/home page. The response format is identical to the `/search` endpoint, providing curated tracks, albums, artists, or playlists).
- `GET /album/:id`
- `GET /artist/:id`
- `GET /playlist/:id`

### Example: Album Response
```json
{
  "id": "album_456",
  "title": "Greatest Hits",
  "artist": "Famous Artist",
  "artworkURL": "https://example.com/album.jpg",
  "tracks": [
    { "id": "t1", "title": "Song 1", "artist": "Famous Artist" },
    { "id": "t2", "title": "Song 2", "artist": "Famous Artist" }
  ]
}
```

---

## 6. Lyrics API

**Endpoint**: `GET /lyrics`

**Query Parameters**:
- `artist`: Artist name.
- `title`: Track title.

**Response**:
Can be a plain text string (LRC format recommended) or a JSON object:
```json
{
  "lyrics": "[00:10.00] Line 1\n[00:15.00] Line 2..."
}
```

---

## 7. Library Sync API (BeatBoss Specific)

Enables cross-device synchronization of user libraries.

### Endpoints

| Method | Path | Description |
| :--- | :--- | :--- |
| `GET` | `/libraries` | Returns a list of user libraries. |
| `POST` | `/libraries` | Create a new library. Payload: `{"name": "..."}`. |
| `GET` | `/libraries/:id` | Returns a list of tracks in the library. |
| `POST` | `/libraries/:id/sync` | Batch add tracks. Payload: `{"tracks": [...]}`. |
| `POST` | `/libraries/:id/remove`| Remove a track. Payload: `{"trackId": "..."}`. |
| `POST` | `/libraries/:id/update`| Rename a library. Payload: `{"name": "..."}`. |
| `DELETE`| `/libraries/:id` | Delete a library. |

### Reserved Library IDs
- **ID `1`**: Reserved for the **Favourites** system. It cannot be renamed or deleted. The app automatically syncs liked songs to this library if an addon with `library` resource is installed.

---

## 8. Notifications API (`notifications`)

When `resources` includes `"notifications"`, your addon can attach a `"notice"` object to **any** JSON response (`manifest.json`, `/search`, `/stream/:id`, `/resolve`, `/resolve-isrc`, `/catalog`, etc.) to show a toast/notification in BeatBoss.

```json
{
  "notice": {
    "id": "mirror-notice-1",
    "title": "Stream Notice",
    "message": "Using fallback mirror for lossless streams.",
    "level": "warning",
    "duration": 6,
    "progress": 0.5
  }
}
```

### Notice Fields

| Field | Type | Description |
| :--- | :--- | :--- |
| `message` | String | Notification text (required, single-line, max 120 characters). |
| `title` | String | (Optional) Short heading (single-line, max 40 characters). |
| `level` | String | (Optional) `"info"` (default), `"success"`, `"warning"`, or `"error"`. |
| `duration` | Number | (Optional) Display duration in seconds, clamped to `2..10`. Defaults to `6` for `warning`/`error` and `4` for `info`/`success`. |
| `progress` | Number | (Optional) Progress value from `0.0` to `1.0`. |
| `id` | String | (Optional) In `manifest.json`, BeatBoss tracks seen IDs so the same notice is only shown once. On other endpoints, identical messages are deduplicated for 60 seconds. |

---

## 9. Implementation Notes

- **CORS**: Ensure your server supports Cross-Origin Resource Sharing if the addon is accessed from a web-based version of the app.
- **Errors**: Return appropriate HTTP status codes (404 for not found, 500 for server errors).
- **Security**: The app currently does not send authentication headers to addons. If your addon requires auth, consider using a token in the Base URL (e.g., `https://addon.com/token/manifest.json`).

