import 'package:beatboss/core/services/lyrics_script_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('transliterates Stay by The Kid LAROI to Devanagari via devlipi',
      () async {
    const stayLines = [
      'I do the same thing I told you that I never would',
      'I told you I changed, even when I knew I never could',
      'I know that I cannot find nobody else as good as you',
      'I need you to stay, need you to stay, hey',
    ];

    final out = await LyricsScriptService.instance.toDevanagariLines(stayLines);
    expect(out.length, stayLines.length);
    for (var i = 0; i < stayLines.length; i++) {
      // ignore: avoid_print
      print('${stayLines[i]}  ==>  ${out[i]}');
      expect(out[i].trim(), isNotEmpty);
    }

    final wordOut = await LyricsScriptService.instance.convertWordLists(
      trackId: 'test_stay',
      rawWordLists: stayLines
          .map((l) => l.split(' ').map((w) => '$w ').toList())
          .toList(),
      mode: 'devanagari',
    );
    expect(wordOut.length, stayLines.length);
    expect(wordOut[0].length, stayLines[0].split(' ').length);
  });

  test('preserves line-by-line and word-by-word alignment for non-Latin lyrics',
      () async {
    final hindiLines = List<String>.generate(
      18,
      (i) => i.isEven
          ? 'तेरे बिना ज़िन्दगी से कोई शिकवा तो नहीं'
          : 'शिकवा नहीं, शिकवा नहीं',
    );
    final romanLines =
        await LyricsScriptService.instance.toRomanizedLines(hindiLines);
    expect(romanLines.length, hindiLines.length);
    for (var i = 0; i < hindiLines.length; i++) {
      expect(romanLines[i].trim(), isNotEmpty);
      expect(romanLines[i].contains('\n'), isFalse);
    }

    final rawWords = hindiLines
        .map((l) => l.split(' ').map((w) => '$w ').toList())
        .toList();
    final romanWords = await LyricsScriptService.instance.convertWordLists(
      trackId: 'test_hindi_words',
      rawWordLists: rawWords,
      mode: 'romanised',
    );
    expect(romanWords.length, rawWords.length);
    for (var i = 0; i < rawWords.length; i++) {
      expect(romanWords[i].length, rawWords[i].length);
    }
  });
}

