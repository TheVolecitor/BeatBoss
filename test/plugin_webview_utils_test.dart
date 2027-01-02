import 'package:beatboss/features/addons/plugin_webview_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('webViewUrlMatches', () {
    test('ignores match URLs embedded in query parameters', () {
      const loginUrl =
          'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F';
      expect(webViewUrlMatches(loginUrl, 'https://music.youtube.com'), isFalse);
    });

    test('matches target origin and path variants', () {
      expect(
        webViewUrlMatches(
          'https://music.youtube.com/',
          'https://music.youtube.com',
        ),
        isTrue,
      );
      expect(
        webViewUrlMatches(
          'https://music.youtube.com/watch?v=1',
          'https://music.youtube.com',
        ),
        isTrue,
      );
      expect(
        webViewUrlMatches(
          'https://music.youtube.com/playlist?list=abc',
          'https://music.youtube.com/playlist',
        ),
        isTrue,
      );
      expect(
        webViewUrlMatches(
          'https://music.youtube.com/',
          'https://music.youtube.com/playlist',
        ),
        isFalse,
      );
      expect(
        webViewUrlMatches(
          'https://music.youtube.com/playlists',
          'https://music.youtube.com/playlist',
        ),
        isFalse,
      );
    });

    test('requires matching scheme, host, and port', () {
      expect(
        webViewUrlMatches(
          'http://music.youtube.com/',
          'https://music.youtube.com',
        ),
        isFalse,
      );
      expect(
        webViewUrlMatches(
          'https://www.youtube.com/',
          'https://music.youtube.com',
        ),
        isFalse,
      );
      expect(
        webViewUrlMatches(
          'https://music.youtube.com:8443/',
          'https://music.youtube.com',
        ),
        isFalse,
      );
      expect(
        webViewUrlMatches(
          'https://music.youtube.com:443/',
          'https://music.youtube.com',
        ),
        isTrue,
      );
      expect(
          webViewUrlMatches('not a url', 'https://music.youtube.com'), isFalse);
      expect(webViewUrlMatches('', 'https://music.youtube.com'), isFalse);
    });
  });

  group('buildCookieHeader', () {
    final now = DateTime.utc(2027, 1, 2, 12);

    test('includes HTTP-only session cookies and preserves values with =', () {
      final header = buildCookieHeader(
        const [
          CapturedWebViewCookie(
            name: 'SID',
            value: 'abc',
            domain: '.youtube.com',
            path: '/',
          ),
          CapturedWebViewCookie(
            name: '__Secure-3PSID',
            value: 'def==',
            domain: 'music.youtube.com',
            path: '/',
          ),
          CapturedWebViewCookie(
            name: 'PREF',
            value: 'f6=40000000&hl=en',
            domain: '.youtube.com',
            path: '/',
          ),
        ],
        url: Uri.parse('https://music.youtube.com/'),
        now: now,
      );
      expect(header, contains('SID=abc'));
      expect(header, contains('__Secure-3PSID=def=='));
      expect(header, contains('PREF=f6=40000000&hl=en'));
    });

    test('filters expired, mismatched domain/path, and blank cookies', () {
      final header = buildCookieHeader(
        [
          CapturedWebViewCookie(
            name: 'expired',
            value: '1',
            domain: '.youtube.com',
            expires: now.subtract(const Duration(seconds: 1)),
          ),
          const CapturedWebViewCookie(
            name: 'session',
            value: '1',
            domain: '.youtube.com',
          ),
          const CapturedWebViewCookie(
            name: 'otherDomain',
            value: '1',
            domain: '.example.com',
          ),
          const CapturedWebViewCookie(
            name: 'otherPath',
            value: '1',
            domain: '.youtube.com',
            path: '/feed',
          ),
          const CapturedWebViewCookie(
            name: 'deep',
            value: '1',
            domain: '.youtube.com',
            path: '/playlist',
          ),
          const CapturedWebViewCookie(name: '  ', value: '1'),
          const CapturedWebViewCookie(name: 'empty', value: ' '),
        ],
        url: Uri.parse('https://music.youtube.com/playlist?list=1'),
        now: now,
      );
      final names = header
          .split('; ')
          .where((p) => p.isNotEmpty)
          .map((p) => p.split('=').first)
          .toList();
      expect(names, ['deep', 'session']);
    });

    test('handles Android URL-shaped domains and deduplicates names', () {
      final header = buildCookieHeader(
        const [
          CapturedWebViewCookie(
            name: 'SID',
            value: 'specific',
            domain: 'https://music.youtube.com/',
            path: '/',
          ),
          CapturedWebViewCookie(
            name: 'SID',
            value: 'duplicate',
            domain: '.youtube.com',
            path: '/',
          ),
        ],
        url: Uri.parse('https://music.youtube.com/'),
        now: now,
      );
      expect(header, 'SID=specific');
    });

    test('orders more specific paths first', () {
      final header = buildCookieHeader(
        const [
          CapturedWebViewCookie(
            name: 'a',
            value: 'root',
            domain: '.youtube.com',
            path: '/',
          ),
          CapturedWebViewCookie(
            name: 'b',
            value: 'deep',
            domain: '.youtube.com',
            path: '/playlist',
          ),
        ],
        url: Uri.parse('https://music.youtube.com/playlist?list=1'),
        now: now,
      );
      expect(header, 'b=deep; a=root');
    });
  });
}
