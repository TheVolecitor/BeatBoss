import 'package:beatboss/core/services/lrclib_addon_handler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LrcLibAddonHandler.lyricsfileToEnhancedLrc converts word timings', () {
    const yaml = '''
version: '1.0'
metadata:
  title: Still Alive
lines:
  - text: 'This was a triumph.'
    start_ms: 2900
    end_ms: 4800
    words:
      - text: 'This '
        start_ms: 2900
        end_ms: 3200
      - text: 'was '
        start_ms: 3200
        end_ms: 3500
      - text: 'a '
        start_ms: 3500
        end_ms: 3700
      - text: 'triumph.'
        start_ms: 3700
        end_ms: 4800
''';

    final lrc = LrcLibAddonHandler.lyricsfileToEnhancedLrc(yaml);
    expect(
      lrc,
      '[00:02.900] <00:02.900>This <00:03.200>was <00:03.500>a <00:03.700>triumph.',
    );
  });

  test('LrcLibAddonHandler.lyricsfileToEnhancedLrc returns null without words', () {
    const yaml = '''
version: '1.0'
lines:
  - text: 'Plain line'
    start_ms: 1000
''';
    expect(LrcLibAddonHandler.lyricsfileToEnhancedLrc(yaml), isNull);
  });
}

