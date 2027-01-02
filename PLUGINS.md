# BeatBoss Plugin Development Guide

BeatBoss **Plugins** let developers add new music sources, stream resolvers, catalogs, lyrics providers, and cloud libraries that run **on the user's device** inside a sandboxed runtime (QuickJS on Android/Windows/Linux, JavaScriptCore on iOS/macOS), with no external backend server required.

> [!WARNING]
> **Security Notice:** Plugins run third-party code on your device. BeatBoss sandboxes plugins without filesystem access, but plugins can still make network requests (`beatboss.http`) and store data in their own scoped storage (`beatboss.storage`). Users are warned on install to only run plugins they have verified and trust.

---

## 1. Distribution Formats

You can distribute a BeatBoss plugin in three ways:

### A. Plugin Bundle (`.bbplugin` or `.zip`) (Recommended)
A standard ZIP archive containing `manifest.json` and your entry script (`index.js`, or whatever `main` specifies in `manifest.json`):

```text
my-plugin.bbplugin (or .zip)
├── manifest.json
└── index.js
```

### B. Single File (`.js`)
A single `.js` file with a `//@manifest {...}` comment on its first line (or `/* @manifest {...} */`):

```js
//@manifest {"id":"com.example.demo","name":"Demo Plugin","version":"1.0.0","resources":["search","stream"]}

module.exports = {
  async search(query, settings) {
    return { tracks: [] };
  },
  async getStream(trackId, settings) {
    return { url: "https://cdn.example.com/audio.mp3" };
  }
};
```

### C. Plugin Repository (`plugins.json`)
Host a `plugins.json` file (for example on GitHub) so users can paste one Repo URL in **Addons → + → Plugin (Repo or File)** and browse/install all your plugins:

```json
{
  "name": "My BeatBoss Plugin Repo",
  "plugins": [
    {
      "id": "org.archive.openmusic",
      "name": "Internet Archive Music",
      "version": "1.0.0",
      "description": "Open-source & Creative Commons audio from archive.org",
      "icon": "archive-music/icon.png",
      "resources": ["search", "stream", "catalog"],
      "manifestUrl": "archive-music/manifest.json",
      "scriptUrl": "archive-music/index.js"
    }
  ]
}
```

- Relative URLs (`icon`, `manifestUrl`, `scriptUrl`, `bundleUrl`) are automatically resolved against the `plugins.json` URL.
- If `bundleUrl` is provided (pointing to a `.zip` or `.bbplugin`), BeatBoss downloads and extracts it directly.

---

## 2. `manifest.json` Reference

```json
{
  "id": "com.example.myplugin",
  "name": "My Music Plugin",
  "version": "1.0.0",
  "description": "Streams audio from Example Music.",
  "icon": "https://example.com/icon.png",
  "main": "index.js",
  "contentType": "music",
  "types": ["track", "album", "artist", "playlist"],
  "resources": ["search", "stream", "catalog", "lyrics", "library"],
  "settings": [
    {
      "key": "quality",
      "type": "select",
      "label": "Audio Quality",
      "default": "high",
      "options": [
        { "value": "standard", "label": "Standard (AAC)" },
        { "value": "high", "label": "Lossless (FLAC)" }
      ]
    },
    {
      "key": "sessionCookie",
      "type": "text",
      "label": "Session Cookie / Token",
      "help": "Paste your session cookie or auth token if required."
    }
  ]
}
```

| Field | Required | Description |
| :--- | :--- | :--- |
| `id` | Yes | Unique reverse-domain ID (e.g. `com.author.service`). |
| `name` | Yes | Display name shown in BeatBoss Addons & Search. |
| `version` | Yes | SemVer string (e.g. `1.0.0`). |
| `description` | No | Short summary shown in repo & addon cards. |
| `icon` | No | Square icon URL. |
| `main` | No | Entry script filename inside `.zip`/`.bbplugin` (defaults to `index.js`). |
| `contentType` | No | `music` (default), `audiobook`, or `podcast`. |
| `types` | No | Supported types: `track`, `album`, `artist`, `playlist`, `podcast`. |
| `resources` | Yes | Capabilities: `search`, `stream`, `catalog`, `lyrics`, `library`. |
| `settings` | No | User-configurable fields (`text`, `toggle`, `select`, `number`) rendered in Addon Settings and passed to every plugin function. |

