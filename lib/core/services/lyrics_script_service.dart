import 'dart:convert';

import 'package:devlipi/devlipi.dart';
import 'package:http/http.dart' as http;

import '../utils/hive/hive_provider.dart';

class LyricsScriptOption {
  final String id;
  final String label;
  final String shortLabel;
  const LyricsScriptOption(this.id, this.label, this.shortLabel);
}

/// Converts song lyrics between Original, Romanised (Latin), and Devanagari
/// (phonetic Hindi script) while preserving line-by-line timestamp alignment.
class LyricsScriptService {
  LyricsScriptService._();
  static final LyricsScriptService instance = LyricsScriptService._();

  static const List<LyricsScriptOption> modes = [
    LyricsScriptOption('original', 'Original', 'Original'),
    LyricsScriptOption('romanised', 'Romanised', 'Roman'),
    LyricsScriptOption('devanagari', 'Devanagari (हिंदी)', 'हिंदी'),
  ];

  static String shortLabelFor(String id) {
    for (final m in modes) {
      if (m.id == id) return m.shortLabel;
    }
    return 'Original';
  }

  static const String _boxName = 'beatboss_lyrics_scripts';
  Box? _box;
  final Map<String, List<String>> _memoryCache = {};
  final Map<String, List<List<String>>> _wordListCache = {};
  final Map<String, String> _wordCache = {};

  static final RegExp _latinWordRe = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");

  /// Common English words & contractions resolved locally without calling
  /// Google Input Tools (avoids redundant requests and awkward transliterations
  /// like "I" -> "ी").
  static const Map<String, String> _commonWords = {
    'a': 'अ',
    'an': 'ऐन',
    'and': 'एंड',
    'are': 'आर',
    'at': 'ऐट',
    'be': 'बी',
    'been': 'बीन',
    'but': 'बट',
    'by': 'बाय',
    "can't": 'कांट',
    'cannot': 'कैनॉट',
    'could': 'कुड',
    "couldn't": 'कुडंट',
    "didn't": 'डिडंट',
    "don't": 'डोंट',
    'for': 'फॉर',
    'from': 'फ्रॉम',
    'had': 'हैड',
    'has': 'हैज़',
    'have': 'हैव',
    'how': 'हाउ',
    'i': 'आई',
    "i'd": 'आइड',
    "i'll": 'आइल',
    "i'm": 'आइम',
    "i've": 'आइव',
    'is': 'इज़',
    "it's": 'इट्स',
    'my': 'माय',
    'not': 'नॉट',
    'of': 'ऑफ',
    'oh': 'ओह',
    'or': 'ऑर',
    'she': 'शी',
    'should': 'शुड',
    "shouldn't": 'शुडंट',
    'that': 'दैट',
    "that's": 'दैट्स',
    'they': 'दे',
    'them': 'देम',
    'this': 'दिस',
    'was': 'वाज़',
    'we': 'वी',
    'were': 'वर',
    'what': 'वॉट',
    'when': 'व्हेन',
    'where': 'व्हेयर',
    'who': 'हू',
    'why': 'व्हाय',
    'will': 'विल',
    'with': 'विद',
    "won't": 'वोंट',
    'would': 'वुड',
    "wouldn't": 'वुडंट',
    'yeah': 'येह',
    'yes': 'येस',
    'you': 'यू',
    "you'd": 'यूड',
    "you'll": 'यूल',
    "you're": 'योर',
    "you've": 'यूव',
    'your': 'योर',
  };

  Future<Box?> _ensureBox() async {
    if (_box != null && _box!.isOpen) return _box;
    try {
      _box = await Hive.openBox(_boxName);
      return _box;
    } catch (_) {
      return null;
    }
  }

  static bool _isMostlyLatin(List<String> lines) {
    for (final line in lines) {
      for (final rune in line.runes) {
        // Basic Latin + Latin-1 Supplement + Latin Extended
        if (rune > 0x024F && !(rune >= 0x2000 && rune <= 0x206F)) {
          return false;
        }
      }
    }
    return true;
  }

