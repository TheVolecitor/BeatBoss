import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/hive/hive_provider.dart';
import '../utils/web_cors_proxy.dart';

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
  final Map<String, String> _wordCache = {};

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

  Future<List<String>> convert({
    required String trackId,
    required List<String> rawLines,
    required String mode,
  }) async {
    if (mode == 'original' || rawLines.isEmpty) return rawLines;

    final cacheKey = '$trackId|$mode|${rawLines.length}|${Object.hashAll(rawLines)}';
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

    List<String> result;
    if (mode == 'romanised') {
      result = await toRomanizedLines(rawLines);
    } else if (mode == 'devanagari') {
      final roman = _isMostlyLatin(rawLines)
          ? rawLines
          : await toRomanizedLines(rawLines);
      result = await toDevanagariLines(roman);
    } else {
      result = rawLines;
    }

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

  /// Step 1: Any script -> Romanised Latin in a single request.
  Future<List<String>> toRomanizedLines(List<String> rawLines) async {
    if (_isMostlyLatin(rawLines)) return rawLines;
    try {
      final joined = rawLines.join('\n');
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': 'en',
        'dt': 'rm',
        'q': joined,
      });

      final response =
          await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return rawLines;

      final data = jsonDecode(response.body);
      if (data is! List || data.isEmpty || data[0] is! List) return rawLines;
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
      final out = buffer.toString().split('\n');
      if (out.isEmpty) return rawLines;
      return out;
    } catch (_) {
      return rawLines;
    }
  }

  /// Step 2: Romanised Latin -> phonetic Devanagari using deduplicated words.
  Future<List<String>> toDevanagariLines(List<String> romanLines) async {
    final wordPattern = RegExp(r'[A-Za-z0-9]+');
    final uniqueWords = <String>{};
    for (final line in romanLines) {
      for (final m in wordPattern.allMatches(line)) {
        final w = m.group(0)!.toLowerCase();
        if (w.isNotEmpty && !_wordCache.containsKey(w)) {
          uniqueWords.add(w);
        }
      }
    }

    final toFetch = uniqueWords.toList();
    const batchSize = 10;
    for (var i = 0; i < toFetch.length; i += batchSize) {
      final batch = toFetch.sublist(
        i,
        (i + batchSize > toFetch.length) ? toFetch.length : i + batchSize,
      );
      await Future.wait(batch.map(_fetchDevanagariWord));
    }

    return romanLines.map((line) {
      return line.replaceAllMapped(wordPattern, (m) {
        final raw = m.group(0)!;
        final lower = raw.toLowerCase();
        return _wordCache[lower] ?? _offlineDevanagari(lower);
      });
    }).toList();
  }

  static const Map<String, String> _consonants = {
    'ksh': 'क्ष',
    'gya': 'ज्ञ',
    'kh': 'ख',
    'gh': 'घ',
    'chh': 'छ',
    'ch': 'च',
    'jh': 'झ',
    'th': 'थ',
    'dh': 'ध',
    'ph': 'फ',
    'bh': 'भ',
    'sh': 'श',
    'ng': 'ंग',
    'k': 'क',
    'q': 'क',
    'c': 'क',
    'g': 'ग',
    'j': 'ज',
    'z': 'ज़',
    't': 'त',
    'd': 'द',
    'n': 'न',
    'p': 'प',
    'f': 'फ़',
    'b': 'ब',
    'm': 'म',
    'y': 'य',
    'r': 'र',
    'l': 'ल',
    'v': 'व',
    'w': 'व',
    's': 'स',
    'h': 'ह',
    'x': 'क्स',
  };

  static const Map<String, String> _vowels = {
    'aa': 'अ',
    'ee': 'ई',
    'oo': 'ऊ',
    'ai': 'ऐ',
    'au': 'औ',
    'ou': 'औ',
    'ei': 'ए',
    'a': 'अ',
    'i': 'इ',
    'u': 'उ',
    'e': 'ए',
    'o': 'ओ',
  };

  static const Map<String, String> _matras = {
    'aa': 'ा',
    'ee': 'ी',
    'oo': 'ू',
    'ai': 'ै',
    'au': 'ौ',
    'ou': 'ौ',
    'ei': 'े',
    'a': 'ा',
    'i': 'ि',
    'u': 'ु',
    'e': 'े',
    'o': 'ो',
  };

  /// Lightweight offline Latin-to-Devanagari phonetic fallback (used on Web
  /// where inputtools.google.com may be CORS-blocked, or when offline).
  String _offlineDevanagari(String word) {
    final w = word.toLowerCase();
    final out = StringBuffer();
    var i = 0;
    var afterConsonant = false;

    while (i < w.length) {
      String? matchedV;
      for (final len in [2, 1]) {
        if (i + len <= w.length) {
          final sub = w.substring(i, i + len);
          if (_vowels.containsKey(sub)) {
            matchedV = sub;
            break;
          }
        }
      }
      if (matchedV != null) {
        if (afterConsonant) {
          if (matchedV != 'a' || i + 1 == w.length) {
            out.write(_matras[matchedV]!);
          }
          afterConsonant = false;
        } else {
          out.write(_vowels[matchedV]!);
        }
        i += matchedV.length;
        continue;
      }

      String? matchedC;
      for (final len in [3, 2, 1]) {
        if (i + len <= w.length) {
          final sub = w.substring(i, i + len);
          if (_consonants.containsKey(sub)) {
            matchedC = sub;
            break;
          }
        }
      }
      if (matchedC != null) {
        if (afterConsonant && matchedC != 'ng') {
          // Check if next is another consonant -> halant
          out.write('्');
        }
        out.write(_consonants[matchedC]!);
        afterConsonant = matchedC != 'ng';
        i += matchedC.length;
        continue;
      }

      out.write(w[i]);
      afterConsonant = false;
      i++;
    }
    final res = out.toString();
    _wordCache[w] = res;
    return res;
  }

  Future<void> _fetchDevanagariWord(String word) async {
    if (_wordCache.containsKey(word)) return;
    try {
      final uri = Uri.https('inputtools.google.com', '/request', {
        'text': word,
        'itc': 'hi-t-i0-und',
        'num': '1',
        'cp': '0',
        'cs': '1',
        'ie': 'utf-8',
        'oe': 'utf-8',
      });
      final res = await http
          .get(corsProxiedUri(uri))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List &&
            decoded.isNotEmpty &&
            decoded[0] == 'SUCCESS' &&
            decoded.length > 1 &&
            decoded[1] is List &&
            (decoded[1] as List).isNotEmpty) {
          final first = decoded[1][0];
          if (first is List &&
              first.length > 1 &&
              first[1] is List &&
              (first[1] as List).isNotEmpty) {
            _wordCache[word] = first[1][0].toString();
            return;
          }
        }
      }
    } catch (_) {}
  }
}

