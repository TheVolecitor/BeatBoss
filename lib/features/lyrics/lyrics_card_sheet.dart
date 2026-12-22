import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/local_folder_service.dart';
import '../../core/services/lyrics_script_service.dart';
import '../../core/services/lyrics_video_export_stub.dart'
    if (dart.library.io) '../../core/services/lyrics_video_export_io.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/stream_cache_service.dart';
import '../../core/services/youtube_music_addon_handler.dart';
import '../../core/services/ytmusic_innertube.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/platform_helper.dart';
import '../player/artwork_theme.dart';
import '../shared/universal_image.dart';

enum LyricsCardStyle {
  gradient('Gradient'),
  blur('Blur'),
  glass('Glass'),
  monolith('Monolith'),
  minimal('Minimal'),
  fullCoverArt('Full Cover Art');

  final String label;
  const LyricsCardStyle(this.label);
}

enum LyricsCardAspect {
  auto('Auto', null),
  square('1:1', 1.0),
  portrait('4:5', 4 / 5),
  story('9:16', 9 / 16),
  wide('16:9', 16 / 9);

  final String label;
  final double? ratio;
  const LyricsCardAspect(this.label, this.ratio);
}

enum LyricsVideoQuality {
  hd720('720p · 24fps', 720, 24, 3500000),
  fhd1080('1080p · 30fps', 1080, 30, 6500000);

  final String label;
  final int targetShortEdge;
  final int fps;
  final int bitRate;
  const LyricsVideoQuality(
    this.label,
    this.targetShortEdge,
    this.fps,
    this.bitRate,
  );
}

class LyricsCardSheet extends StatefulWidget {
  final Track track;
  final List<LyricLine> allLyrics;
  final List<String> allDisplayTexts;
  final int initialStartIndex;
  final int initialLineCount;

  const LyricsCardSheet({
    super.key,
    required this.track,
    required this.allLyrics,
    required this.allDisplayTexts,
    this.initialStartIndex = 0,
    this.initialLineCount = 3,
  });

  static Future<void> show(
    BuildContext context, {
    required Track track,
    required List<LyricLine> allLyrics,
    required List<String> allDisplayTexts,
    int initialStartIndex = 0,
    int initialLineCount = 3,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height,
      ),
      backgroundColor: Colors.transparent,
      builder: (_) => LyricsCardSheet(
        track: track,
        allLyrics: allLyrics,
        allDisplayTexts: allDisplayTexts,
        initialStartIndex: initialStartIndex,
        initialLineCount: initialLineCount,
      ),
    );
  }

  @override
  State<LyricsCardSheet> createState() => _LyricsCardSheetState();
}