---

## 3. Plugin Exports & Return Schemas

Export an object on `module.exports` (or define top-level functions). All methods may be `async` and receive the current settings object as their final argument.

### `search(query, settings)` *(resource: `search`)*
Returns `{ tracks, albums, artists, playlists }` (each array is optional):

```js
async search(query, settings) {
  return {
    tracks: [
      {
        id: "track_123",
        title: "Song Title",
        artist: "Artist Name",
        album: "Album Title",
        duration: 215, // seconds
        artworkURL: "https://example.com/cover.jpg",
        isrc: "USRC17607839", // optional
        hiRes: false
      }
    ],
    albums: [
      { id: "alb_1", title: "Album", artist: "Artist", coverUrl: "https://..." }
    ],
    artists: [
      { id: "art_1", name: "Artist", imageUrl: "https://..." }
    ],
    playlists: [
      { id: "pl_1", title: "Playlist", coverUrl: "https://..." }
    ]
  };
}
```

### `getStream(trackId, settings)` *(resource: `stream`)*
Returns a stream object (or a plain URL string):

```js
async getStream(trackId, settings) {
  return {
    url: "https://cdn.example.com/audio.flac",
    format: "flac",          // mp3, flac, aac, m4a, opus, dash, hls
    quality: "Lossless",     // shown in player badge
    codec: "flac",           // optional
    container: "flac",       // optional
    manifest: "none",        // "none" | "dash" | "hls"
    sampleRate: 44100,       // optional
    bitDepth: 16,            // optional
    headers: {               // optional HTTP headers forwarded to mpv & stream cache
      "Referer": "https://example.com/",
      "Authorization": "Bearer ..."
    },
    decryptionKey: "00112233445566778899aabbccddeeff" // optional hex key (CENC/ClearKey)
  };
}
```

> [!NOTE]
> **Encrypted / DRM Streams:** BeatBoss passes `decryptionKey` to `mpv_audio_kit` via per-track `demuxerLavfOptions: { decryption_key: ... }` (FFmpeg CENC / ClearKey decryption). Standard `libmpv` / FFmpeg does **not** include a Widevine L1/L3 CDM, so services using Widevine hardware/L3 DRM cannot be decrypted directly unless a ClearKey / non-DRM stream endpoint is available.

### Catalog Methods *(resource: `catalog`)*
- `getAlbum(albumId, settings)` → `{ id, title, artist, coverUrl, tracks: [...] }`
- `getArtist(artistId, settings)` → `{ id, name, imageUrl, topTracks: [...], albums: [...] }`
- `getPlaylist(playlistId, settings)` → `{ id, title, coverUrl, tracks: [...] }`

### `getLyrics(info, settings)` *(resource: `lyrics`)*
`info` is `{ artist, title, album, duration, trackId }`. Return an LRC string (or `{ lrc: "..." }`), or `null` if unavailable.

### `getTrackArtwork(trackId, settings)`
Return a cover image URL string (or `{ url: "..." }`), or `null`.

### Cloud Library Methods *(resource: `library`)*
- `getLibraries(settings)` → `[{ id, name, trackCount }]`
- `getLibraryTracks(libraryId, limit, settings)` → `[Track, ...]`
- `createLibrary(name, settings)` → `boolean`
- `updateLibrary(libraryId, name, settings)` → `boolean`
- `deleteLibrary(libraryId, settings)` → `boolean`
- `addTrackToLibrary(libraryId, track, settings)` → `boolean`
- `addTracksToLibrary(libraryId, tracks, settings)` → `boolean`
- `removeTrackFromLibrary(libraryId, trackId, settings)` → `boolean`

---

## 4. Host Bridge API (`beatboss`)

BeatBoss injects a global `beatboss` object into every plugin's sandbox:

### `beatboss.http`
All requests run through BeatBoss's native `Dio` HTTP client (no browser CORS restrictions on native platforms):

