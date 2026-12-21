import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/services/mpv_kit_bridge.dart' show PcmFrame, FftFrame;
import 'package:provider/provider.dart';
import 'package:waveforms_audio/waveforms_audio.dart';

import '../../../core/services/audio_player_service.dart';
import '../../../core/services/settings_service.dart';

class VisualizerStyleOption {
  final String id;
  final String label;
  const VisualizerStyleOption(this.id, this.label);
}

/// Real-time audio visualiser backed by `mpv_audio_kit` post-DSP PCM frames
/// and rendered with `waveforms_audio`.
class AudioVisualizerView extends StatefulWidget {
  final double? height;
  final List<Color> colors;
  final Color? inactiveColor;
  final String? styleOverride;
  final AudioMotionPreset motionPreset;
  final bool showWhenOff;

  const AudioVisualizerView({
    super.key,
    this.height,
    this.colors = const [],
    this.inactiveColor,
    this.styleOverride,
    this.motionPreset = AudioMotionPreset.music,
    this.showWhenOff = false,
  });

  static const List<VisualizerStyleOption> styles = [
    VisualizerStyleOption('off', 'Off'),
    VisualizerStyleOption('bars', 'Spectrum Bars'),
    VisualizerStyleOption('upwardBars', 'Upward Bars'),
    VisualizerStyleOption('mirrorSpectrum', 'Mirror Spectrum'),
    VisualizerStyleOption('capsuleBars', 'Capsule Bars'),
    VisualizerStyleOption('dotSpectrum', 'Dot Spectrum'),
    VisualizerStyleOption('wave', 'Wave'),
    VisualizerStyleOption('ribbon', 'Ribbon'),
    VisualizerStyleOption('minimalLine', 'Minimal Line'),
    VisualizerStyleOption('orb', 'Orb'),
    VisualizerStyleOption('liquidOrb', 'Liquid Orb'),
    VisualizerStyleOption('halo', 'Halo'),
    VisualizerStyleOption('pulseRings', 'Pulse Rings'),
    VisualizerStyleOption('voiceBloom', 'Voice Bloom'),
  ];

  static String labelFor(String id) {
    for (final s in styles) {
      if (s.id == id) return s.label;
    }
    return 'Spectrum Bars';
  }

  static VoiceVisualizerStyle buildStyle(
    String id, {
    required List<Color> colors,
    Color? inactiveColor,
  }) {
    switch (id) {
      case 'upwardBars':
        return VoiceVisualizerStyle.upwardBars(
          colors: colors,
          inactiveColor: inactiveColor,
          barCount: 28,
          spacing: 3,
          glow: 0.25,
        );
      case 'mirrorSpectrum':
        return VoiceVisualizerStyle.mirrorSpectrum(
          colors: colors,
          inactiveColor: inactiveColor,
          barCount: 32,
          spacing: 3,
          glow: 0.25,
        );
      case 'capsuleBars':
        return VoiceVisualizerStyle.capsuleBars(
          colors: colors,
          inactiveColor: inactiveColor,
          barCount: 24,
          spacing: 4,
          glow: 0.2,
        );
      case 'dotSpectrum':
        return VoiceVisualizerStyle.dotSpectrum(
          colors: colors,
          inactiveColor: inactiveColor,
          barCount: 28,
          spacing: 4,
          glow: 0.35,
        );
      case 'wave':
        return VoiceVisualizerStyle.wave(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.25,
        );
      case 'ribbon':
        return VoiceVisualizerStyle.ribbon(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.28,
        );
      case 'minimalLine':
        return VoiceVisualizerStyle.minimalLine(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.18,
        );
      case 'orb':
        return VoiceVisualizerStyle.orb(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.35,
        );
      case 'liquidOrb':
        return VoiceVisualizerStyle.liquidOrb(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.45,
        );
      case 'halo':
        return VoiceVisualizerStyle.halo(
          colors: colors,
          inactiveColor: inactiveColor,
          barCount: 64,
          spacing: 2,
          glow: 0.3,
        );
      case 'pulseRings':
        return VoiceVisualizerStyle.pulseRings(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.35,
        );
      case 'voiceBloom':
        return VoiceVisualizerStyle.voiceBloom(
          colors: colors,
          inactiveColor: inactiveColor,
          glow: 0.4,
        );
      case 'bars':
      default:
        return VoiceVisualizerStyle.bars(
          colors: colors,
          inactiveColor: inactiveColor,
          barCount: 28,
          spacing: 3,
          glow: 0.25,
        );
    }
  }

  @override
  State<AudioVisualizerView> createState() => _AudioVisualizerViewState();
}