class _LyricsCardSheetState extends State<LyricsCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  final GlobalKey _lyricsBoxKey = GlobalKey();
  bool _hideLyricsForBgCapture = false;

  late int _startIndex;
  late int _lineCount;
  LyricsCardStyle _style = LyricsCardStyle.gradient;
  LyricsCardAspect _aspect = LyricsCardAspect.auto;
  String? _fontFamily; // null = Auto (follows style/app font)
  double _fontSize = 19.0;
  double _cornerRadius = 20.0;
  bool _curvedEdges = true;
  double _coverCornerRadius = 12.0;
  Color? _customTextColor;
  Color? _customBackfillColor;
  bool _darkCard = true;
  bool _showCover = true;
  bool _centered = false;
  bool _extraBold = true;
  bool _showQuotes = false;
  bool _showTimestamp = false;
  bool _exportingImage = false;
  bool _exportingVideo = false;
  final ValueNotifier<({double? progress, String? status})> _exportState =
      ValueNotifier((progress: null, status: null));
  bool _bleedEdgesForVideo = false;
  bool _isVideoMode = false;
  LyricsVideoQuality _videoQuality = LyricsVideoQuality.hd720;
  String _scriptMode = 'original';
  bool _scriptLoading = false;
  final Map<String, List<String>> _scriptCache = {};
  final Map<String, List<List<String>>> _scriptWordCache = {};
  bool _wordSync = false;
  bool _lineMoving = false;
  final ValueNotifier<Duration?> _animElapsed = ValueNotifier<Duration?>(null);
  Timer? _previewTimer;
  bool _previewingAnim = false;
  final List<_CardOverlay> _overlays = [];
  String? _selectedOverlayId;
  String? _selectedElementId;
  bool _isDraggingElement = false;
  double _gestureStartScale = 1.0;
  double _lyricsWidthScale = 1.0;
  double _lyricsHeightScale = 1.0;
  String? _hdArtworkUrl;
  final Map<String, _ElementTransform> _elementTransforms = {};

  static const _elementLabels = {
    'cover': 'Cover Art',
    'title': 'Title & Artist',
    'lyrics': 'Lyrics Box',
    'watermark': 'Watermark',
  };

  Color _effectiveTextColor() {
    if (_customTextColor != null) return _customTextColor!;
    if (_style == LyricsCardStyle.fullCoverArt) return Colors.black;
    return _darkCard ? Colors.white : const Color(0xFF101216);
  }

  Color? _effectiveBackfillColor() {
    if (_style != LyricsCardStyle.fullCoverArt) return null;
    return _customBackfillColor ?? Colors.white.withValues(alpha: 0.94);
  }

  Future<void> _pickCustomColor({
    required String title,
    required Color current,
    required ValueChanged<Color> onPicked,
  }) async {
    Color temp = current;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: current,
            onColorChanged: (c) => temp = c,
            enableAlpha: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => onPicked(temp));
    }
  }

  Widget _buildColorSwatchRow({
    required String label,
    required Color? selected,
    required Color defaultColor,
    required List<Color> presets,
    required ValueChanged<Color?> onChanged,
  }) {
    final active = selected ?? defaultColor;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final c in presets)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => onChanged(c),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active.toARGB32() == c.toARGB32()
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.grey.withValues(alpha: 0.45),
                              width:
                                  active.toARGB32() == c.toARGB32() ? 2.4 : 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Custom color',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.colorize_rounded, size: 18),
                    onPressed: () => _pickCustomColor(
                      title: label,
                      current: active,
                      onPicked: (c) => onChanged(c),
                    ),
                  ),
                  if (selected != null)
                    TextButton(
                      onPressed: () => onChanged(null),
                      child:
                          const Text('Auto', style: TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  _ElementTransform _tfFor(String id) =>
      _elementTransforms.putIfAbsent(id, () => _ElementTransform());

  bool get _hasAnyCustomLayout =>
      _elementTransforms.values.any(
          (t) => t.offset != Offset.zero || (t.scale - 1.0).abs() > 0.01) ||
      (_lyricsWidthScale - 1.0).abs() > 0.01 ||
      (_lyricsHeightScale - 1.0).abs() > 0.01;

  Widget _wrapEditableElement(String id, Widget child,
      {Alignment alignment = Alignment.center}) {
    final tf = _tfFor(id);
    final isSelected = _selectedElementId == id;
    Widget result = child;
    if (isSelected) {
      result = Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.primary,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(
            _style == LyricsCardStyle.monolith ? 0 : 8,
          ),
        ),
        child: result,
      );
    }
    return Transform.translate(
      offset: tf.offset,
      child: Transform.scale(
        scale: tf.scale,
        alignment: alignment,
        child: Listener(
          onPointerDown: (_) {
            if (!_isDraggingElement) {
              setState(() => _isDraggingElement = true);
            }
          },
          onPointerUp: (_) {
            if (_isDraggingElement) {
              setState(() => _isDraggingElement = false);
            }
          },
          onPointerCancel: (_) {
            if (_isDraggingElement) {
              setState(() => _isDraggingElement = false);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _selectedOverlayId = null;
              _selectedElementId = isSelected ? null : id;
            }),
            onScaleStart: (_) {
              _gestureStartScale = tf.scale;
              setState(() {
                _selectedOverlayId = null;
                _selectedElementId = id;
              });
            },
            onScaleUpdate: (details) {
              setState(() {
                _selectedOverlayId = null;
                _selectedElementId = id;
                tf.offset += details.focalPointDelta;
                if ((details.scale - 1.0).abs() > 0.01) {
                  final maxScale = id == 'cover' ? 12.0 : 6.0;
                  tf.scale =
                      (_gestureStartScale * details.scale).clamp(0.4, maxScale);
                }
              });
            },
            child: result,
          ),
        ),
      ),
    );
  }

  Future<void> _addTextOverlayDialog() async {
    final ctrl = TextEditingController();
    bool pill = true;
    Color? pickedColor;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Insert Text'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(
                  hintText: 'e.g. Late night vibes...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pill background'),
                value: pill,
                onChanged: (v) => setDlg(() => pill = v),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Text('Color:', style: TextStyle(fontSize: 12.5)),
                  const SizedBox(width: 10),
                  for (final c in <Color?>[
                    null,
                    Colors.white,
                    Colors.black,
                    Theme.of(ctx).colorScheme.primary,
                    const Color(0xFFFFD54F),
                    const Color(0xFFFF6B81),
                  ])
                    GestureDetector(
                      onTap: () => setDlg(() => pickedColor = c),
                      child: Container(
                        width: 24,
                        height: 24,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c ?? Colors.grey.shade500,
                          border: Border.all(
                            color: pickedColor == c
                                ? Theme.of(ctx).colorScheme.primary
                                : Colors.white54,
                            width: pickedColor == c ? 2.5 : 1,
                          ),
                        ),
                        child: c == null
                            ? const Center(
                                child: Text('A',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700)),
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final txt = ctrl.text.trim();
    ctrl.dispose();
    if (res == true && txt.isNotEmpty && mounted) {
      final id = 'txt_${DateTime.now().microsecondsSinceEpoch}';
      setState(() {
        _overlays.add(_CardOverlay(
          id: id,
          isImage: false,
          content: txt,
          normalizedPos: const Offset(0.5, 0.22),
          color: pickedColor,
          pillStyle: pill,
        ));
        _selectedOverlayId = id;
      });
    }
  }

  Future<void> _addEmojiOverlaySheet() async {
    const emojis = [
      '🎧',
      '🔥',
      '✨',
      '💜',
      '🖤',
      '💔',
      '🌙',
      '⭐',
      '🎶',
      '🎤',
      '🥀',
      '⚡',
      '🌊',
      '🕊️',
      '👑',
      '💯',
      '🫶',
      '😭',
      '🤍',
      '🌧️',
      '🦋',
      '🌸',
      '💿',
      '📼',
      '🪩',
      '☁️',
      '🫧',
      '💫',
      '❤️‍🔥',
      '🎸',
    ];
    final customCtrl = TextEditingController();
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Insert Emoji',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in emojis)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.of(ctx).pop(e),
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Theme.of(ctx)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(e, style: const TextStyle(fontSize: 22)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: customCtrl,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Or type any emoji...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final v = customCtrl.text.trim();
                      if (v.isNotEmpty) Navigator.of(ctx).pop(v);
                    },
                    child: const Text('Add'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    customCtrl.dispose();
    if (picked != null && picked.isNotEmpty && mounted) {
      final id = 'emo_${DateTime.now().microsecondsSinceEpoch}';
      setState(() {
        _overlays.add(_CardOverlay(
          id: id,
          isImage: false,
          content: picked,
          normalizedPos: const Offset(0.82, 0.2),
          scale: 1.35,
          pillStyle: false,
        ));
        _selectedOverlayId = id;
      });
    }
  }

  Future<void> _addStickerOverlay() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      final path = res?.files.singleOrNull?.path;
      if (path == null || path.isEmpty || !mounted) return;
      final id = 'stk_${DateTime.now().microsecondsSinceEpoch}';
      setState(() {
        _overlays.add(_CardOverlay(
          id: id,
          isImage: true,
          content: path,
          normalizedPos: const Offset(0.78, 0.78),
          scale: 1.0,
        ));
        _selectedOverlayId = id;
      });
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Failed to pick sticker: $e', isError: true);
      }
    }
  }

  bool get _hasAnyWordSync => _selectedLines.any((l) => l.hasWordSync);
  bool get _hasSyncedTimestamps =>
      widget.allLyrics.length > 1 &&
      widget.allLyrics.any((l) => l.timestamp > Duration.zero);

  @override
  void dispose() {
    _previewTimer?.cancel();
    _animElapsed.dispose();
    _exportState.dispose();
    super.dispose();
  }

  void _toggleAnimPreview() {
    if (_previewingAnim) {
      _previewTimer?.cancel();
      _previewTimer = null;
      _animElapsed.value = null;
      setState(() => _previewingAnim = false);
      return;
    }
    if (_selectedLines.isEmpty) return;
    final start = _selectedLines.first.timestamp;
    final end = _clipEnd ?? (start + const Duration(seconds: 12));
    final dur = end > start ? end - start : const Duration(seconds: 10);
    final totalMs = dur.inMilliseconds.clamp(1500, 120000);
    final startedAt = DateTime.now();

    setState(() => _previewingAnim = true);
    _previewTimer?.cancel();
    _previewTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!mounted) return;
      final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
      if (elapsedMs >= totalMs) {
        _previewTimer?.cancel();
        _previewTimer = null;
        _animElapsed.value = null;
        setState(() => _previewingAnim = false);
        return;
      }
      _animElapsed.value = Duration(milliseconds: elapsedMs);
    });
  }

  @override
  void initState() {
    super.initState();
    final total = widget.allLyrics.length;
    _startIndex = total > 0 ? widget.initialStartIndex.clamp(0, total - 1) : 0;
    _lineCount = widget.initialLineCount.clamp(1, 6);
    _scriptCache['original'] = [for (final l in widget.allLyrics) l.text];
    final currentMode = context.read<SettingsService>().lyricsScriptMode;
    _scriptMode = currentMode;
    if (currentMode != 'original' && widget.allDisplayTexts.length == total) {
      _scriptCache[currentMode] = widget.allDisplayTexts;
    }
    _upgradeArtworkIfNeeded();
  }

  void _upgradeArtworkIfNeeded() {
    final ytmVideoId = YouTubeMusicAddonHandler.resolveVideoId(widget.track);
    if (ytmVideoId == null) return;
    YtMusicInnerTube().getTrackArtwork(ytmVideoId).then((url) {
      if (!mounted || url == null || url.isEmpty) return;
      setState(() => _hdArtworkUrl = url);
    });
  }

  List<String> get _activeLines {
    final cached = _scriptCache[_scriptMode];
    if (cached != null && cached.length == widget.allLyrics.length) {
      return cached;
    }
    if (_scriptMode == 'original') {
      return [for (final l in widget.allLyrics) l.text];
    }
    return widget.allDisplayTexts;
  }

  Future<void> _setScriptMode(String mode) async {
    if (_scriptMode == mode) return;
    setState(() => _scriptMode = mode);
    if (mode == 'original') return;
    final needLines = !_scriptCache.containsKey(mode);
    final needWords = _hasAnyWordSync && !_scriptWordCache.containsKey(mode);
    if (!needLines && !needWords) return;
    setState(() => _scriptLoading = true);
    try {
      final raw = [for (final l in widget.allLyrics) l.text];
      final futures = <Future<dynamic>>[
        if (needLines)
          LyricsScriptService.instance.convert(
            trackId: widget.track.id,
            rawLines: raw,
            mode: mode,
          ),
        if (needWords)
          LyricsScriptService.instance.convertWordLists(
            trackId: widget.track.id,
            rawWordLists: [
              for (final l in widget.allLyrics)
                [for (final w in l.words) w.text],
            ],
            mode: mode,
          ),
      ];
      final results = await Future.wait(futures);
      if (!mounted) return;
      setState(() {
        var idx = 0;
        if (needLines) _scriptCache[mode] = results[idx++] as List<String>;
        if (needWords) {
          _scriptWordCache[mode] = results[idx] as List<List<String>>;
        }
        _scriptLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _scriptLoading = false);
    }
  }

  List<LyricLine> get _selectedLines {
    if (widget.allLyrics.isEmpty) return const [];
    final end = (_startIndex + _lineCount).clamp(0, widget.allLyrics.length);
    return widget.allLyrics.sublist(_startIndex, end);
  }

  List<String> get _selectedTexts {
    final lines = _activeLines;
    if (lines.isEmpty) return const [];
    final end = (_startIndex + _lineCount).clamp(0, lines.length);
    return lines.sublist(_startIndex, end);
  }

  Duration? get _clipEnd {
    final nextIdx = _startIndex + _lineCount;
    if (nextIdx < widget.allLyrics.length) {
      return widget.allLyrics[nextIdx].timestamp;
    }
    return null;
  }

  String _fmtTime(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _pickStartingLine() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, sc) => Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 16, 18, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Select Starting Line',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: sc,
                itemCount: _activeLines.length,
                itemBuilder: (_, i) {
                  final active =
                      i >= _startIndex && i < _startIndex + _lineCount;
                  return ListTile(
                    selected: active,
                    leading: Text(
                      _fmtTime(widget.allLyrics[i].timestamp),
                      style: const TextStyle(fontSize: 12),
                    ),
                    title: Text(
                      _activeLines[i],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(ctx).pop(i),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _startIndex = picked);
    }
  }

  Future<Uint8List?> _capturePng({double pixelRatio = 3.0}) async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final img = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  Future<Uint8List?> _renderOffscreenCardFrameRgba({
    required Uint8List bgRgba,
    required int bgWidth,
    required int bgHeight,
    required Duration curTime,
    required double normLeft,
    required double normTop,
    required double normWidth,
    required double normHeight,
    required double fontSizePx,
    required Color fgColor,
    required String? fontFamily,
    TextStyle? themeBaseStyle,
    required bool wordSync,
    required bool lineMoving,
    required double pixelRatio,
  }) async {
    final w = bgWidth.toDouble();
    final h = bgHeight.toDouble();
    final boxLeft = (normLeft * w).clamp(0.0, w - 1);
    final boxTop = (normTop * h).clamp(0.0, h - 1);
    final boxW = (normWidth * w).clamp(40.0, w - boxLeft);
    final boxH = (normHeight * h).clamp(40.0, h - boxTop);
    final bw = boxW.ceil().clamp(1, bgWidth);
    final bh = boxH.ceil().clamp(1, bgHeight);

    final recorder = ui.PictureRecorder();
    final canvas =
        Canvas(recorder, Rect.fromLTWH(0, 0, bw.toDouble(), bh.toDouble()));
    canvas.save();
    canvas.translate(-boxLeft, -boxTop);
    canvas.clipRect(Rect.fromLTWH(boxLeft, boxTop, boxW, boxH));

    final lineHeight =
        (1.32 * (0.85 + 0.15 * _lyricsHeightScale)).clamp(1.08, 1.65);
    final Color? backfillColor = _effectiveBackfillColor();
    final baseStyle = (themeBaseStyle ?? const TextStyle()).copyWith(
      fontFamily: fontFamily ?? themeBaseStyle?.fontFamily,
      color: fgColor,
      backgroundColor: backfillColor,
      fontSize: fontSizePx,
      height: lineHeight,
      fontWeight: _extraBold ? FontWeight.w800 : FontWeight.w600,
    );
    final textAlign = _centered ? TextAlign.center : TextAlign.left;
    final allTexts = _activeLines;
    final transList = _scriptWordCache[_scriptMode];

    TextPainter makePainter(
        int lineIdx, String text, double alpha, bool isAct) {
      final line = (lineIdx >= 0 && lineIdx < widget.allLyrics.length)
          ? widget.allLyrics[lineIdx]
          : null;
      final effectiveFg = fgColor.withValues(alpha: alpha);
      final InlineSpan span;
      if (wordSync && isAct && line != null && line.hasWordSync) {
        final words = line.words;
        final transWords = (_scriptMode != 'original' &&
                transList != null &&
                lineIdx < transList.length &&
                transList[lineIdx].length == words.length)
            ? transList[lineIdx]
            : null;
        span = TextSpan(
          children: [
            for (var k = 0; k < words.length; k++)
              () {
                final wStart = words[k].start;
                final wEnd = words[k].end ??
                    (k + 1 < words.length
                        ? words[k + 1].start
                        : (line.endTimestamp ??
                            wStart + const Duration(milliseconds: 450)));
                final spanMs = (wEnd - wStart).inMilliseconds.clamp(1, 60000);
                final double p;
                if (curTime >= wEnd) {
                  p = 1.0;
                } else if (curTime <= wStart) {
                  p = 0.0;
                } else {
                  p = ((curTime - wStart).inMilliseconds / spanMs)
                      .clamp(0.0, 1.0);
                }
                final col = Color.lerp(
                  effectiveFg.withValues(alpha: 0.36 * alpha),
                  effectiveFg,
                  Curves.easeOut.transform(p),
                )!;
                return TextSpan(
                  text: transWords != null ? transWords[k] : words[k].text,
                  style: baseStyle.copyWith(color: col),
                );
              }(),
          ],
        );
      } else {
        span =
            TextSpan(text: text, style: baseStyle.copyWith(color: effectiveFg));
      }
      final tp = TextPainter(
        text: span,
        textAlign: textAlign,
        textDirection: TextDirection.ltr,
        maxLines: lineMoving ? 2 : null,
        ellipsis: lineMoving ? '…' : null,
      )..layout(maxWidth: boxW);
      return tp;
    }

    if (lineMoving && widget.allLyrics.isNotEmpty) {
      final total = widget.allLyrics.length;
      var activeIdx = _startIndex.clamp(0, total - 1);
      for (var i = _startIndex; i < total; i++) {
        if (widget.allLyrics[i].timestamp <= curTime) {
          activeIdx = i;
        } else {
          break;
        }
      }
      var virtualPos = activeIdx.toDouble();
      if (activeIdx > _startIndex) {
        final sinceMs =
            (curTime - widget.allLyrics[activeIdx].timestamp).inMilliseconds;
        final t = (sinceMs / 440.0).clamp(0.0, 1.0);
        virtualPos = (activeIdx - 1) + Curves.easeOutBack.transform(t);
      }
      final baseSlot = _style == LyricsCardStyle.fullCoverArt ? 58.0 : 68.0;
      final slotH = ((baseSlot * _lyricsHeightScale).clamp(38.0, 122.0) *
              _tfFor('lyrics').scale *
              pixelRatio)
          .clamp(36.0, boxH * 0.65);
      final centerY = boxTop + boxH * 0.5;
      final minIdx = (activeIdx - 2).clamp(0, total - 1);
      final maxIdx = (activeIdx + 2).clamp(0, total - 1);

      for (var i = minIdx; i <= maxIdx; i++) {
        final delta = i - virtualPos;
        final dist = delta.abs();
        final opacity = (1.0 - dist * 0.62).clamp(0.0, 1.0);
        if (opacity <= 0.02) continue;
        final scale = (1.0 - dist * 0.11).clamp(0.82, 1.04);
        final isAct = i == activeIdx;
        final rawTxt =
            i < allTexts.length ? allTexts[i] : widget.allLyrics[i].text;
        final txt = _showQuotes && isAct ? '“$rawTxt”' : rawTxt;
        final tp = makePainter(i, txt, opacity, isAct);
        canvas.save();
        final pivotX = _centered ? boxLeft + boxW * 0.5 : boxLeft;
        final targetY = centerY + delta * slotH - tp.height * 0.5;
        canvas.translate(pivotX, targetY);
        canvas.scale(scale, scale);
        final drawX = _centered ? -tp.width * 0.5 : 0.0;
        tp.paint(canvas, Offset(drawX, 0));
        canvas.restore();
      }
    } else if (widget.allLyrics.isNotEmpty) {
      final sIdx = _startIndex.clamp(0, widget.allLyrics.length - 1);
      final eIdx = (sIdx + _lineCount).clamp(sIdx + 1, widget.allLyrics.length);
      final autoPad = ((8.0 * _lyricsHeightScale).clamp(2.0, 26.0) *
              _tfFor('lyrics').scale *
              pixelRatio)
          .clamp(2.0, 64.0);
      final painters = <TextPainter>[];
      double totalH = 0;
      for (var i = sIdx; i < eIdx; i++) {
        final rawTxt =
            i < allTexts.length ? allTexts[i] : widget.allLyrics[i].text;
        final txt = _showQuotes
            ? '${i == sIdx ? '“' : ''}$rawTxt${i == eIdx - 1 ? '”' : ''}'
            : rawTxt;
        final tp = makePainter(i, txt, 1.0, true);
        painters.add(tp);
        totalH += tp.height + (i < eIdx - 1 ? autoPad : 0);
      }
      var y = boxTop + ((boxH - totalH) * 0.5).clamp(0.0, boxH);
      for (final tp in painters) {
        final x = _centered ? boxLeft + (boxW - tp.width) * 0.5 : boxLeft;
        tp.paint(canvas, Offset(x, y));
        y += tp.height + autoPad;
      }
    }

    canvas.restore();
    final picture = recorder.endRecording();
    final img = await picture.toImage(bw, bh);
    picture.dispose();
    final Uint8List? textRgba;
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      textRgba = bd?.buffer.asUint8List();
    } finally {
      img.dispose();
    }
    if (textRgba == null) return null;

    final out = Uint8List.fromList(bgRgba);
    final ox = boxLeft.round().clamp(0, bgWidth - 1);
    final oy = boxTop.round().clamp(0, bgHeight - 1);
    final copyW = (bw < bgWidth - ox) ? bw : (bgWidth - ox);
    final copyH = (bh < bgHeight - oy) ? bh : (bgHeight - oy);

    // Premultiplied SrcOver composite of the small lyrics box onto bgRgba
    for (var y = 0; y < copyH; y++) {
      final srcRow = y * bw * 4;
      final dstRow = ((oy + y) * bgWidth + ox) * 4;
      for (var x = 0; x < copyW; x++) {
        final si = srcRow + x * 4;
        final sa = textRgba[si + 3];
        if (sa == 0) continue;
        final di = dstRow + x * 4;
        if (sa == 255) {
          out[di] = textRgba[si];
          out[di + 1] = textRgba[si + 1];
          out[di + 2] = textRgba[si + 2];
          out[di + 3] = 255;
        } else {
          final inv = 255 - sa;
          out[di] =
              (textRgba[si] + ((out[di] * inv + 127) ~/ 255)).clamp(0, 255);
          out[di + 1] = (textRgba[si + 1] + ((out[di + 1] * inv + 127) ~/ 255))
              .clamp(0, 255);
          out[di + 2] = (textRgba[si + 2] + ((out[di + 2] * inv + 127) ~/ 255))
              .clamp(0, 255);
          out[di + 3] = (sa + ((out[di + 3] * inv + 127) ~/ 255)).clamp(0, 255);
        }
      }
    }
    return out;
  }

  String _safeFileStem() {
    final raw = '${widget.track.artist}_${widget.track.title}'
        .replaceAll(RegExp(r'[<>:"/\\|?*\s]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return raw.length > 48 ? raw.substring(0, 48) : raw;
  }

  String _exportStamp() {
    final now = DateTime.now();
    return '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
  }

  Rect? _shareOrigin() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _exportImage({required bool share}) async {
    if (_exportingImage || _exportingVideo) return;
    setState(() {
      _exportingImage = true;
      _selectedOverlayId = null;
      _selectedElementId = null;
    });
    await WidgetsBinding.instance.endOfFrame;
    try {
      final bytes = await _capturePng(pixelRatio: 3.0);
      if (bytes == null) {
        if (mounted) {
          AppToast.show(context, 'Failed to render card', isError: true);
        }
        return;
      }
      final fileName = '${_safeFileStem()}_lyrics_${_exportStamp()}.png';
      if (kIsWeb) {
        if (share) {
          await SharePlus.instance.share(
            ShareParams(
              files: [
                XFile.fromData(bytes, mimeType: 'image/png', name: fileName),
              ],
              text: '${widget.track.title} - ${widget.track.artist}',
              sharePositionOrigin: _shareOrigin(),
            ),
          );
        } else {
          await FilePicker.platform.saveFile(
            dialogTitle: 'Save Lyrics Card',
            fileName: fileName,
            type: FileType.custom,
            allowedExtensions: const ['png'],
            bytes: bytes,
          );
          if (mounted) {
            AppToast.show(context, 'Downloaded $fileName');
          }
        }
      } else if (share) {
        final dir = await getTemporaryDirectory();
        final tmpPath =
            '${dir.path}${PlatformHelper.pathSeparator}share_${DateTime.now().millisecondsSinceEpoch}_$fileName';
        await PlatformHelper.writeBytesFile(tmpPath, bytes);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(tmpPath, mimeType: 'image/png')],
            text: '${widget.track.title} - ${widget.track.artist}',
            sharePositionOrigin: _shareOrigin(),
          ),
        );
      } else if (PlatformHelper.isAndroid || PlatformHelper.isIOS) {
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'Save Lyrics Card',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: const ['png'],
          bytes: bytes,
        );
        if (savedPath != null && mounted) {
          AppToast.show(context, 'Saved card to $savedPath');
        }
      } else {
        String? outPath = await FilePicker.platform.saveFile(
          dialogTitle: 'Save Lyrics Card',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: const ['png'],
        );
        if (outPath == null) {
          final dir = await getDownloadsDirectory() ??
              await getApplicationDocumentsDirectory();
          outPath = '${dir.path}${PlatformHelper.pathSeparator}$fileName';
        }
        await PlatformHelper.writeBytesFile(outPath, bytes);
        if (mounted) {
          AppToast.show(context, 'Saved card to $outPath');
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          '${share ? 'Share' : 'Save'} failed: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exportingImage = false);
    }
  }

  Future<void> _exportVideo({required bool share}) async {
    if (kIsWeb ||
        _exportingImage ||
        _exportingVideo ||
        _selectedLines.isEmpty) {
      return;
    }
    _previewTimer?.cancel();
    _previewTimer = null;
    _previewingAnim = false;
    _animElapsed.value = null;

    final settings = context.read<SettingsService>();
    final cache = context.read<StreamCacheService>();
    final addons = context.read<AddonService>();
    final player = context.read<AudioPlayerService>();
    setState(() {
      _exportingVideo = true;
      _selectedOverlayId = null;
      _selectedElementId = null;
    });
    _exportState.value = (progress: null, status: 'Checking FFmpeg...');
    try {
      final hasFfmpeg = await isFfmpegAvailableImpl();
      if (!hasFfmpeg) {
        if (mounted) {
          AppToast.show(
            context,
            'FFmpeg not found in PATH. Install FFmpeg to export MP4 video.',
            isError: true,
          );
        }
        return;
      }

      if (mounted) {
        _exportState.value = (
          progress: _exportState.value.progress,
          status: 'Resolving audio...'
        );
      }

      final start = _selectedLines.first.timestamp;
      final end = _clipEnd ?? (start + const Duration(seconds: 12));
      final dur = end > start ? end - start : const Duration(seconds: 10);

      final track = widget.track;

      String? audioSource = settings.getLocalPath(track.id) ??
          LocalFolderService.instance.getLocalPath(track.id) ??
          (track.addonId == 'local_file' ? track.streamURL : null) ??
          cache.lookup(track) ??
          player.activeAudioSourceFor(track.id);

      if (audioSource == null || audioSource.isEmpty) {
        final res = await addons.getStreamResult(
          track.addonTrackId ?? track.id,
          addonId: track.addonId,
          isrc: track.isrc,
          title: track.title,
          artist: track.artist,
        );
        audioSource = res?.url;
      }

      if (audioSource == null || audioSource.isEmpty) {
        if (mounted) {
          AppToast.show(context, 'Could not resolve audio stream',
              isError: true);
        }
        return;
      }

      final animateVideo = (_wordSync && _hasAnyWordSync) ||
          (_lineMoving && _hasSyncedTimestamps);

      if (animateVideo &&
          _wordSync &&
          _scriptMode != 'original' &&
          !_scriptWordCache.containsKey(_scriptMode)) {
        _exportState.value = (
          progress: _exportState.value.progress,
          status: 'Transliterating words...',
        );
        try {
          _scriptWordCache[_scriptMode] =
              await LyricsScriptService.instance.convertWordLists(
            trackId: widget.track.id,
            rawWordLists: [
              for (final l in widget.allLyrics)
                [for (final w in l.words) w.text],
            ],
            mode: _scriptMode,
          );
        } catch (_) {}
      }

      final isMobilePlatform = PlatformHelper.isAndroid || PlatformHelper.isIOS;
      final fileName = '${_safeFileStem()}_lyrics_${_exportStamp()}.mp4';
      final String outPath;
      if (share || isMobilePlatform) {
        final dir = await getTemporaryDirectory();
        outPath =
            '${dir.path}${PlatformHelper.pathSeparator}export_${DateTime.now().millisecondsSinceEpoch}_$fileName';
      } else {
        final picked = await FilePicker.platform.saveFile(
          dialogTitle: 'Export Lyrics Video (MP4)',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: const ['mp4'],
        );
        if (picked != null) {
          outPath = picked;
        } else {
          final dir = await getDownloadsDirectory() ??
              await getApplicationDocumentsDirectory();
          outPath = '${dir.path}${PlatformHelper.pathSeparator}$fileName';
        }
      }

      if (animateVideo) {
        final fps = _videoQuality.fps;

        final cardBox =
            _cardKey.currentContext?.findRenderObject() as RenderBox?;
        final lyricsBox =
            _lyricsBoxKey.currentContext?.findRenderObject() as RenderBox?;
        if (cardBox == null || !cardBox.hasSize) return;
        final cardSz = cardBox.size;
        final shortEdge =
            cardSz.width < cardSz.height ? cardSz.width : cardSz.height;
        final pixelRatio = shortEdge > 0
            ? (_videoQuality.targetShortEdge / shortEdge).clamp(1.5, 4.5)
            : 2.0;

        double normLeft = 0.06;
        double normTop = 0.25;
        double normWidth = 0.88;
        double normHeight = 0.50;
        if (lyricsBox != null &&
            lyricsBox.hasSize &&
            cardSz.width > 0 &&
            cardSz.height > 0) {
          final topLeft =
              lyricsBox.localToGlobal(Offset.zero, ancestor: cardBox);
          final bottomRight = lyricsBox.localToGlobal(
            Offset(lyricsBox.size.width, lyricsBox.size.height),
            ancestor: cardBox,
          );
          final actualW = (bottomRight.dx - topLeft.dx).abs();
          final actualH = (bottomRight.dy - topLeft.dy).abs();
          normLeft = (topLeft.dx / cardSz.width).clamp(0.0, 0.9);
          normTop = (topLeft.dy / cardSz.height).clamp(0.0, 0.9);
          normWidth = (actualW / cardSz.width).clamp(0.1, 1.0 - normLeft);
          normHeight = (actualH / cardSz.height).clamp(0.1, 1.0 - normTop);
        }

        if (mounted) {
          _exportState.value =
              (progress: null, status: 'Capturing background frame...');
          setState(() {
            _bleedEdgesForVideo = true;
            _hideLyricsForBgCapture = true;
          });
          await WidgetsBinding.instance.endOfFrame;
        }

        final bgBytes = await _capturePng(pixelRatio: pixelRatio);
        if (mounted) {
          setState(() {
            _bleedEdgesForVideo = false;
            _hideLyricsForBgCapture = false;
          });
        }
        if (bgBytes == null) return;

        final fgColor = _effectiveTextColor();
        final isMonolith = _style == LyricsCardStyle.monolith;
        final themeBaseStyle =
            mounted ? Theme.of(context).textTheme.bodyMedium : null;
        final effectiveFont = _fontFamily ??
            (isMonolith ? 'LexendDeca' : themeBaseStyle?.fontFamily);
        final lyricsScale = _tfFor('lyrics').scale;
        // Unified offscreen Flutter PictureRecorder + Canvas + TextPainter pipeline
        // for both Mobile and Desktop: 100% pixel-identical to preview (custom fonts,
        // exact colors, Curves.easeOutBack, word-sync Color.lerp), zero VSync wait,
        // zero per-frame re-blurring, and stationary frame reuse.
        final codec = await ui.instantiateImageCodec(bgBytes);
        final int bgWidth;
        final int bgHeight;
        final Uint8List? bgRgba;
        try {
          final bgImage = (await codec.getNextFrame()).image;
          try {
            bgWidth = bgImage.width;
            bgHeight = bgImage.height;
            bgRgba =
                (await bgImage.toByteData(format: ui.ImageByteFormat.rawRgba))
                    ?.buffer
                    .asUint8List();
          } finally {
            bgImage.dispose();
          }
        } finally {
          codec.dispose();
        }
        if (bgRgba == null) return;
        final totalMs = dur.inMilliseconds.clamp(1500, 120000);
        final frameCount =
            ((totalMs / 1000.0) * fps).round().clamp(fps, fps * 120);
        final useWordSync = _wordSync && _hasAnyWordSync;
        final useLineMoving = _lineMoving && _hasSyncedTimestamps;

        int activeLineAt(Duration t) {
          var idx = _startIndex.clamp(0, widget.allLyrics.length - 1);
          for (var k = _startIndex; k < widget.allLyrics.length; k++) {
            if (widget.allLyrics[k].timestamp <= t) {
              idx = k;
            } else {
              break;
            }
          }
          return idx;
        }

        await exportAnimatedLyricsVideoImpl(
          width: bgWidth,
          height: bgHeight,
          fps: fps,
          frameCount: frameCount,
          bitRate: _videoQuality.bitRate,
          shouldReusePreviousFrame: (useLineMoving && !useWordSync)
              ? (frameIndex) {
                  if (frameIndex <= 0) return false;
                  final curT = start +
                      Duration(
                          milliseconds: ((frameIndex * 1000) / fps).round());
                  final prevT = start +
                      Duration(
                          milliseconds:
                              (((frameIndex - 1) * 1000) / fps).round());
                  final curIdx = activeLineAt(curT);
                  final prevIdx = activeLineAt(prevT);
                  if (curIdx != prevIdx) return false;
                  if (curIdx == _startIndex) return true;
                  final sinceMs = (curT - widget.allLyrics[curIdx].timestamp)
                      .inMilliseconds;
                  return sinceMs > 460;
                }
              : null,
          renderFrameRgba: (frameIndex) {
            final curT = start +
                Duration(milliseconds: ((frameIndex * 1000) / fps).round());
            return _renderOffscreenCardFrameRgba(
              bgRgba: bgRgba!,
              bgWidth: bgWidth,
              bgHeight: bgHeight,
              curTime: curT,
              normLeft: normLeft,
              normTop: normTop,
              normWidth: normWidth,
              normHeight: normHeight,
              fontSizePx: _fontSize * lyricsScale * pixelRatio,
              fgColor: fgColor,
              fontFamily: effectiveFont,
              themeBaseStyle: themeBaseStyle,
              wordSync: useWordSync,
              lineMoving: useLineMoving,
              pixelRatio: pixelRatio,
            );
          },
          audioSource: audioSource,
          start: start,
          duration: dur,
          outputPath: outPath,
          onProgress: (progress, status) {
            if (!mounted) return;
            _exportState.value = (
              progress: progress > 0 ? progress : null,
              status: status,
            );
          },
        );
      } else {
        if (mounted) {
          _exportState.value =
              (progress: null, status: 'Rendering card frame...');
          setState(() => _bleedEdgesForVideo = true);
          await WidgetsBinding.instance.endOfFrame;
        }

        final bytes = await _capturePng(pixelRatio: 3.0);
        if (mounted) {
          setState(() => _bleedEdgesForVideo = false);
        }
        if (bytes == null) return;

        if (mounted) {
          _exportState.value = (progress: null, status: 'Starting FFmpeg...');
        }

        await exportLyricsVideoImpl(
          pngBytes: bytes,
          audioSource: audioSource,
          start: start,
          duration: dur,
          outputPath: outPath,
          onProgress: (progress, status) {
            if (!mounted) return;
            _exportState.value = (
              progress: progress > 0 ? progress : null,
              status: status,
            );
          },
        );
      }
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(outPath, mimeType: 'video/mp4')],
            text: '${widget.track.title} - ${widget.track.artist}',
            sharePositionOrigin: _shareOrigin(),
          ),
        );
      } else if (isMobilePlatform) {
        final mp4Bytes =
            Uint8List.fromList(await PlatformHelper.readBytesFile(outPath));
        PlatformHelper.deleteFile(outPath);
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'Save Lyrics Video (MP4)',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: const ['mp4'],
          bytes: mp4Bytes,
        );
        if (savedPath != null && mounted) {
          AppToast.show(context, 'Saved video to $savedPath');
        }
      } else if (mounted) {
        AppToast.show(context, 'Exported video to $outPath');
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Video export failed: $e', isError: true);
      }
    } finally {
      _animElapsed.value = null;
      _exportState.value = (progress: null, status: null);
      if (mounted) {
        setState(() {
          _exportingVideo = false;
          _bleedEdgesForVideo = false;
          _hideLyricsForBgCapture = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isAppDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.viewPaddingOf(context).top;
    final sheetBg =
        isAppDark ? const Color(0xFF121318) : const Color(0xFFF6F7FA);
    final totalLines = widget.allLyrics.length;

    final fontOptions = <({String label, String? family})>[
      (label: 'Auto', family: null),
      for (final f in SettingsService.builtInFonts)
        if (f.family != null && f.family!.isNotEmpty)
          (label: f.label, family: f.family),
      for (final c in settings.customFonts) (label: c.name, family: c.family),
    ];

    return Material(
      color: sheetBg,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: MediaQuery.sizeOf(context).height,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            physics: _isDraggingElement
                ? const NeverScrollableScrollPhysics()
                : null,
            padding: EdgeInsets.fromLTRB(
              18,
              topPad > 0 ? topPad + 8 : 14,
              18,
              22,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: (isAppDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const Text(
                      'Lyrics Card',
                      style:
                          TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    if (_isVideoMode &&
                        ((_wordSync && _hasAnyWordSync) ||
                            (_lineMoving && _hasSyncedTimestamps)))
                      TextButton.icon(
                        onPressed: _exportingVideo ? null : _toggleAnimPreview,
                        icon: Icon(
                          _previewingAnim
                              ? Icons.stop_circle_outlined
                              : Icons.play_circle_outline_rounded,
                          size: 18,
                        ),
                        label: Text(_previewingAnim ? 'Stop' : 'Preview'),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Export Mode Switch (Image vs Video; video disabled on Web)
                if (!kIsWeb) ...[
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        icon: Icon(Icons.image_outlined, size: 17),
                        label: Text('Image'),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        icon: Icon(Icons.movie_creation_outlined, size: 17),
                        label: Text('Video'),
                      ),
                    ],
                    selected: {_isVideoMode},
                    onSelectionChanged: (_exportingImage || _exportingVideo)
                        ? null
                        : (sel) {
                            final next = sel.first;
                            if (!next && _previewingAnim) {
                              _toggleAnimPreview();
                            }
                            setState(() {
                              _isVideoMode = next;
                              if (!next || !_lineMoving) {
                                _lineCount = _lineCount.clamp(1, 6);
                              }
                            });
                          },
                  ),
                  const SizedBox(height: 14),
                ],

                // Live Preview
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: _aspect == LyricsCardAspect.story ? 245 : 380,
                    ),
                    child: RepaintBoundary(
                      key: _cardKey,
                      child: _buildPreviewCard(context),
                    ),
                  ),
                ),
                if (_selectedElementId != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text(
                              _elementLabels[_selectedElementId] ?? 'Element',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Slider(
                                value: _tfFor(_selectedElementId!).scale.clamp(
                                      0.4,
                                      _selectedElementId == 'cover'
                                          ? 12.0
                                          : 6.0,
                                    ),
                                min: 0.4,
                                max: _selectedElementId == 'cover' ? 12.0 : 6.0,
                                onChanged: (v) => setState(
                                  () => _tfFor(_selectedElementId!).scale = v,
                                ),
                              ),
                            ),
                            Text(
                              '${_tfFor(_selectedElementId!).scale.toStringAsFixed(1)}×',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            IconButton(
                              tooltip: 'Reset element',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.restart_alt_rounded,
                                  size: 18),
                              onPressed: () => setState(() {
                                _elementTransforms.remove(_selectedElementId);
                                if (_selectedElementId == 'lyrics') {
                                  _lyricsWidthScale = 1.0;
                                  _lyricsHeightScale = 1.0;
                                } else if (_selectedElementId == 'cover') {
                                  _coverCornerRadius = 12.0;
                                }
                              }),
                            ),
                            IconButton(
                              tooltip: 'Done',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.check_rounded, size: 18),
                              onPressed: () =>
                                  setState(() => _selectedElementId = null),
                            ),
                          ],
                        ),
                        if (_selectedElementId == 'cover')
                          Row(
                            children: [
                              const SizedBox(
                                width: 58,
                                child: Text('Corners',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600)),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _coverCornerRadius.clamp(0.0, 48.0),
                                  min: 0.0,
                                  max: 48.0,
                                  onChanged: (v) =>
                                      setState(() => _coverCornerRadius = v),
                                ),
                              ),
                              Text(
                                '${_coverCornerRadius.round()}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        if (_selectedElementId == 'lyrics') ...[
                          Row(
                            children: [
                              const SizedBox(
                                width: 52,
                                child: Text('Width',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600)),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _lyricsWidthScale.clamp(0.55, 1.45),
                                  min: 0.55,
                                  max: 1.45,
                                  onChanged: (v) =>
                                      setState(() => _lyricsWidthScale = v),
                                ),
                              ),
                              Text(
                                '${(_lyricsWidthScale * 100).round()}%',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              const SizedBox(
                                width: 52,
                                child: Text('Height',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600)),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _lyricsHeightScale.clamp(0.60, 1.80),
                                  min: 0.60,
                                  max: 1.80,
                                  onChanged: (v) =>
                                      setState(() => _lyricsHeightScale = v),
                                ),
                              ),
                              Text(
                                '${(_lyricsHeightScale * 100).round()}%',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ] else if (_hasAnyCustomLayout) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _elementTransforms.clear();
                        _lyricsWidthScale = 1.0;
                        _lyricsHeightScale = 1.0;
                      }),
                      icon: const Icon(Icons.restart_alt_rounded, size: 16),
                      label: const Text('Reset Layout',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                // Lyrics Selection & Line Count
                Row(
                  children: [
                    const Text('Lyrics Range',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Previous line',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: _startIndex > 0
                          ? () => setState(() => _startIndex--)
                          : null,
                    ),
                    TextButton.icon(
                      onPressed: totalLines > 0 ? _pickStartingLine : null,
                      icon: const Icon(Icons.format_list_numbered_rounded,
                          size: 16),
                      label: Text('Line ${_startIndex + 1}'),
                    ),
                    IconButton(
                      tooltip: 'Next line',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: _startIndex + 1 < totalLines
                          ? () => setState(() => _startIndex++)
                          : null,
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Fewer lines',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline, size: 19),
                      onPressed: _lineCount > 1
                          ? () => setState(() => _lineCount--)
                          : null,
                    ),
                    Text('$_lineCount',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(
                      tooltip: 'More lines',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_circle_outline, size: 19),
                      onPressed: _lineCount <
                                  ((_isVideoMode && _lineMoving) ? 15 : 6) &&
                              _startIndex + _lineCount < totalLines
                          ? () => setState(() => _lineCount++)
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Consolidated Dropdowns: Style + Ratio
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<LyricsCardStyle>(
                        initialValue: _style,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Style',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                        items: [
                          for (final st in LyricsCardStyle.values)
                            DropdownMenuItem(value: st, child: Text(st.label)),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _style = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<LyricsCardAspect>(
                        initialValue: _aspect,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Ratio',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                        items: [
                          for (final ar in LyricsCardAspect.values)
                            DropdownMenuItem(value: ar, child: Text(ar.label)),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              _aspect = v;
                              _elementTransforms.clear();
                              _lyricsWidthScale = 1.0;
                              _lyricsHeightScale = 1.0;
                              _selectedElementId = null;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Consolidated Dropdowns: Script + Font
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _scriptMode,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Script',
                          isDense: true,
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          suffixIcon: _scriptLoading
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  ),
                                )
                              : null,
                        ),
                        items: [
                          for (final m in LyricsScriptService.modes)
                            DropdownMenuItem(
                              value: m.id,
                              child: Text(m.label,
                                  overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) _setScriptMode(v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        initialValue:
                            fontOptions.any((o) => o.family == _fontFamily)
                                ? _fontFamily
                                : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Font',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                        items: [
                          for (final opt in fontOptions)
                            DropdownMenuItem<String?>(
                              value: opt.family,
                              child: Text(
                                opt.label,
                                overflow: TextOverflow.ellipsis,
                                style: opt.family != null
                                    ? TextStyle(fontFamily: opt.family)
                                    : null,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _fontFamily = v),
                      ),
                    ),
                  ],
                ),

                if (_isVideoMode) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<LyricsVideoQuality>(
                          initialValue: _videoQuality,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Video Quality',
                            isDense: true,
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                          ),
                          items: [
                            for (final q in LyricsVideoQuality.values)
                              DropdownMenuItem(value: q, child: Text(q.label)),
                          ],
                          onChanged: (_exportingVideo || _exportingImage)
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setState(() => _videoQuality = v);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                  if (_hasAnyWordSync || _hasSyncedTimestamps) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_hasAnyWordSync)
                          FilterChip(
                            tooltip: 'Renders frame-by-frame (slower export)',
                            label: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Word Sync'),
                                SizedBox(width: 4),
                                Text(
                                  '· Slower',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: Colors.amber,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            selected: _wordSync,
                            onSelected: (v) => setState(() => _wordSync = v),
                          ),
                        if (_hasSyncedTimestamps)
                          FilterChip(
                            tooltip: 'Renders frame-by-frame (slower export)',
                            label: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Line Motion'),
                                SizedBox(width: 5),
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 14,
                                  color: Colors.amber,
                                ),
                                SizedBox(width: 2),
                                Text(
                                  'Slower',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: Colors.amber,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            selected: _lineMoving,
                            onSelected: (v) => setState(() {
                              _lineMoving = v;
                              if (!v) _lineCount = _lineCount.clamp(1, 6);
                            }),
                          ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 6),

                // Expandable Advanced Customization
                Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: const Text(
                      'Customize Card',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    children: [
                      Row(
                        children: [
                          const SizedBox(
                            width: 68,
                            child: Text('Text Size',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                          Expanded(
                            child: Slider(
                              value: _fontSize,
                              min: 14,
                              max: 28,
                              divisions: 14,
                              onChanged: (v) => setState(() => _fontSize = v),
                            ),
                          ),
                          Text('${_fontSize.round()}',
                              style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                      if (_curvedEdges)
                        Row(
                          children: [
                            const SizedBox(
                              width: 68,
                              child: Text('Corners',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                            ),
                            Expanded(
                              child: Slider(
                                value: _cornerRadius,
                                min: 0,
                                max: 32,
                                divisions: 16,
                                onChanged: (v) =>
                                    setState(() => _cornerRadius = v),
                              ),
                            ),
                            Text('${_cornerRadius.round()}',
                                style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      _buildColorSwatchRow(
                        label: 'Text Color',
                        selected: _customTextColor,
                        defaultColor: _effectiveTextColor(),
                        presets: const [
                          Colors.white,
                          Colors.black,
                          Color(0xFFF5E6C8),
                          Color(0xFFFFD54F),
                          Color(0xFF80DEEA),
                          Color(0xFFF48FB1),
                        ],
                        onChanged: (c) => setState(() => _customTextColor = c),
                      ),
                      if (_style == LyricsCardStyle.fullCoverArt)
                        _buildColorSwatchRow(
                          label: 'Backfill',
                          selected: _customBackfillColor,
                          defaultColor:
                              _effectiveBackfillColor() ?? Colors.white,
                          presets: const [
                            Colors.white,
                            Colors.black,
                            Color(0xFFF5E6C8),
                            Color(0xFFFFEB3B),
                            Color(0xFFB2DFDB),
                            Color(0xFF1E222A),
                          ],
                          onChanged: (c) =>
                              setState(() => _customBackfillColor = c),
                        ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilterChip(
                              label: const Text('Curved Edges'),
                              selected: _curvedEdges,
                              onSelected: (v) => setState(() {
                                _curvedEdges = v;
                                if (v && _cornerRadius == 0) {
                                  _cornerRadius = 20.0;
                                }
                              }),
                            ),
                            FilterChip(
                              label: const Text('Dark Card'),
                              selected: _darkCard,
                              onSelected: (v) => setState(() => _darkCard = v),
                            ),
                            FilterChip(
                              label: const Text('Cover Art'),
                              selected: _showCover,
                              onSelected: (v) => setState(() => _showCover = v),
                            ),
                            FilterChip(
                              label: const Text('Center Text'),
                              selected: _centered,
                              onSelected: (v) => setState(() => _centered = v),
                            ),
                            FilterChip(
                              label: const Text('Extra Bold'),
                              selected: _extraBold,
                              onSelected: (v) => setState(() => _extraBold = v),
                            ),
                            FilterChip(
                              label: const Text('Quotes'),
                              selected: _showQuotes,
                              onSelected: (v) =>
                                  setState(() => _showQuotes = v),
                            ),
                            FilterChip(
                              label: const Text('Timestamp'),
                              selected: _showTimestamp,
                              onSelected: (v) =>
                                  setState(() => _showTimestamp = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.title_rounded, size: 16),
                              label: const Text('Add Text'),
                              onPressed: _addTextOverlayDialog,
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.emoji_emotions_outlined,
                                  size: 16),
                              label: const Text('Add Emoji'),
                              onPressed: _addEmojiOverlaySheet,
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.sticky_note_2_outlined,
                                  size: 16),
                              label: const Text('Add Sticker'),
                              onPressed: _addStickerOverlay,
                            ),
                          ],
                        ),
                      ),
                      if (_overlays.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        if (_selectedOverlayId != null)
                          () {
                            final idx = _overlays
                                .indexWhere((o) => o.id == _selectedOverlayId);
                            if (idx < 0) return const SizedBox.shrink();
                            final ov = _overlays[idx];
                            return Row(
                              children: [
                                const SizedBox(
                                  width: 68,
                                  child: Text('Size',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600)),
                                ),
                                Expanded(
                                  child: Slider(
                                    value: ov.scale.clamp(0.4, 4.0),
                                    min: 0.4,
                                    max: 4.0,
                                    onChanged: (v) =>
                                        setState(() => ov.scale = v),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove selected',
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18),
                                  onPressed: () => setState(() {
                                    _overlays.removeAt(idx);
                                    _selectedOverlayId = null;
                                  }),
                                ),
                              ],
                            );
                          }(),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final ov in _overlays)
                                InputChip(
                                  label: Text(
                                    ov.isImage ? 'Sticker' : ov.content,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  selected: _selectedOverlayId == ov.id,
                                  onSelected: (_) => setState(
                                      () => _selectedOverlayId = ov.id),
                                  onDeleted: () => setState(() {
                                    _overlays.removeWhere((o) => o.id == ov.id);
                                    if (_selectedOverlayId == ov.id) {
                                      _selectedOverlayId = null;
                                    }
                                  }),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                if (_isVideoMode && _exportingVideo) ...[
                  ValueListenableBuilder<({double? progress, String? status})>(
                    valueListenable: _exportState,
                    builder: (_, st, __) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                st.status ?? 'Encoding MP4...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (st.progress != null)
                              Text(
                                '${(st.progress! * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: st.progress,
                            minHeight: 6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Export Actions (dependent on Image vs Video mode; Direct Share primary, Save secondary)
                if (!_isVideoMode)
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          onPressed: (_exportingImage || _exportingVideo)
                              ? null
                              : () => _exportImage(share: true),
                          icon: _exportingImage
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.share_rounded),
                          label: const Text('Share Image'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          onPressed: (_exportingImage || _exportingVideo)
                              ? null
                              : () => _exportImage(share: false),
                          icon: const Icon(Icons.save_alt_rounded, size: 17),
                          label: const Text('Save PNG'),
                        ),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          onPressed: (_exportingImage || _exportingVideo)
                              ? null
                              : () => _exportVideo(share: true),
                          icon: _exportingVideo
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.share_rounded),
                          label: _exportingVideo
                              ? ValueListenableBuilder<
                                  ({double? progress, String? status})>(
                                  valueListenable: _exportState,
                                  builder: (_, st, __) => Text(
                                    st.progress != null
                                        ? 'Sharing ${(st.progress! * 100).round()}%'
                                        : 'Preparing...',
                                  ),
                                )
                              : const Text('Share MP4'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          onPressed: (_exportingImage || _exportingVideo)
                              ? null
                              : () => _exportVideo(share: false),
                          icon: const Icon(Icons.download_outlined, size: 17),
                          label: const Text('Save MP4'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewCard(BuildContext context) {
    final track = widget.track;
    final artUrl = _hdArtworkUrl ?? track.displayImage;
    final lines = _selectedTexts;
    final firstLine = _selectedLines.firstOrNull;

    return ArtworkTheme(
      imageUrl: artUrl,
      enabled: true,
      builder: (context, scheme) {
        final fg = _effectiveTextColor();
        final chromeFg = _style == LyricsCardStyle.fullCoverArt
            ? (_darkCard ? Colors.white : const Color(0xFF101216))
            : fg;
        final muted = chromeFg.withValues(alpha: 0.68);
        final isMonolith = _style == LyricsCardStyle.monolith;
        final radius = _curvedEdges
            ? (isMonolith && _cornerRadius == 20.0 ? 0.0 : _cornerRadius)
            : 0.0;
        final effectiveFont = _fontFamily ?? (isMonolith ? 'LexendDeca' : null);

        final BoxDecoration decoration;
        switch (_style) {
          case LyricsCardStyle.gradient:
            decoration = BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _darkCard
                    ? [
                        Color.alphaBlend(
                          scheme.primary.withValues(alpha: 0.45),
                          const Color(0xFF0E1016),
                        ),
                        Color.alphaBlend(
                          scheme.tertiary.withValues(alpha: 0.32),
                          const Color(0xFF090A0F),
                        ),
                      ]
                    : [
                        Color.alphaBlend(
                          scheme.primary.withValues(alpha: 0.22),
                          const Color(0xFFF6F7FA),
                        ),
                        Color.alphaBlend(
                          scheme.secondary.withValues(alpha: 0.16),
                          const Color(0xFFEBEEF4),
                        ),
                      ],
              ),
            );
          case LyricsCardStyle.glass:
            decoration = BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color: (_darkCard ? Colors.black : Colors.white)
                  .withValues(alpha: 0.48),
              border: Border.all(
                color: (_darkCard ? Colors.white : Colors.black)
                    .withValues(alpha: 0.16),
                width: 1,
              ),
            );
          case LyricsCardStyle.blur:
            decoration = BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color: (_darkCard
                      ? const Color(0xFF0D0E12)
                      : const Color(0xFFF6F7FA))
                  .withValues(alpha: 0.42),
            );
          case LyricsCardStyle.monolith:
            decoration = BoxDecoration(
              color: _darkCard ? Colors.black : Colors.white,
              border: Border.all(
                color: MonolithTheme.border(_darkCard),
                width: 1.4,
              ),
            );
          case LyricsCardStyle.minimal:
            decoration = BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color:
                  _darkCard ? const Color(0xFF16181F) : const Color(0xFFFFFFFF),
              border: Border.all(
                color: (_darkCard ? Colors.white : Colors.black)
                    .withValues(alpha: 0.08),
              ),
            );
          case LyricsCardStyle.fullCoverArt:
            decoration = BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.08),
                  Colors.black.withValues(alpha: 0.35),
                ],
              ),
            );
        }

        Widget lyricsArea = _wrapEditableElement(
          'lyrics',
          KeyedSubtree(
            key: _lyricsBoxKey,
            child: Opacity(
              opacity: _hideLyricsForBgCapture ? 0.0 : 1.0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final baseW = constraints.hasBoundedWidth
                      ? constraints.maxWidth
                      : 336.0;
                  final targetW =
                      (baseW * _lyricsWidthScale).clamp(110.0, 360.0);
                  final autoPad = (8.0 * _lyricsHeightScale).clamp(2.0, 26.0);
                  return SizedBox(
                    width:
                        (_lyricsWidthScale - 1.0).abs() > 0.01 ? targetW : null,
                    child: ValueListenableBuilder<Duration?>(
                      valueListenable: _animElapsed,
                      builder: (_, elapsed, __) {
                        final startTime = firstLine?.timestamp ?? Duration.zero;
                        final currentTime = (_isVideoMode && elapsed != null)
                            ? startTime + elapsed
                            : null;

                        if (_isVideoMode &&
                            _lineMoving &&
                            _hasSyncedTimestamps) {
                          return _buildLineMovingViewport(
                            fg: fg,
                            effectiveFont: effectiveFont,
                            currentTime: currentTime ?? startTime,
                            isAnimating: currentTime != null,
                          );
                        }

                        return Column(
                          crossAxisAlignment: _centered
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: i < lines.length - 1 ? autoPad : 0,
                                ),
                                child: _buildLyricLineText(
                                  lineIndex: _startIndex + i,
                                  displayText: _showQuotes
                                      ? '${i == 0 ? '“' : ''}${lines[i]}${i == lines.length - 1 ? '”' : ''}'
                                      : lines[i],
                                  fg: fg,
                                  effectiveFont: effectiveFont,
                                  currentTime: currentTime,
                                  isActiveLine: true,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
          alignment: _centered ? Alignment.center : Alignment.centerLeft,
        );

        final watermarkWidget = _wrapEditableElement(
          'watermark',
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(isMonolith ? 0 : 4),
                child: Image.asset(
                  'assets/icon.png',
                  width: 15,
                  height: 15,
                  color: muted,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                isMonolith ? 'BEATBOSS' : 'BeatBoss',
                style: TextStyle(
                  fontFamily: effectiveFont,
                  color: muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: isMonolith ? 1.2 : 0.2,
                ),
              ),
              if (_showTimestamp && firstLine != null) ...[
                Text(
                  '  ·  ${_fmtTime(firstLine.timestamp)}',
                  style: TextStyle(
                    fontFamily: effectiveFont,
                    color: muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        );

        final Widget inner;
        final coverRadius = isMonolith ? 0.0 : _coverCornerRadius;
        if (_style == LyricsCardStyle.fullCoverArt) {
          final footerBg = _darkCard
              ? const Color(0xFF141210).withValues(alpha: 0.92)
              : const Color(0xFFF3F1EE).withValues(alpha: 0.94);
          inner = Column(
            mainAxisSize:
                _aspect.ratio == null ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_aspect.ratio != null)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                    child: Align(
                      alignment:
                          _centered ? Alignment.center : Alignment.bottomLeft,
                      child: lyricsArea,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 56, 20, 20),
                  child: Align(
                    alignment:
                        _centered ? Alignment.center : Alignment.bottomLeft,
                    child: lyricsArea,
                  ),
                ),
              Container(
                color: footerBg,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _wrapEditableElement(
                        'title',
                        Text(
                          '${track.artist}, "${track.title}"',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: effectiveFont,
                            color: chromeFg,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                    const SizedBox(width: 10),
                    watermarkWidget,
                  ],
                ),
              ),
            ],
          );
        } else if (_aspect == LyricsCardAspect.story) {
          // 9:16 Player-like Portrait Layout: Top 1/3+ cover art & title, bottom lyrics
          inner = Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_showCover && artUrl.isNotEmpty) ...[
                        _wrapEditableElement(
                          'cover',
                          ClipRRect(
                            borderRadius: BorderRadius.circular(coverRadius),
                            child: AppArtworkImage(
                              imageUrl: artUrl,
                              width: 96,
                              height: 96,
                              fit: BoxFit.cover,
                              memCacheWidth: 1024,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _wrapEditableElement(
                        'title',
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isMonolith
                                  ? track.title.toUpperCase()
                                  : track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: effectiveFont,
                                color: fg,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: effectiveFont,
                                color: muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: Align(
                    alignment:
                        _centered ? Alignment.center : Alignment.centerLeft,
                    child: lyricsArea,
                  ),
                ),
                const SizedBox(height: 10),
                watermarkWidget,
              ],
            ),
          );
        } else if (_aspect == LyricsCardAspect.wide) {
          // 16:9 Player-like Landscape Layout: LHS cover art & info, RHS lyrics
          inner = Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_showCover && artUrl.isNotEmpty) ...[
                        _wrapEditableElement(
                          'cover',
                          ClipRRect(
                            borderRadius: BorderRadius.circular(coverRadius),
                            child: AppArtworkImage(
                              imageUrl: artUrl,
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                              memCacheWidth: 1024,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      _wrapEditableElement(
                        'title',
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isMonolith
                                  ? track.title.toUpperCase()
                                  : track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: effectiveFont,
                                color: fg,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: effectiveFont,
                                color: muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        alignment: Alignment.centerLeft,
                      ),
                      const Spacer(),
                      watermarkWidget,
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  flex: 6,
                  child: Align(
                    alignment:
                        _centered ? Alignment.center : Alignment.centerLeft,
                    child: lyricsArea,
                  ),
                ),
              ],
            ),
          );
        } else {
          inner = Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize:
                  _aspect.ratio == null ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: _centered
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                // Track header
                Row(
                  mainAxisAlignment: _centered
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    if (_showCover && artUrl.isNotEmpty) ...[
                      _wrapEditableElement(
                        'cover',
                        ClipRRect(
                          borderRadius: BorderRadius.circular(coverRadius),
                          child: AppArtworkImage(
                            imageUrl: artUrl,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            memCacheWidth: 1024,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Flexible(
                      child: _wrapEditableElement(
                        'title',
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isMonolith
                                  ? track.title.toUpperCase()
                                  : track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: effectiveFont,
                                color: fg,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: effectiveFont,
                                color: muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                lyricsArea,
                const SizedBox(height: 14),
                watermarkWidget,
              ],
            ),
          );
        }

        Widget cardBody = Stack(
          fit: _aspect.ratio == null ? StackFit.loose : StackFit.expand,
          children: [
            if (_style == LyricsCardStyle.fullCoverArt && artUrl.isNotEmpty)
              Positioned.fill(
                child: AppArtworkImage(
                  imageUrl: artUrl,
                  fit: BoxFit.cover,
                  memCacheWidth: 1024,
                ),
              ),
            if ((_style == LyricsCardStyle.blur ||
                    _style == LyricsCardStyle.glass) &&
                artUrl.isNotEmpty)
              Positioned.fill(
                child: RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 28,
                      sigmaY: 28,
                      tileMode: TileMode.mirror,
                    ),
                    child: Opacity(
                      opacity: _style == LyricsCardStyle.blur ? 0.65 : 0.42,
                      child: AppArtworkImage(
                        imageUrl: artUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 160,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: RepaintBoundary(
                child: DecoratedBox(decoration: decoration),
              ),
            ),
            inner,
            if (_overlays.isNotEmpty)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final h = constraints.maxHeight;
                    return Stack(
                      children: [
                        for (final ov in _overlays)
                          _buildCardOverlayItem(
                            ov: ov,
                            cardW: w,
                            cardH: h,
                            fg: fg,
                            effectiveFont: effectiveFont,
                            isMonolith: isMonolith,
                          ),
                      ],
                    );
                  },
                ),
              ),
          ],
        );

        final clippedCard = ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: cardBody,
        );

        if (_bleedEdgesForVideo && radius > 0) {
          // MP4 (yuv420p) has no alpha channel, so bleed the card's colors/art
          // into the outer corners outside ClipRRect instead of black edges.
          cardBody = Stack(
            fit: _aspect.ratio == null ? StackFit.loose : StackFit.expand,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _darkCard
                          ? [
                              Color.alphaBlend(
                                scheme.primary.withValues(alpha: 0.55),
                                const Color(0xFF0E1016),
                              ),
                              Color.alphaBlend(
                                scheme.tertiary.withValues(alpha: 0.42),
                                const Color(0xFF090A0F),
                              ),
                            ]
                          : [
                              Color.alphaBlend(
                                scheme.primary.withValues(alpha: 0.28),
                                const Color(0xFFF6F7FA),
                              ),
                              Color.alphaBlend(
                                scheme.secondary.withValues(alpha: 0.22),
                                const Color(0xFFEBEEF4),
                              ),
                            ],
                    ),
                  ),
                ),
              ),
              if (artUrl.isNotEmpty)
                Positioned.fill(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 32,
                      sigmaY: 32,
                      tileMode: TileMode.mirror,
                    ),
                    child: Opacity(
                      opacity: _style == LyricsCardStyle.minimal ? 0.22 : 0.48,
                      child: AppArtworkImage(
                        imageUrl: artUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 160,
                      ),
                    ),
                  ),
                ),
              clippedCard,
            ],
          );
        } else {
          cardBody = clippedCard;
        }

        if (_aspect.ratio != null) {
          return AspectRatio(aspectRatio: _aspect.ratio!, child: cardBody);
        }
        return cardBody;
      },
    );
  }

  Widget _buildLyricLineText({
    required int lineIndex,
    required String displayText,
    required Color fg,
    required String? effectiveFont,
    required Duration? currentTime,
    required bool isActiveLine,
  }) {
    final baseStyle = TextStyle(
      fontFamily: effectiveFont,
      color: isActiveLine ? fg : fg.withValues(alpha: 0.45),
      backgroundColor: _effectiveBackfillColor(),
      fontSize: _fontSize,
      height: (1.32 * (0.85 + 0.15 * _lyricsHeightScale)).clamp(1.08, 1.65),
      fontWeight: _extraBold ? FontWeight.w800 : FontWeight.w600,
    );

    final line = (lineIndex >= 0 && lineIndex < widget.allLyrics.length)
        ? widget.allLyrics[lineIndex]
        : null;

    if (!_wordSync ||
        currentTime == null ||
        line == null ||
        !line.hasWordSync ||
        !isActiveLine) {
      return Text(
        displayText,
        textAlign: _centered ? TextAlign.center : TextAlign.left,
        maxLines: _lineMoving ? 2 : null,
        overflow: _lineMoving ? TextOverflow.ellipsis : TextOverflow.visible,
        style: baseStyle,
      );
    }

    final words = line.words;
    final transList = _scriptWordCache[_scriptMode];
    final transWords = (_scriptMode != 'original' &&
            transList != null &&
            lineIndex < transList.length &&
            transList[lineIndex].length == words.length)
        ? transList[lineIndex]
        : null;

    return Text.rich(
      TextSpan(
        children: [
          for (var w = 0; w < words.length; w++)
            () {
              final wStart = words[w].start;
              final wEnd = words[w].end ??
                  (w + 1 < words.length
                      ? words[w + 1].start
                      : (line.endTimestamp ??
                          wStart + const Duration(milliseconds: 450)));
              final spanMs = (wEnd - wStart).inMilliseconds.clamp(1, 60000);
              final double p;
              if (currentTime >= wEnd) {
                p = 1.0;
              } else if (currentTime <= wStart) {
                p = 0.0;
              } else {
                p = ((currentTime - wStart).inMilliseconds / spanMs)
                    .clamp(0.0, 1.0);
              }
              final color = Color.lerp(
                fg.withValues(alpha: 0.36),
                fg,
                Curves.easeOut.transform(p),
              )!;
              return TextSpan(
                text: transWords != null ? transWords[w] : words[w].text,
                style: baseStyle.copyWith(color: color),
              );
            }(),
        ],
      ),
      textAlign: _centered ? TextAlign.center : TextAlign.left,
      maxLines: _lineMoving ? 2 : null,
      overflow: _lineMoving ? TextOverflow.ellipsis : TextOverflow.visible,
    );
  }

  Widget _buildLineMovingViewport({
    required Color fg,
    required String? effectiveFont,
    required Duration currentTime,
    required bool isAnimating,
  }) {
    final total = widget.allLyrics.length;
    final allTexts = _activeLines;
    if (total == 0) return const SizedBox.shrink();

    var activeIdx = _startIndex.clamp(0, total - 1);
    if (isAnimating) {
      for (var i = _startIndex; i < total; i++) {
        if (widget.allLyrics[i].timestamp <= currentTime) {
          activeIdx = i;
        } else {
          break;
        }
      }
    }

    // Smooth, bouncy spring-like glide when transitioning to the new active line
    double virtualPos = activeIdx.toDouble();
    if (isAnimating && activeIdx > _startIndex) {
      final sinceMs =
          (currentTime - widget.allLyrics[activeIdx].timestamp).inMilliseconds;
      final t = (sinceMs / 440.0).clamp(0.0, 1.0);
      final eased = Curves.easeOutBack.transform(t);
      virtualPos = (activeIdx - 1) + eased;
    }

    final isFullCover = _style == LyricsCardStyle.fullCoverArt;
    final slotHeight =
        ((isFullCover ? 58.0 : 68.0) * _lyricsHeightScale).clamp(38.0, 122.0);
    final viewportHeight = ((isFullCover ? 210.0 : 166.0) * _lyricsHeightScale)
        .clamp(100.0, 340.0);
    final minIdx = (activeIdx - 2).clamp(0, total - 1);
    final maxIdx = (activeIdx + 2).clamp(0, total - 1);

    final stack = Stack(
      clipBehavior: isFullCover ? Clip.none : Clip.hardEdge,
      alignment: _centered ? Alignment.center : Alignment.centerLeft,
      children: [
        for (var i = minIdx; i <= maxIdx; i++)
          () {
            final delta = i - virtualPos;
            final dist = delta.abs();
            final opacity = (1.0 - dist * 0.62).clamp(0.0, 1.0);
            final scale = (1.0 - dist * 0.11).clamp(0.82, 1.04);
            final isAct = i == activeIdx;
            final lineText =
                i < allTexts.length ? allTexts[i] : widget.allLyrics[i].text;
            return Transform.translate(
              offset: Offset(0, delta * slotHeight),
              child: Transform.scale(
                scale: scale,
                alignment: _centered ? Alignment.center : Alignment.centerLeft,
                child: Opacity(
                  opacity: opacity,
                  child: _buildLyricLineText(
                    lineIndex: i,
                    displayText:
                        _showQuotes && isAct ? '“$lineText”' : lineText,
                    fg: fg,
                    effectiveFont: effectiveFont,
                    currentTime: isAnimating ? currentTime : null,
                    isActiveLine: isAct,
                  ),
                ),
              ),
            );
          }(),
      ],
    );

    return SizedBox(
      height: viewportHeight,
      width: double.infinity,
      child: isFullCover ? stack : ClipRect(child: stack),
    );
  }

  Widget _buildCardOverlayItem({
    required _CardOverlay ov,
    required double cardW,
    required double cardH,
    required Color fg,
    required String? effectiveFont,
    required bool isMonolith,
  }) {
    final isSelected = _selectedOverlayId == ov.id;
    final x = (ov.normalizedPos.dx * cardW).clamp(0.0, cardW);
    final y = (ov.normalizedPos.dy * cardH).clamp(0.0, cardH);

    Widget content;
    if (ov.isImage) {
      final sz = 64.0 * ov.scale;
      content = ClipRRect(
        borderRadius: BorderRadius.circular(isMonolith ? 0 : 10),
        child: PlatformHelper.buildLocalFileImage(
          ov.content,
          width: sz,
          height: sz,
          fit: BoxFit.contain,
        ),
      );
    } else {
      final textColor = ov.color ?? fg;
      final txt = Text(
        ov.content,
        style: TextStyle(
          fontFamily: effectiveFont,
          color: textColor,
          fontSize: 16 * ov.scale,
          fontWeight: FontWeight.w700,
        ),
      );
      content = ov.pillStyle
          ? Container(
              padding: EdgeInsets.symmetric(
                horizontal: 10 * ov.scale.clamp(0.7, 1.4),
                vertical: 5 * ov.scale.clamp(0.7, 1.4),
              ),
              decoration: BoxDecoration(
                color: (_darkCard ? Colors.black : Colors.white)
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(isMonolith ? 0 : 99),
                border: Border.all(
                  color: textColor.withValues(alpha: 0.28),
                  width: 1,
                ),
              ),
              child: txt,
            )
          : txt;
    }

    if (isSelected) {
      content = Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.primary,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(isMonolith ? 0 : 8),
        ),
        child: content,
      );
    }

    return Positioned(
      left: x,
      top: y,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Listener(
          onPointerDown: (_) {
            if (!_isDraggingElement) {
              setState(() => _isDraggingElement = true);
            }
          },
          onPointerUp: (_) {
            if (_isDraggingElement) {
              setState(() => _isDraggingElement = false);
            }
          },
          onPointerCancel: (_) {
            if (_isDraggingElement) {
              setState(() => _isDraggingElement = false);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _selectedElementId = null;
              _selectedOverlayId = isSelected ? null : ov.id;
            }),
            onScaleStart: (_) {
              _gestureStartScale = ov.scale;
              setState(() {
                _selectedElementId = null;
                _selectedOverlayId = ov.id;
              });
            },
            onScaleUpdate: (details) {
              setState(() {
                _selectedElementId = null;
                _selectedOverlayId = ov.id;
                final nx = (ov.normalizedPos.dx +
                        details.focalPointDelta.dx / cardW.clamp(1, 9999))
                    .clamp(0.06, 0.94);
                final ny = (ov.normalizedPos.dy +
                        details.focalPointDelta.dy / cardH.clamp(1, 9999))
                    .clamp(0.06, 0.94);
                ov.normalizedPos = Offset(nx, ny);
                if ((details.scale - 1.0).abs() > 0.01) {
                  ov.scale =
                      (_gestureStartScale * details.scale).clamp(0.4, 4.0);
                }
              });
            },
            child: content,
          ),
        ),
      ),
    );
  }
}

class _CardOverlay {
  final String id;
  final bool isImage;
  final String content;
  Offset normalizedPos;
  double scale;
  final Color? color;
  final bool pillStyle;

  _CardOverlay({
    required this.id,
    required this.isImage,
    required this.content,
    required this.normalizedPos,
    this.scale = 1.0,
    this.color,
    this.pillStyle = false,
  });
}

class _ElementTransform {
  Offset offset = Offset.zero;
  double scale = 1.0;
}
