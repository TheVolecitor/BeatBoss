import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'audio_player_service.dart';

/// Opens a Browser Document Picture-in-Picture mini-player window with album art,
/// track info, progress bar, and interactive playback controls.
/// Falls back to video-element PiP if Document PiP is unavailable.
class WebPipService {
  static web.Window? _pipWindow;
  static Timer? _timer;

  // Fallback video PiP state
  static web.HTMLCanvasElement? _canvas;
  static web.HTMLVideoElement? _video;
  static web.HTMLImageElement? _coverImg;
  static String _coverUrl = '';

  static Future<void> toggle(AudioPlayerService player) async {
    try {
      final docPip =
          web.window.getProperty('documentPictureInPicture'.toJS) as JSObject?;
      if (docPip != null) {
        final existing = docPip.getProperty('window'.toJS) as web.Window?;
        if (existing != null) {
          existing.close();
          _closeDocPip();
          return;
        }
        if (_pipWindow != null && !_pipWindow!.closed) {
          _pipWindow!.close();
          _closeDocPip();
          return;
        }

        final opts = <String, Object>{'width': 380, 'height': 148}.jsify();
        final promise = docPip.callMethod<JSPromise<web.Window>>(
            'requestWindow'.toJS, opts);
        final pipWin = await promise.toDart;
        _setupDocPipWindow(pipWin, player);
        return;
      }
    } catch (_) {
      // Fall through to video PiP fallback if Document PiP is unsupported/blocked.
    }

    await _toggleVideoFallback(player);
  }

