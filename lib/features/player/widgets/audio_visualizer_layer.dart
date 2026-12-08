import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/services/mpv_kit_bridge.dart' show PcmFrame;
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

class _AudioVisualizerViewState extends State<AudioVisualizerView> {
  ReactiveAudioController? _controller;
  StreamSubscription<PcmFrame>? _pcmSub;
  int? _lastTimestampUs;

  void _ensureListening() {
    if (kIsWeb || _pcmSub != null) return;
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

  void _stopListening() {
    _pcmSub?.cancel();
    _pcmSub = null;
    _lastTimestampUs = null;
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

    _ensureListening();
    final ctrl = _controller!;

    final colors = widget.colors.isNotEmpty
        ? widget.colors
        : [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary,
          ];

    final box = LayoutBuilder(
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

