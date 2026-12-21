import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/platform_helper.dart';

/// Compact tap-to-toggle voice search button powered by `speech_to_text`
/// (works properly on Windows/macOS/Android/iOS/Web without hold-to-talk)
/// and styled to match all 5 BeatBoss themes.
class VoiceSearchButton extends StatefulWidget {
  final ValueChanged<String> onResult;
  final ValueChanged<String>? onPartialResult;
  final double size;

  const VoiceSearchButton({
    super.key,
    required this.onResult,
    this.onPartialResult,
    this.size = 44,
  });

  @override
  State<VoiceSearchButton> createState() => _VoiceSearchButtonState();
}

class _VoiceSearchButtonState extends State<VoiceSearchButton>
    with SingleTickerProviderStateMixin {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _initialized = false;
  bool _isListening = false;
  bool _submitted = false;
  String _lastWords = '';
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  void _commitResult([String? words]) {
    if (_submitted) return;
    final text = (words ?? _lastWords).trim();
    if (text.isEmpty) return;
    _submitted = true;
    widget.onResult(text);
  }

  @override
  void dispose() {
    if (_isListening) {
      _speech.stop();
    }
    _pulse.dispose();
    super.dispose();
  }

  void _setListening(bool value) {
    if (!mounted) return;
    setState(() => _isListening = value);
    if (value) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  Future<void> _toggle() async {
    if (_isListening) {
      await _speech.stop();
      _setListening(false);
      _commitResult();
      return;
    }

    if (!_initialized) {
      if (!kIsWeb && (PlatformHelper.isAndroid || PlatformHelper.isIOS)) {
        final micStatus = await Permission.microphone.request();
        if (!mounted) return;
        if (!micStatus.isGranted && !micStatus.isLimited) {
          AppToast.show(
            context,
            micStatus.isPermanentlyDenied
                ? 'Microphone permission denied. Enable it in system settings.'
                : 'Microphone permission is needed for voice search.',
            isError: true,
          );
          return;
        }
      }
      try {
        _initialized = await _speech.initialize(
          onStatus: (status) {
            if (status == 'done' || status == 'notListening') {
              _setListening(false);
              // Some platforms (e.g. Windows / Android pauseFor) end listening
              // without emitting a finalResult=true callback.
              _commitResult();
            }
          },
          onError: (err) {
            _setListening(false);
            if (_lastWords.trim().isNotEmpty && !_submitted) {
              _commitResult();
              return;
            }
            if (mounted && err.errorMsg.isNotEmpty) {
              AppToast.show(
                context,
                'Voice search: ${err.errorMsg}',
                isError: true,
              );
            }
          },
        );
      } catch (e) {
        if (mounted) {
          AppToast.show(context, 'Voice search unavailable: $e', isError: true);
        }
        return;
      }
    }

    if (!_initialized) {
      if (mounted) {
        AppToast.show(
          context,
          'Speech recognition unavailable or microphone permission denied.',
          isError: true,
        );
      }
      return;
    }

    _lastWords = '';
    _submitted = false;
    _setListening(true);
    try {
      await _speech.listen(
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          listenMode: stt.ListenMode.search,
          cancelOnError: false,
        ),
        onResult: (res) {
          final words = res.recognizedWords.trim();
          if (words.isEmpty) return;
          _lastWords = words;
          widget.onPartialResult?.call(words);
          if (res.finalResult) {
            _setListening(false);
            _commitResult(words);
          }
        },
      );
    } catch (e) {
      _setListening(false);
      if (mounted) {
        AppToast.show(context, 'Voice search failed: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;

    final double radius = switch (style) {
      AppUiStyle.monolith => 0.0,
      AppUiStyle.aurora => 24.0,
      AppUiStyle.liquid => 16.0,
      AppUiStyle.mornye || AppUiStyle.beatboss => 12.0,
    };

    final Color bg = _isListening
        ? accent
        : switch (style) {
            AppUiStyle.monolith => isDark ? const Color(0xFF0A0A0A) : Colors.white,
            AppUiStyle.mornye => MornyeTheme.controlFill(isDark),
            AppUiStyle.aurora => scheme.surfaceContainerHigh,
            AppUiStyle.liquid => isDark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.black.withValues(alpha: 0.06),
            AppUiStyle.beatboss => isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          };

    final Color fg = _isListening
        ? (ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : Colors.black)
        : (isDark ? Colors.white70 : Colors.black87);

    final Border? border = switch (style) {
      AppUiStyle.monolith => Border.all(
          color: _isListening
              ? accent
              : (isDark ? const Color(0xFF2A2A2A) : const Color(0xFFD0D0D0)),
        ),
      AppUiStyle.liquid => Border.all(
          color: _isListening
              ? accent.withValues(alpha: 0.7)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.22)
                  : Colors.black12),
        ),
      _ => _isListening ? Border.all(color: accent, width: 1.2) : null,
    };

    final icon = switch (style) {
      AppUiStyle.mornye || AppUiStyle.liquid =>
        _isListening ? CupertinoIcons.mic_fill : CupertinoIcons.mic,
      _ => _isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
    };

    return Tooltip(
      message: _isListening ? 'Stop listening' : 'Voice search',
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) => Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(radius),
            border: border,
            boxShadow: _isListening && style != AppUiStyle.monolith
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.25 + 0.25 * _pulse.value),
                      blurRadius: 8 + 8 * _pulse.value,
                    ),
                  ]
                : const [],
          ),
          child: child,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: _toggle,
            child: Center(
              child: Icon(icon, size: 20, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

