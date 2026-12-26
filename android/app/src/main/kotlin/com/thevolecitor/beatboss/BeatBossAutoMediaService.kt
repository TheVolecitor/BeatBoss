package com.thevolecitor.beatboss

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaDescriptionCompat
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.media.MediaBrowserServiceCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Exposes BeatBoss as a browsable media source to Android Auto via
 * [MediaBrowserServiceCompat]. Library/queue snapshots are persisted in
 * SharedPreferences by Flutter so browsing works even on a cold start, while
 * playback commands are forwarded to Flutter over [BeatBossAutoBridge].
 */
class BeatBossAutoMediaService : MediaBrowserServiceCompat() {

    private lateinit var mediaSession: MediaSessionCompat

    override fun onCreate() {
        super.onCreate()
        activeInstance = this

        mediaSession = MediaSessionCompat(this, "BeatBossAuto").apply {
            setCallback(AutoSessionCallback())
            // Keep inactive so mpv_audio_kit's Media3 MediaSessionService remains
            // the primary lockscreen/notification session without duplicate cards.
            isActive = false
        }
        sessionToken = mediaSession.sessionToken
        updateSessionFromPrefs()
    }

    override fun onDestroy() {
        if (activeInstance === this) {
            activeInstance = null
        }
        mediaSession.release()
        super.onDestroy()
    }

    override fun onGetRoot(
        clientPackageName: String,
        clientUid: Int,
        rootHints: Bundle?,
    ): BrowserRoot {
        val extras = Bundle().apply {
            putBoolean("android.media.browse.CONTENT_STYLE_SUPPORTED", true)
            putInt("android.media.browse.CONTENT_STYLE_BROWSABLE_HINT", 1)
            putInt("android.media.browse.CONTENT_STYLE_PLAYABLE_HINT", 1)
        }
        return BrowserRoot(ROOT_ID, extras)
    }

    override fun onLoadChildren(
        parentId: String,
        result: Result<MutableList<MediaBrowserCompat.MediaItem>>,
    ) {
        val items = mutableListOf<MediaBrowserCompat.MediaItem>()
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        when {
            parentId == ROOT_ID -> {
                val queueCount = jsonArrayLen(prefs.getString(KEY_QUEUE, null))
                val favCount = jsonArrayLen(prefs.getString(KEY_FAVOURITES, null))
                val playlistCount = jsonArrayLen(prefs.getString(KEY_PLAYLISTS, null))
                val dlCount = jsonArrayLen(prefs.getString(KEY_DOWNLOADS, null))

                items.add(browsableItem(QUEUE_ID, "Current Queue", "$queueCount tracks"))
                items.add(browsableItem(FAVOURITES_ID, "Favourites", "$favCount tracks"))
                items.add(browsableItem(PLAYLISTS_ID, "Playlists", "$playlistCount playlists"))
                items.add(browsableItem(DOWNLOADS_ID, "Downloads", "$dlCount tracks"))
            }
            parentId == QUEUE_ID -> {
                loadOrderedQueueItems(
                    prefs.getString(KEY_QUEUE, null),
                    prefs.getInt(KEY_QUEUE_INDEX, -1),
                    items,
                )
            }
            parentId == FAVOURITES_ID -> {
                loadTrackItems(prefs.getString(KEY_FAVOURITES, null), "fav", items)
            }
            parentId == DOWNLOADS_ID -> {
                loadTrackItems(prefs.getString(KEY_DOWNLOADS, null), "dl", items)
            }
            parentId == PLAYLISTS_ID -> {
                val raw = prefs.getString(KEY_PLAYLISTS, null)
                if (!raw.isNullOrEmpty()) {
                    try {
                        val arr = JSONArray(raw)
                        for (i in 0 until arr.length()) {
                            val obj = arr.optJSONObject(i) ?: continue
                            val id = obj.optString("id")
                            val name = obj.optString("name", "Playlist")
                            val tracks = obj.optJSONArray("tracks")
                            val count = tracks?.length() ?: 0
                            if (id.isNotEmpty()) {
                                items.add(
                                    browsableItem(
                                        "$PLAYLIST_PREFIX$id",
                                        name,
                                        "$count tracks",
                                    ),
                                )
                            }
                        }
                    } catch (_: Exception) {
                    }
                }
            }
            parentId.startsWith(PLAYLIST_PREFIX) -> {
                val targetId = parentId.removePrefix(PLAYLIST_PREFIX)
                val raw = prefs.getString(KEY_PLAYLISTS, null)
                if (!raw.isNullOrEmpty()) {
                    try {
                        val arr = JSONArray(raw)
                        for (i in 0 until arr.length()) {
                            val obj = arr.optJSONObject(i) ?: continue
                            if (obj.optString("id") == targetId) {
                                val tracks = obj.optJSONArray("tracks")
                                if (tracks != null) {
                                    loadTrackArray(tracks, "pltrack:$targetId", items)
                                }
                                break
                            }
                        }
                    } catch (_: Exception) {
                    }
                }
            }
        }

        result.sendResult(items)
    }