class _AudioVisualizerViewState extends State<AudioVisualizerView>
    with SingleTickerProviderStateMixin {
  static const Set<String> _nativeFftStyles = {
    'bars',
    'upwardBars',
    'mirrorSpectrum',
    'capsuleBars',
    'dotSpectrum',
  };

  ReactiveAudioController? _controller;
  StreamSubscription<PcmFrame>? _pcmSub;
  StreamSubscription<FftFrame>? _fftSub;
  int? _lastTimestampUs;
  Float32List? _latestBands;
  bool _wasPlaying = false;
  late final AnimationController _pauseFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
    value: 1.0,
  );

  void _ensureFftListening() {
    if (kIsWeb || _fftSub != null) return;
    _stopPcmListening();
    final player = context.read<AudioPlayerService>();
    _fftSub = player.fftStream.listen(
      (frame) {
        if (!mounted) return;
        _latestBands = frame.bands;
        setState(() {});
      },
      onError: (_, __) {},
    );
  }

  void _stopFftListening() {
    _fftSub?.cancel();
    _fftSub = null;
  }

  void _ensurePcmListening() {
    if (kIsWeb || _pcmSub != null) return;
    _stopFftListening();
    _controller ??= ReactiveAudioController(
      format: const AudioFormat(
        encoding: AudioEncoding.float32,
        sampleRate: 48000,
      ),
      sampleRate: 48000,
    );
    final player = context.read<AudioPlayerService>();
    _pcmSub = player.pcmStream.listen(
      _onPcmFrame,
      onError: (_, __) {},
    );
  }

  void _stopPcmListening() {
    _pcmSub?.cancel();
    _pcmSub = null;
    _lastTimestampUs = null;
  }

  void _stopListening() {
    _stopPcmListening();
    _stopFftListening();
  }

  void _onPcmFrame(PcmFrame frame) {
    final ctrl = _controller;
    if (ctrl == null || ctrl.isClosed) return;
    final channels = frame.channels <= 0 ? 1 : frame.channels;
    final totalFrames = frame.samples.length ~/ channels;
    if (totalFrames <= 0 || frame.sampleRate < 8000) return;

    final tsUs = frame.timestamp.inMicroseconds;
    int newFrames;
    if (_lastTimestampUs == null) {
      newFrames = math.min(totalFrames, 2048);
    } else {
      final dtUs = tsUs - _lastTimestampUs!;
      if (dtUs <= 0) return;
      newFrames = ((dtUs / 1000000.0) * frame.sampleRate)
          .round()
          .clamp(1, totalFrames);
    }
    _lastTimestampUs = tsUs;

    final startFrame = totalFrames - newFrames;
    final mono = List<double>.filled(newFrames, 0.0, growable: false);
    if (channels == 1) {
      for (int i = 0; i < newFrames; i++) {
        mono[i] = frame.samples[startFrame + i].clamp(-1.0, 1.0);
      }
    } else {
      for (int i = 0; i < newFrames; i++) {
        double sum = 0.0;
        final base = (startFrame + i) * channels;
        for (int c = 0; c < channels; c++) {
          sum += frame.samples[base + c];
        }
        mono[i] = (sum / channels).clamp(-1.0, 1.0);
      }
    }

    ctrl.addSamples(mono, sourceSampleRate: frame.sampleRate);
  }

  @override
  void dispose() {
    _stopListening();
    _pauseFade.dispose();
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      unawaited(ctrl.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    var styleId = widget.styleOverride ??
        context.select<SettingsService, String>((s) => s.visualizerStyle);
    if (styleId == 'off') {
      if (!widget.showWhenOff) {
        _stopListening();
        return const SizedBox.shrink();
      }
      styleId = 'orb';
    }

    final colors = widget.colors.isNotEmpty
        ? widget.colors
        : [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary,
          ];

    Widget box;
    if (_nativeFftStyles.contains(styleId)) {
      _ensureFftListening();
      final isPlaying =
          context.select<AudioPlayerService, bool>((p) => p.isPlaying);
      if (isPlaying != _wasPlaying) {
        _wasPlaying = isPlaying;
        if (isPlaying) {
          _pauseFade.forward();
        } else {
          _pauseFade.reverse();
        }
      }
      box = FadeTransition(
        opacity: _pauseFade,
        child: CustomPaint(
          painter: _NativeFftPainter(
            styleId: styleId,
            bands: _latestBands,
            colors: colors,
            inactiveColor: widget.inactiveColor,
          ),
          size: Size.infinite,
        ),
      );
    } else {
      _ensurePcmListening();
      final ctrl = _controller!;
      box = LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite && constraints.maxWidth > 0
              ? constraints.maxWidth
              : 320.0;
          final h = widget.height ??
              (constraints.maxHeight.isFinite && constraints.maxHeight > 0
                  ? constraints.maxHeight
                  : 280.0);
          return ReactiveAudioVisualizer(
            controller: ctrl,
            size: Size(w, h),
            style: AudioVisualizerView.buildStyle(
              styleId,
              colors: colors,
              inactiveColor: widget.inactiveColor,
            ),
            renderer: VoiceVisualizerRenderer.auto,
            motionPreset: widget.motionPreset,
          );
        },
      );
    }

    if (widget.height != null) {
      return SizedBox(
        height: widget.height,
        width: double.infinity,
        child: box,
      );
    }
    return SizedBox.expand(child: box);
  }
}