```js
// GET request
const res = await beatboss.http.get("https://api.example.com/v1/search", {
  "Authorization": "Bearer " + token
});
// res = { ok: boolean, status: number, headers: {...}, body: string }

// POST request
const postRes = await beatboss.http.post(
  "https://api.example.com/v1/token",
  JSON.stringify({ grant_type: "client_credentials" }),
  { "Content-Type": "application/json" }
);

// Generic request (supports responseType: "bytes" -> base64 body)
const raw = await beatboss.http.request({
  method: "GET",
  url: "https://example.com/data.bin",
  headers: { "User-Agent": "CustomAgent/1.0" },
  responseType: "bytes",
  followRedirects: true
});
```

### `beatboss.storage`
Persistent key-value store backed by Hive and **strictly scoped to your plugin ID** (`<pluginId>::<key>`). Uninstalling the plugin clears its storage automatically.

```js
await beatboss.storage.set("access_token", token);
const saved = await beatboss.storage.get("access_token"); // string | null
await beatboss.storage.remove("access_token");
await beatboss.storage.clear();
```

### `beatboss.settings`
Read the user's configured values from `manifest.json` `settings`:

```js
const settings = await beatboss.settings.getAll();
```

### `beatboss.crypto` & `beatboss.platform`
Synchronous cryptographic, compression, and platform helpers implemented natively in Dart:

```js
const hexSha256 = beatboss.crypto.sha256("hello");
const hexSha1 = beatboss.crypto.sha1("hello");
const hexMd5 = beatboss.crypto.md5("hello");
const hmacHex = beatboss.crypto.hmacSha256("secret", "message");
const hmacSha1Hex = beatboss.crypto.hmacSha1("secret", "message");
const hmacB64 = beatboss.crypto.hmacSha256Base64("secret", "message");
const b64 = beatboss.crypto.base64Encode("user:pass");
const decoded = beatboss.crypto.base64Decode(b64);
const gzB64 = beatboss.crypto.gzipCompress(JSON.stringify(data));
const rawJson = beatboss.crypto.gzipDecompress(gzB64);
const randHex = beatboss.crypto.randomBytes(16);

// Platform info:
// beatboss.platform = { os: "android"|"windows"|"linux"|"macos"|"ios", isMobile: bool, isDesktop: bool }
```

### `beatboss.log(...)`
Writes `[JSPlugin:<id>] ...` to BeatBoss diagnostics/console.

---

## 5. Authentication, WebView Cookie Capture & Storage

Many streaming APIs require user cookies, CSRF tokens, or OAuth tokens. Here is how authentication & cookie/token persistence work in BeatBoss:

### How BeatBoss Handles WebView Cookie Capture
For built-in integrations that require browser sign-in (such as YouTube Music and Discord Gateway RPC), BeatBoss uses an in-app WebView (`webview_flutter` on mobile/macOS, `webview_flutter_windows` on Windows) to let the user sign in directly on the provider's login page. For plugin login URLs, BeatBoss reads the full platform WebView cookie store for the page — including `HttpOnly` session cookies that `document.cookie` cannot see — filters expired/domain/path cookies, and saves the resulting `Cookie` header (`name=value; ...`) to the plugin setting. If the cookie store is unavailable or empty it falls back to `document.cookie`, and a manual paste action is always available.

> [!NOTE]
> Plugins can open an interactive in-app WebView directly from **Addon Settings** by declaring a `webview` setting field in `manifest.json`. This works for both **provider login / cookie capture** and **custom HTML/CSS/JS configuration UIs**.

### Opening a WebView from Plugin Settings (`type: "webview"`)

#### Option A: Login URL + Automatic Cookie Capture
Declare a `webview` field with `url` (and optional `matchUrl` to auto-close & capture cookies once login redirects):

```json
{
  "key": "sessionCookie",
  "type": "webview",
  "label": "Account Sign-In",
  "buttonLabel": "Sign In",
  "url": "https://accounts.example.com/login",
  "matchUrl": "https://app.example.com",
  "help": "Sign in to capture your session cookies."
}
```