  static void _setupDocPipWindow(web.Window pipWin, AudioPlayerService player) {
    _pipWindow = pipWin;
    final doc = pipWin.document;

    final style = doc.createElement('style') as web.HTMLStyleElement;
    style.textContent = '''
      * { box-sizing: border-box; margin: 0; padding: 0; }
      body {
        background: #121318;
        color: #fff;
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
        height: 100vh;
        display: flex;
        flex-direction: column;
        justify-content: space-between;
        padding: 14px;
        overflow: hidden;
        user-select: none;
      }
      .row { display: flex; align-items: center; gap: 12px; min-width: 0; }
      .art {
        width: 72px; height: 72px; border-radius: 10px;
        object-fit: cover; background: #242630; flex-shrink: 0;
      }
      .meta { flex: 1; min-width: 0; }
      .title {
        font-size: 15px; font-weight: 700; white-space: nowrap;
        overflow: hidden; text-overflow: ellipsis; margin-bottom: 3px;
      }
      .artist {
        font-size: 13px; color: #a8acb8; white-space: nowrap;
        overflow: hidden; text-overflow: ellipsis;
      }
      .controls {
        display: flex; align-items: center; justify-content: center; gap: 18px;
        margin-top: 6px;
      }
      button {
        background: transparent; border: none; color: #e5e7eb;
        cursor: pointer; width: 34px; height: 34px; border-radius: 50%;
        display: flex; align-items: center; justify-content: center;
        font-size: 16px; transition: background 0.15s, transform 0.1s;
      }
      button:hover { background: rgba(255,255,255,0.12); }
      button:active { transform: scale(0.92); }
      button.play {
        background: #1DB954; color: #000; width: 38px; height: 38px;
        font-size: 15px; font-weight: 700;
      }
      button.play:hover { background: #22d361; }
      .bar {
        width: 100%; height: 4px; background: #2a2d38;
        border-radius: 99px; overflow: hidden; margin-top: 8px;
      }
      .fill {
        height: 100%; width: 0%; background: #1DB954;
        transition: width 0.25s linear;
      }
    ''';
    doc.head?.append(style);

    final body = doc.body;
    if (body == null) return;

    final row = doc.createElement('div')..className = 'row';
    final art = doc.createElement('img') as web.HTMLImageElement
      ..className = 'art';
    final meta = doc.createElement('div')..className = 'meta';
    final titleEl = doc.createElement('div')..className = 'title';
    final artistEl = doc.createElement('div')..className = 'artist';
    meta.append(titleEl);
    meta.append(artistEl);
    row.append(art);
    row.append(meta);

    final controls = doc.createElement('div')..className = 'controls';
    final prevBtn = doc.createElement('button') as web.HTMLButtonElement
      ..title = 'Previous'
      ..textContent = '⏮';
    final playBtn = doc.createElement('button') as web.HTMLButtonElement
      ..className = 'play'
      ..title = 'Play / Pause'
      ..textContent = '▶';
    final nextBtn = doc.createElement('button') as web.HTMLButtonElement
      ..title = 'Next'
      ..textContent = '⏭';

    controls.append(prevBtn);
    controls.append(playBtn);
    controls.append(nextBtn);

    final bar = doc.createElement('div')..className = 'bar';
    final fill = doc.createElement('div') as web.HTMLDivElement
      ..className = 'fill';
    bar.append(fill);

    body.append(row);
    body.append(controls);
    body.append(bar);

    var lastArtUrl = '';
    void syncUi() {
      if (pipWin.closed) {
        _closeDocPip();
        return;
      }
      final track = player.currentTrack;
      titleEl.textContent = track?.title ?? 'BeatBoss';
      artistEl.textContent = track?.artist ?? '';
      playBtn.textContent = player.isPlaying ? '⏸' : '▶';
      final pct = (player.sliderValue.clamp(0.0, 1.0) * 100).toStringAsFixed(1);
      fill.style.width = '$pct%';
      final imgUrl = track?.displayImage ?? '';
      if (imgUrl != lastArtUrl) {
        lastArtUrl = imgUrl;
        art.src = imgUrl;
      }
    }

    prevBtn.onClick.listen((_) async {
      await player.previousTrack();
      syncUi();
    });
    playBtn.onClick.listen((_) async {
      await player.togglePlayPause();
      syncUi();
    });
    nextBtn.onClick.listen((_) async {
      await player.nextTrack();
      syncUi();
    });

    pipWin.addEventListener(
      'pagehide',
      ((web.Event _) => _closeDocPip()).toJS,
    );

    syncUi();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) => syncUi());
  }

  static void _closeDocPip() {
    _timer?.cancel();
    _timer = null;
    _pipWindow = null;
  }

  // ---- Fallback: Canvas + Video PiP ----

  static Future<void> _toggleVideoFallback(AudioPlayerService player) async {
    try {
      if (web.document.pictureInPictureElement != null) {
        await web.document.exitPictureInPicture().toDart;
        _stopLoop();
        return;
      }

      _canvas ??=
          (web.document.createElement('canvas') as web.HTMLCanvasElement)
            ..width = 480
            ..height = 270;

      if (_video == null) {
        final v = web.document.createElement('video') as web.HTMLVideoElement;
        v.muted = true;
        v.playsInline = true;
        v.style.position = 'fixed';
        v.style.width = '1px';
        v.style.height = '1px';
        v.style.opacity = '0';
        v.style.pointerEvents = 'none';
        web.document.body?.append(v);
        _video = v;
      }

      _drawFrame(player);
      final stream = _canvas!.captureStream(10);
      _video!.srcObject = stream;
      await _video!.play().toDart;
      await _video!.requestPictureInPicture().toDart;

      _timer?.cancel();
      _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (web.document.pictureInPictureElement == null) {
          _stopLoop();
          return;
        }
        _drawFrame(player);
      });
    } catch (_) {
      _stopLoop();
    }
  }

  static void _stopLoop() {
    _timer?.cancel();
    _timer = null;
  }

  static void _drawFrame(AudioPlayerService player) {
    final canvas = _canvas;
    if (canvas == null) return;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) return;

    final track = player.currentTrack;
    final url = track?.displayImage ?? '';
    if (url.isNotEmpty && url != _coverUrl) {
      _coverUrl = url;
      final img = web.HTMLImageElement()
        ..crossOrigin = 'anonymous'
        ..src = url;
      _coverImg = img;
    }

    ctx.fillStyle = '#121318'.toJS;
    ctx.fillRect(0, 0, 480, 270);

    final img = _coverImg;
    if (img != null && img.complete && img.naturalWidth > 0) {
      try {
        ctx.drawImage(img, 24, 35, 180, 180);
      } catch (_) {
        ctx.fillStyle = '#242630'.toJS;
        ctx.fillRect(24, 35, 180, 180);
      }
    } else {
      ctx.fillStyle = '#242630'.toJS;
      ctx.fillRect(24, 35, 180, 180);
    }

    ctx.fillStyle = '#FFFFFF'.toJS;
    ctx.font = 'bold 22px sans-serif';
    ctx.fillText(_clipText(track?.title ?? 'BeatBoss', 20), 224, 98);

    ctx.fillStyle = '#A8ACB8'.toJS;
    ctx.font = '16px sans-serif';
    ctx.fillText(_clipText(track?.artist ?? '', 26), 224, 130);

    ctx.fillStyle = '#7E8290'.toJS;
    ctx.font = '13px sans-serif';
    ctx.fillText(player.isPlaying ? 'Playing' : 'Paused', 224, 166);

    ctx.fillStyle = '#2A2D38'.toJS;
    ctx.fillRect(24, 236, 432, 6);
    final progress = player.sliderValue.clamp(0.0, 1.0);
    ctx.fillStyle = '#1DB954'.toJS;
    ctx.fillRect(24, 236, 432 * progress, 6);
  }

  static String _clipText(String s, int maxChars) {
    if (s.length <= maxChars) return s;
    return '${s.substring(0, maxChars - 1)}…';
  }
}