/// Zero-allocation native spectrum renderer driven directly by
/// `mpv_audio_kit`'s smoothed `player.stream.fft` (`FftFrame.bands`).
class _NativeFftPainter extends CustomPainter {
  final String styleId;
  final Float32List? bands;
  final List<Color> colors;
  final Color? inactiveColor;

  _NativeFftPainter({
    required this.styleId,
    required this.bands,
    required this.colors,
    this.inactiveColor,
  });

  double _sampleBand(int i, int barCount) {
    final b = bands;
    if (b == null || b.isEmpty) return 0.0;
    final start = (i * b.length) ~/ barCount;
    final end = math.max(start + 1, ((i + 1) * b.length) ~/ barCount);
    double sum = 0.0;
    int count = 0;
    for (int j = start; j < end && j < b.length; j++) {
      sum += b[j];
      count++;
    }
    return count > 0 ? (sum / count).clamp(0.0, 1.0) : 0.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final int barCount = styleId == 'capsuleBars'
        ? 24
        : (styleId == 'mirrorSpectrum' ? 32 : 28);
    final double spacing = styleId == 'capsuleBars' || styleId == 'dotSpectrum'
        ? 4.0
        : 3.0;
    final double barWidth =
        ((size.width - spacing * (barCount - 1)) / barCount).clamp(1.0, 64.0);
    final paint = Paint()..style = PaintingStyle.fill;
    final gradient = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: colors.length >= 2 ? colors : [colors.first, colors.first],
    ).createShader(Offset.zero & size);
    paint.shader = gradient;

    final trackColor =
        inactiveColor ?? colors.first.withValues(alpha: 0.14);

    for (int i = 0; i < barCount; i++) {
      final level = _sampleBand(i, barCount);
      final x = i * (barWidth + spacing);

      switch (styleId) {
        case 'upwardBars':
          final h = math.max(barWidth * 0.6, level * size.height);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, size.height - h, barWidth, h),
              Radius.circular(barWidth / 2),
            ),
            paint,
          );
          break;

        case 'mirrorSpectrum':
          final half = math.max(2.0, level * (size.height * 0.48));
          final cy = size.height / 2;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, cy - half, barWidth, half * 2),
              Radius.circular(barWidth / 2),
            ),
            paint,
          );
          break;

        case 'capsuleBars':
          final bgPaint = Paint()..color = trackColor;
          final r = Radius.circular(barWidth / 2);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, 0, barWidth, size.height),
              r,
            ),
            bgPaint,
          );
          final h = math.max(barWidth, level * size.height);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, (size.height - h) / 2, barWidth, h),
              r,
            ),
            paint,
          );
          break;

        case 'dotSpectrum':
          final dotSize = math.min(barWidth, 7.0);
          final step = dotSize + 3.0;
          final maxDots = math.max(1, (size.height / step).floor());
          final litDots = (level * maxDots).round().clamp(1, maxDots);
          final cx = x + barWidth / 2;
          final dimPaint = Paint()..color = trackColor;
          for (int d = 0; d < maxDots; d++) {
            final cy = size.height - (d * step + dotSize / 2);
            canvas.drawCircle(
              Offset(cx, cy),
              dotSize / 2,
              d < litDots ? paint : dimPaint,
            );
          }
          break;

        case 'bars':
        default:
          final h = math.max(3.0, level * size.height * 0.92);
          final top = (size.height - h) / 2;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, top, barWidth, h),
              Radius.circular(barWidth / 2),
            ),
            paint,
          );
          break;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NativeFftPainter oldDelegate) =>
      oldDelegate.bands != bands ||
      oldDelegate.styleId != styleId ||
      oldDelegate.colors != colors;
}