When the user reaches `matchUrl` (or taps **Done**), BeatBoss reads the full WebView cookie store for that URL (`WebViewCookieManager.getCookies` on Android/iOS/macOS, `WebviewController.getCookies` on Windows), filters out expired and non-matching domain/path cookies, and saves the resulting `name=value; ...` header to `settings.sessionCookie`. `matchUrl` compares scheme, host, port, and path (never query parameters), so a login URL containing `continue=https://music.youtube.com/` does not trigger early capture. If the cookie store returns nothing, BeatBoss falls back to `document.cookie`. Users can also tap the paste button in the WebView app bar (or use the paste field on Linux, where no embedded WebView is available) to enter a cookie header manually.

#### Option B: Custom Plugin Config UI (`html` or `getSettingsHtml`)
Plugins can render their own HTML/CSS/JS interface inside the WebView, either via `html` in `manifest.json` or dynamically by exporting `getSettingsHtml(fieldKey, settings)` in `index.js`.

BeatBoss injects `window.beatbossWebView` into the page:
- `window.beatbossWebView.initialValue`: the currently saved setting value
- `window.beatbossWebView.save(value)`: saves a string or JSON-serializable object to `settings[field.key]` and closes the WebView
- `window.beatbossWebView.close()`: closes without saving
- `window.beatbossWebView.openExternal(url)`: opens an `http`/`https` URL in the user's system browser (e.g. Chrome for Google OAuth)

```js
// In index.js
async getSettingsHtml(fieldKey, settings) {
  return `
    <html>
      <body style="background:#121318;color:#fff;font-family:sans-serif;padding:24px;">
        <h3>Configure Plugin</h3>
        <input id="tok" placeholder="Paste API token" style="width:100%;padding:10px;" />
        <button onclick="beatbossWebView.save(document.getElementById('tok').value)">Save</button>
      </body>
    </html>
  `;
}
```

### Using Captured Cookies & `beatboss.storage`
Read the captured cookie/config from `settings` and cache derived short-lived tokens in `beatboss.storage`:

```js
async function getAccessToken(settings) {
  const cachedRaw = await beatboss.storage.get("session_cache");
  if (cachedRaw) {
    const cached = JSON.parse(cachedRaw);
    if (cached.token && Date.now() < cached.expiresAt - 30000) {
      return cached.token;
    }
  }

  const cookie = (settings && settings.sessionCookie || "").trim();
  if (!cookie) throw new Error("Set your session cookie in Addon Settings");

  const res = await beatboss.http.get("https://example.com/api/token", {
    "Cookie": cookie
  });
  const data = JSON.parse(res.body);
  await beatboss.storage.set("session_cache", JSON.stringify({
    token: data.accessToken,
    expiresAt: Date.now() + (data.expiresIn || 3600) * 1000
  }));
  return data.accessToken;
}
```

2. **Direct HTTP Login / OAuth Token Exchange (`beatboss.http` + `beatboss.crypto` + `beatboss.storage`):**
   - For services with username/password login, API key + secret signing, or OAuth refresh tokens, declare credentials in `manifest.json` `settings`, sign requests with `beatboss.crypto.hmacSha256` / `sha256` / `base64Encode`, read `Set-Cookie` from `res.headers["set-cookie"]`, and persist the active session in `beatboss.storage`.

---

## 6. Testing Your Plugin

1. Package `manifest.json` and `index.js` at the root of a `.zip` (or `.bbplugin`) file, or use a single `.js` file with `//@manifest {...}`.
2. Open BeatBoss → **Addons** → **`+`** → **Plugin (Repo or File)** → **From File**.
3. Accept the third-party plugin trust prompt.
4. Select your plugin as the active search source in BeatBoss Search and test search, playback, and catalog browsing.

See [TheVolecitor/internet-archive-plugin-beatboss](https://github.com/TheVolecitor/internet-archive-plugin-beatboss) for a complete working example using the public Internet Archive (`archive.org`) API. You can test it directly in BeatBoss using:

```text
https://raw.githubusercontent.com/TheVolecitor/internet-archive-plugin-beatboss/main/plugins.json
```