  static bool _isDevanagari(List<String> lines) {
    var hasDevanagari = false;
    for (final line in lines) {
      for (final rune in line.runes) {
        if (rune >= 0x0900 && rune <= 0x097F) {
          hasDevanagari = true;
        } else if (rune > 0x024F && !(rune >= 0x2000 && rune <= 0x206F)) {
          return false;
        }
      }
    }
    return hasDevanagari;
  }

  Future<List<String>> _convertLines(List<String> lines, String mode) async {
    if (mode == 'romanised') {
      return _isMostlyLatin(lines) ? lines : await toRomanizedLines(lines);
    }

    if (mode == 'devanagari' || mode == 'hi') {
      if (_isDevanagari(lines)) return lines;
      final roman =
          _isMostlyLatin(lines) ? lines : await toRomanizedLines(lines);
      return _transliterateToDevanagari(roman);
    }

    return lines;
  }

  Future<List<String>> convert({
    required String trackId,
    required List<String> rawLines,
    required String mode,
  }) async {
    if (mode == 'original' || rawLines.isEmpty) return rawLines;

    final cacheKey = 'v2|$trackId|$mode|${rawLines.length}|${Object.hashAll(rawLines)}';
    final mem = _memoryCache[cacheKey];
    if (mem != null) return mem;

    final box = await _ensureBox();
    final stored = box?.get(cacheKey);
    if (stored is List) {
      final list = stored.map((e) => e.toString()).toList();
      if (list.length == rawLines.length) {
        _memoryCache[cacheKey] = list;
        return list;
      }
    }

    List<String> result = await _convertLines(rawLines, mode);

    // Pad or trim to exact line count so timestamps never misalign.
    if (result.length != rawLines.length) {
      result = List<String>.generate(
        rawLines.length,
        (i) => i < result.length && result[i].trim().isNotEmpty
            ? result[i]
            : rawLines[i],
      );
    }

    _memoryCache[cacheKey] = result;
    try {
      await box?.put(cacheKey, result);
    } catch (_) {}
    return result;
  }