    private fun updateSessionFromPrefs() {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val title = prefs.getString(KEY_NOW_TITLE, null)
        val artist = prefs.getString(KEY_NOW_ARTIST, null)
        val album = prefs.getString(KEY_NOW_ALBUM, null)
        val artUrl = prefs.getString(KEY_NOW_ART, null)
        val isPlaying = prefs.getBoolean(KEY_NOW_PLAYING, false)
        val positionMs = prefs.getLong(KEY_NOW_POS_MS, 0L)
        val durationMs = prefs.getLong(KEY_NOW_DUR_MS, 0L)

        if (!title.isNullOrEmpty()) {
            val meta = MediaMetadataCompat.Builder()
                .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
                .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, artist ?: "")
                .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, album ?: "")
                .apply {
                    if (!artUrl.isNullOrEmpty()) {
                        putString(MediaMetadataCompat.METADATA_KEY_ALBUM_ART_URI, artUrl)
                    }
                    if (durationMs > 0L) {
                        putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durationMs)
                    }
                }
                .build()
            mediaSession.setMetadata(meta)
        }

        val state = if (isPlaying) {
            PlaybackStateCompat.STATE_PLAYING
        } else if (!title.isNullOrEmpty()) {
            PlaybackStateCompat.STATE_PAUSED
        } else {
            PlaybackStateCompat.STATE_NONE
        }

        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_SEEK_TO or
            PlaybackStateCompat.ACTION_SKIP_TO_QUEUE_ITEM or
            PlaybackStateCompat.ACTION_PLAY_FROM_MEDIA_ID or
            PlaybackStateCompat.ACTION_PLAY_FROM_SEARCH

        mediaSession.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(actions)
                .setActiveQueueItemId(prefs.getInt(KEY_QUEUE_INDEX, -1).toLong())
                .setState(state, positionMs, if (isPlaying) 1.0f else 0f)
                .build(),
        )
        syncSessionQueue(prefs)
    }

    private fun syncSessionQueue(prefs: android.content.SharedPreferences) {
        val raw = prefs.getString(KEY_QUEUE, null)
        val curIdx = prefs.getInt(KEY_QUEUE_INDEX, -1)
        if (raw.isNullOrEmpty()) {
            mediaSession.setQueue(emptyList())
            mediaSession.setQueueTitle("Queue")
            return
        }
        try {
            val arr = JSONArray(raw)
            val queueItems = mutableListOf<MediaSessionCompat.QueueItem>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val title = obj.optString("title", "Unknown")
                val artist = obj.optString("artist", "")
                val art = obj.optString("art", "")
                val desc = MediaDescriptionCompat.Builder()
                    .setMediaId("queue:$i")
                    .setTitle(if (i == curIdx) "▶ $title" else title)
                    .setSubtitle(artist)
                    .apply {
                        if (art.startsWith("http://") || art.startsWith("https://")) {
                            setIconUri(Uri.parse(art))
                        }
                    }
                    .build()
                queueItems.add(MediaSessionCompat.QueueItem(desc, i.toLong()))
            }
            mediaSession.setQueue(queueItems)
            val nextIdx = curIdx + 1
            val upNextTitle = if (nextIdx in 0 until arr.length()) {
                val nextObj = arr.optJSONObject(nextIdx)
                val nextName = nextObj?.optString("title", "") ?: ""
                if (nextName.isNotEmpty()) "Up Next: $nextName" else "Queue"
            } else {
                "Queue"
            }
            mediaSession.setQueueTitle(upNextTitle)
        } catch (_: Exception) {
        }
    }

    private fun loadOrderedQueueItems(
        rawJson: String?,
        curIdx: Int,
        out: MutableList<MediaBrowserCompat.MediaItem>,
    ) {
        if (rawJson.isNullOrEmpty()) return
        try {
            val arr = JSONArray(rawJson)
            if (arr.length() == 0) return

            fun addEntry(i: Int, labelPrefix: String?, subPrefix: String?) {
                val obj = arr.optJSONObject(i) ?: return
                val title = obj.optString("title", "Unknown")
                val artist = obj.optString("artist", "")
                val art = obj.optString("art", "")
                val displayTitle = if (labelPrefix != null) "$labelPrefix $title" else title
                val displaySub = if (subPrefix != null && artist.isNotEmpty()) {
                    "$subPrefix · $artist"
                } else {
                    subPrefix ?: artist
                }
                val desc = MediaDescriptionCompat.Builder()
                    .setMediaId("queue:$i")
                    .setTitle(displayTitle)
                    .setSubtitle(displaySub)
                    .apply {
                        if (art.startsWith("http://") || art.startsWith("https://")) {
                            setIconUri(Uri.parse(art))
                        }
                    }
                    .build()
                out.add(
                    MediaBrowserCompat.MediaItem(
                        desc,
                        MediaBrowserCompat.MediaItem.FLAG_PLAYABLE,
                    ),
                )
            }

            if (curIdx in 0 until arr.length()) {
                // Pin Now Playing first, then Up Next, then previously played tracks.
                addEntry(curIdx, "▶", "Now Playing")
                for (i in (curIdx + 1) until arr.length()) {
                    addEntry(i, null, if (i == curIdx + 1) "Up Next" else null)
                }
                for (i in 0 until curIdx) {
                    addEntry(i, null, "Played")
                }
            } else {
                loadTrackArray(arr, "queue", out)
            }
        } catch (_: Exception) {
        }
    }

    private fun browsableItem(
        mediaId: String,
        title: String,
        subtitle: String,
    ): MediaBrowserCompat.MediaItem {
        val desc = MediaDescriptionCompat.Builder()
            .setMediaId(mediaId)
            .setTitle(title)
            .setSubtitle(subtitle)
            .build()
        return MediaBrowserCompat.MediaItem(desc, MediaBrowserCompat.MediaItem.FLAG_BROWSABLE)
    }

    private fun loadTrackItems(
        rawJson: String?,
        prefix: String,
        out: MutableList<MediaBrowserCompat.MediaItem>,
    ) {
        if (rawJson.isNullOrEmpty()) return
        try {
            loadTrackArray(JSONArray(rawJson), prefix, out)
        } catch (_: Exception) {
        }
    }

    private fun loadTrackArray(
        arr: JSONArray,
        prefix: String,
        out: MutableList<MediaBrowserCompat.MediaItem>,
    ) {
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val title = obj.optString("title", "Unknown")
            val artist = obj.optString("artist", "")
            val art = obj.optString("art", "")
            val descBuilder = MediaDescriptionCompat.Builder()
                .setMediaId("$prefix:$i")
                .setTitle(title)
                .setSubtitle(artist)
            if (art.startsWith("http://") || art.startsWith("https://")) {
                descBuilder.setIconUri(Uri.parse(art))
            }
            out.add(
                MediaBrowserCompat.MediaItem(
                    descBuilder.build(),
                    MediaBrowserCompat.MediaItem.FLAG_PLAYABLE,
                ),
            )
        }
    }

    private fun jsonArrayLen(rawJson: String?): Int {
        if (rawJson.isNullOrEmpty()) return 0
        return try {
            JSONArray(rawJson).length()
        } catch (_: Exception) {
            0
        }
    }

    private inner class AutoSessionCallback : MediaSessionCompat.Callback() {
        override fun onPlay() = dispatch("play")
        override fun onPause() = dispatch("pause")
        override fun onSkipToNext() = dispatch("next")
        override fun onSkipToPrevious() = dispatch("previous")
        override fun onSeekTo(pos: Long) = dispatch("seekTo", arg = pos.toString())
        override fun onSkipToQueueItem(id: Long) {
            if (id >= 0) dispatch("playMediaId", arg = "queue:$id")
        }
        override fun onPlayFromMediaId(mediaId: String?, extras: Bundle?) {
            if (!mediaId.isNullOrEmpty()) dispatch("playMediaId", arg = mediaId)
        }
        override fun onPlayFromSearch(query: String?, extras: Bundle?) {
            if (!query.isNullOrEmpty()) dispatch("playFromSearch", arg = query)
            else dispatch("play")
        }

        private fun dispatch(command: String, arg: String? = null) {
            BeatBossAutoBridge.dispatchCommand(applicationContext, command, arg)
        }
    }

    companion object {
        const val ROOT_ID = "__ROOT__"
        const val QUEUE_ID = "__QUEUE__"
        const val FAVOURITES_ID = "__FAVOURITES__"
        const val PLAYLISTS_ID = "__PLAYLISTS__"
        const val DOWNLOADS_ID = "__DOWNLOADS__"
        const val PLAYLIST_PREFIX = "playlist:"

        const val PREFS_NAME = "beatboss_auto_prefs"
        const val KEY_QUEUE = "auto_queue"
        const val KEY_QUEUE_INDEX = "auto_queue_index"
        const val KEY_FAVOURITES = "auto_favourites"
        const val KEY_PLAYLISTS = "auto_playlists"
        const val KEY_DOWNLOADS = "auto_downloads"
        const val KEY_NOW_TITLE = "auto_now_title"
        const val KEY_NOW_ARTIST = "auto_now_artist"
        const val KEY_NOW_ALBUM = "auto_now_album"
        const val KEY_NOW_ART = "auto_now_art"
        const val KEY_NOW_PLAYING = "auto_now_playing"
        const val KEY_NOW_POS_MS = "auto_now_pos_ms"
        const val KEY_NOW_DUR_MS = "auto_now_dur_ms"

        @Volatile
        private var activeInstance: BeatBossAutoMediaService? = null

        fun notifyUpdated(vararg parentIds: String) {
            val svc = activeInstance ?: return
            for (id in parentIds) {
                svc.notifyChildrenChanged(id)
            }
            svc.updateSessionFromPrefs()
        }

        fun notifyPlaybackOnly() {
            activeInstance?.updateSessionFromPrefs()
        }
    }
}

object BeatBossAutoBridge {
    const val ACTION_AUTO_COMMAND = "com.beatboss.app.AUTO_ACTION"

    @Volatile
    var isFlutterReady: Boolean = false

    @Volatile
    private var pendingCommand: JSONObject? = null

    fun saveQueue(context: Context, json: String, currentIndex: Int = -1) {
        context.getSharedPreferences(BeatBossAutoMediaService.PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(BeatBossAutoMediaService.KEY_QUEUE, json)
            .putInt(BeatBossAutoMediaService.KEY_QUEUE_INDEX, currentIndex)
            .apply()
        BeatBossAutoMediaService.notifyUpdated(
            BeatBossAutoMediaService.ROOT_ID,
            BeatBossAutoMediaService.QUEUE_ID,
        )
    }

    fun saveLibrary(
        context: Context,
        favouritesJson: String,
        playlistsJson: String,
        downloadsJson: String,
    ) {
        context.getSharedPreferences(BeatBossAutoMediaService.PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(BeatBossAutoMediaService.KEY_FAVOURITES, favouritesJson)
            .putString(BeatBossAutoMediaService.KEY_PLAYLISTS, playlistsJson)
            .putString(BeatBossAutoMediaService.KEY_DOWNLOADS, downloadsJson)
            .apply()
        BeatBossAutoMediaService.notifyUpdated(
            BeatBossAutoMediaService.ROOT_ID,
            BeatBossAutoMediaService.FAVOURITES_ID,
            BeatBossAutoMediaService.PLAYLISTS_ID,
            BeatBossAutoMediaService.DOWNLOADS_ID,
        )
    }

    fun savePlaybackState(
        context: Context,
        title: String,
        artist: String,
        album: String,
        artUrl: String,
        isPlaying: Boolean,
        positionMs: Long,
        durationMs: Long,
    ) {
        context.getSharedPreferences(BeatBossAutoMediaService.PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(BeatBossAutoMediaService.KEY_NOW_TITLE, title)
            .putString(BeatBossAutoMediaService.KEY_NOW_ARTIST, artist)
            .putString(BeatBossAutoMediaService.KEY_NOW_ALBUM, album)
            .putString(BeatBossAutoMediaService.KEY_NOW_ART, artUrl)
            .putBoolean(BeatBossAutoMediaService.KEY_NOW_PLAYING, isPlaying)
            .putLong(BeatBossAutoMediaService.KEY_NOW_POS_MS, positionMs)
            .putLong(BeatBossAutoMediaService.KEY_NOW_DUR_MS, durationMs)
            .apply()
        BeatBossAutoMediaService.notifyPlaybackOnly()
    }

    fun dispatchCommand(context: Context, command: String, arg: String? = null) {
        if (isFlutterReady) {
            val intent = Intent(ACTION_AUTO_COMMAND).apply {
                setPackage(context.packageName)
                putExtra("command", command)
                if (arg != null) putExtra("arg", arg)
            }
            context.sendBroadcast(intent)
        } else {
            pendingCommand = JSONObject().apply {
                put("command", command)
                if (arg != null) put("arg", arg)
            }
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            if (launch != null) {
                context.startActivity(launch)
            }
        }
    }

    fun consumePendingCommand(): Map<String, String>? {
        val pending = pendingCommand ?: return null
        pendingCommand = null
        val map = mutableMapOf<String, String>()
        map["command"] = pending.optString("command")
        if (pending.has("arg")) {
            map["arg"] = pending.optString("arg")
        }
        return map
    }
}