  /// Converts word-synced [rawWordLists] (one list of word tokens per line)
  /// into [mode] while preserving each word's exact index, whitespace, and
  /// timestamp slot.
  Future<List<List<String>>> convertWordLists({
    required String trackId,
    required List<List<String>> rawWordLists,
    required String mode,
  }) async {
    if (mode == 'original' || rawWordLists.isEmpty) return rawWordLists;

    final cacheKey =
        'v2|$trackId|words|$mode|${rawWordLists.length}|${Object.hashAll(rawWordLists.expand((w) => w))}';
    final mem = _wordListCache[cacheKey];
    if (mem != null) return mem;

    final uniqueTokens = <String>[];
    final seen = <String>{};
    for (final line in rawWordLists) {
      for (final raw in line) {
        final trimmed = raw.trim();
        if (trimmed.isNotEmpty && seen.add(trimmed)) {
          uniqueTokens.add(trimmed);
        }
      }
    }

    if (uniqueTokens.isEmpty) return rawWordLists;

    final List<String> convertedTokens =
        await _convertLines(uniqueTokens, mode);

    final tokenMap = <String, String>{};
    for (var i = 0; i < uniqueTokens.length; i++) {
      final conv = i < convertedTokens.length &&
              convertedTokens[i].trim().isNotEmpty
          ? convertedTokens[i].trim()
          : uniqueTokens[i];
      tokenMap[uniqueTokens[i]] = conv;
    }

    final result = rawWordLists.map((line) {
      return line.map((raw) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) return raw;
        final conv = tokenMap[trimmed] ?? trimmed;
        final leading = raw.substring(0, raw.indexOf(trimmed));
        final trailing = raw.substring(raw.indexOf(trimmed) + trimmed.length);
        return '$leading$conv$trailing';
      }).toList(growable: false);
    }).toList(growable: false);

    _wordListCache[cacheKey] = result;
    return result;
  }

  /// Step 1: Any script -> Romanised Latin, guaranteed 1-to-1 line/token count.
  Future<List<String>> toRomanizedLines(List<String> rawLines) async {
    if (_isMostlyLatin(rawLines)) return rawLines;
    if (rawLines.isEmpty) return rawLines;

    const batchSize = 12;
    final batches = <List<String>>[];
    for (var i = 0; i < rawLines.length; i += batchSize) {
      final end =
          (i + batchSize < rawLines.length) ? i + batchSize : rawLines.length;
      batches.add(rawLines.sublist(i, end));
    }

    final results = await Future.wait(batches.map(_romanizeBatch));
    return results.expand((b) => b).toList(growable: false);
  }

  Future<List<String>> _romanizeBatch(List<String> batch) async {
    if (_isMostlyLatin(batch)) return batch;
    final joined = batch.join('\n');
    final out = await _queryGoogleRomanize(joined);
    if (out != null) {
      final split = out.split('\n');
      if (split.length == batch.length) {
        return List<String>.generate(
          batch.length,
          (i) => split[i].trim().isNotEmpty ? split[i].trim() : batch[i],
          growable: false,
        );
      }
    }

    // Google Translate merged/dropped newlines in this batch; fall back to
    // per-item parallel requests so 1-to-1 line/word alignment never breaks.
    return Future.wait(batch.map((line) async {
      if (line.trim().isEmpty || _isMostlyLatin([line])) return line;
      final single = await _queryGoogleRomanize(line);
      if (single != null && single.trim().isNotEmpty) {
        return single.replaceAll('\n', ' ').trim();
      }
      return line;
    }));
  }

  Future<String?> _queryGoogleRomanize(String text) async {
    try {
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': 'en',
        'dt': 'rm',
        'q': text,
      });

      final response =
          await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      if (data is! List || data.isEmpty || data[0] is! List) return null;
      final segments = data[0] as List;
      final buffer = StringBuffer();
      for (final seg in segments) {
        if (seg is List) {
          if (seg.length > 3 && seg[3] != null && seg[3].toString().isNotEmpty) {
            buffer.write(seg[3]);
          } else if (seg.length > 1 && seg[1] != null) {
            buffer.write(seg[1]);
          } else if (seg.isNotEmpty && seg[0] != null) {
            buffer.write(seg[0]);
          }
        }
      }
      final res = buffer.toString();
      return res.isEmpty ? null : res;
    } catch (_) {
      return null;
    }
  }

  /// Romanised Latin -> Devanagari via batched Google Input Tools
  /// (deduplicated words, 20 words/request, common words & contractions
  /// resolved locally, with offline `devlipi` fallback).
  Future<List<String>> _transliterateToDevanagari(
      List<String> romanLines) async {
    final pending = <String>[];
    final seen = <String>{};

    for (final line in romanLines) {
      for (final m in _latinWordRe.allMatches(line)) {
        final key = m.group(0)!.toLowerCase();
        if (_wordCache.containsKey(key)) continue;
        final common = _commonWords[key];
        if (common != null) {
          _wordCache[key] = common;
          continue;
        }
        if (seen.add(key)) {
          pending.add(key);
        }
      }
    }

    if (pending.isNotEmpty) {
      const batchSize = 20;
      final batches = <List<String>>[];
      for (var i = 0; i < pending.length; i += batchSize) {
        final end =
            (i + batchSize < pending.length) ? i + batchSize : pending.length;
        batches.add(pending.sublist(i, end));
      }
      await Future.wait(batches.map(_fetchInputToolsBatch));
    }

    return romanLines.map((line) {
      if (line.trim().isEmpty) return line;
      return line.replaceAllMapped(_latinWordRe, (m) {
        final raw = m.group(0)!;
        return _wordCache[raw.toLowerCase()] ?? raw;
      });
    }).toList(growable: false);
  }

  Future<void> _fetchInputToolsBatch(List<String> words) async {
    // Strip apostrophes when querying Input Tools so it keeps 1-to-1 word count.
    final queryWords =
        words.map((w) => w.replaceAll("'", '')).toList(growable: false);
    try {
      final uri = Uri.https('inputtools.google.com', '/request', {
        'text': queryWords.join(' '),
        'itc': 'hi-t-i0-und',
        'num': '1',
        'cp': '0',
        'cs': '1',
        'ie': 'utf-8',
        'oe': 'utf-8',
        'app': 'demopage',
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is List &&
            data.length > 1 &&
            data[0] == 'SUCCESS' &&
            data[1] is List &&
            (data[1] as List).isNotEmpty) {
          final entry = data[1][0];
          if (entry is List &&
              entry.length > 1 &&
              entry[1] is List &&
              (entry[1] as List).isNotEmpty) {
            final outStr = entry[1][0].toString().trim();
            final outWords = outStr.split(RegExp(r'\s+'));
            if (outWords.length == words.length) {
              for (var i = 0; i < words.length; i++) {
                final mapped = _fixOrphanMatras(outWords[i].trim());
                _wordCache[words[i]] =
                    mapped.isNotEmpty ? mapped : _devlipiFallback(words[i]);
              }
              return;
            }
          }
        }
      }
    } catch (_) {}

    for (final w in words) {
      _wordCache[w] = _devlipiFallback(w);
    }
  }

  static const Map<int, String> _matraToFullVowel = {
    0x093E: 'आ', // ा
    0x093F: 'इ', // ि
    0x0940: 'ई', // ी
    0x0941: 'उ', // ु
    0x0942: 'ऊ', // ू
    0x0943: 'ऋ', // ृ
    0x0944: 'ॠ', // ॄ
    0x0945: 'ॲ', // ॅ
    0x0946: 'ऎ', // ॆ
    0x0947: 'ए', // े
    0x0948: 'ऐ', // ै
    0x0949: 'ऑ', // ॉ
    0x094A: 'ऒ', // ॊ
    0x094B: 'ओ', // ो
    0x094C: 'औ', // ौ
  };

  /// Replaces any Devanagari matra (dependent vowel sign) that is not
  /// attached to a preceding consonant/nukta with its full independent vowel
  /// letter (e.g. `ेल्स` -> `एल्स`).
  static String _fixOrphanMatras(String word) {
    if (word.isEmpty) return word;
    final runes = word.runes.toList(growable: false);
    final out = StringBuffer();
    var changed = false;
    for (var i = 0; i < runes.length; i++) {
      final r = runes[i];
      final fullVowel = _matraToFullVowel[r];
      if (fullVowel != null) {
        final prev = i > 0 ? runes[i - 1] : 0;
        final hasConsonantBase = (prev >= 0x0915 && prev <= 0x0939) ||
            (prev >= 0x0958 && prev <= 0x095F) ||
            prev == 0x093C; // nukta
        if (!hasConsonantBase) {
          out.write(fullVowel);
          changed = true;
          continue;
        }
      }
      out.writeCharCode(r);
    }
    return changed ? out.toString() : word;
  }

  String _devlipiFallback(String word) {
    try {
      final out = _fixOrphanMatras(Devlipi.transliterate(word.replaceAll("'", '')));
      return out.trim().isNotEmpty ? out : word;
    } catch (_) {
      return word;
    }
  }

  /// Step 2: Romanised Latin -> phonetic Devanagari (kept for direct callers).
  Future<List<String>> toDevanagariLines(List<String> romanLines) async {
    return _transliterateToDevanagari(romanLines);
  }
}

