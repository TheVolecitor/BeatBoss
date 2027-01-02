// Pure helpers shared by the plugin WebView dialog and its tests.

/// A cookie read from a platform WebView cookie store.
class CapturedWebViewCookie {
  final String name;
  final String value;
  final String domain;
  final String path;
  final DateTime? expires;

  const CapturedWebViewCookie({
    required this.name,
    required this.value,
    this.domain = '',
    this.path = '/',
    this.expires,
  });
}

/// Parses a raw `name=value; name2=value2` cookie string.
///
/// Each pair is split at its first `=`, preserving `=` characters in values
/// (for example `PREF=f6=40000000&hl=en` or base64-padded session values).
List<CapturedWebViewCookie> parseCapturedCookieHeader(
  String header, {
  required String domain,
  String path = '/',
}) {
  final cookies = <CapturedWebViewCookie>[];
  for (final part in header.split(';')) {
    final piece = part.trim();
    if (piece.isEmpty) continue;
    final separator = piece.indexOf('=');
    if (separator <= 0) continue;
    final name = piece.substring(0, separator).trim();
    if (name.isEmpty) continue;
    cookies.add(
      CapturedWebViewCookie(
        name: name,
        value: piece.substring(separator + 1),
        domain: domain,
        path: path,
      ),
    );
  }
  return cookies;
}

/// Builds a `Cookie` header for [url] from [cookies].
///
/// Only cookies that apply to [url] are included: names and values must be
/// present, expired cookies are dropped, and domain/path rules are checked.
/// Cookies with a longer matching path are placed first and duplicate names are
/// collapsed, matching browser request-cookie ordering closely enough for
/// session capture.
String buildCookieHeader(
  Iterable<CapturedWebViewCookie> cookies, {
  required Uri url,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final host = url.host.toLowerCase();
  final targetPath = _normalizedPath(url.path);
  final matched = <_IndexedCookie>[];
  var index = 0;

  for (final cookie in cookies) {
    final name = cookie.name.trim();
    final value = cookie.value;
    if (name.isEmpty || value.trim().isEmpty) {
      index++;
      continue;
    }
    if (cookie.expires != null && !cookie.expires!.isAfter(at)) {
      index++;
      continue;
    }
    if (!_domainMatches(cookie.domain, host)) {
      index++;
      continue;
    }
    if (!_pathMatches(cookie.path, targetPath)) {
      index++;
      continue;
    }
    matched.add(_IndexedCookie(cookie, _normalizedPath(cookie.path), index));
    index++;
  }

  matched.sort((a, b) {
    final byPath = b.path.length.compareTo(a.path.length);
    return byPath != 0 ? byPath : a.index.compareTo(b.index);
  });

  final seenNames = <String>{};
  final parts = <String>[];
  for (final entry in matched) {
    final name = entry.cookie.name.trim();
    if (!seenNames.add(name)) continue;
    parts.add('$name=${entry.cookie.value}');
  }
  return parts.join('; ');
}

class _IndexedCookie {
  final CapturedWebViewCookie cookie;
  final String path;
  final int index;

  const _IndexedCookie(this.cookie, this.path, this.index);
}

String _normalizedPath(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return '/';
  final withLeadingSlash = trimmed.startsWith('/') ? trimmed : '/$trimmed';
  if (withLeadingSlash.length > 1 && withLeadingSlash.endsWith('/')) {
    return withLeadingSlash.substring(0, withLeadingSlash.length - 1);
  }
  return withLeadingSlash;
}

String _normalizedDomain(String domain) {
  var value = domain.trim().toLowerCase();
  if (value.isEmpty) return '';
  if (value.contains('://')) {
    final parsed = Uri.tryParse(value);
    if (parsed != null && parsed.host.isNotEmpty) {
      value = parsed.host.toLowerCase();
    }
  }
  if (value.startsWith('.')) value = value.substring(1);
  return value;
}

bool _domainMatches(String cookieDomain, String targetHost) {
  if (targetHost.isEmpty) return false;
  final domain = _normalizedDomain(cookieDomain);
  if (domain.isEmpty) return true;
  return targetHost == domain || targetHost.endsWith('.$domain');
}

bool _pathMatches(String cookiePath, String targetPath) {
  final path = _normalizedPath(cookiePath);
  if (path == '/') return true;
  if (targetPath == path) return true;
  if (path.endsWith('/')) return targetPath.startsWith(path);
  return targetPath.startsWith('$path/');
}

int _effectivePort(Uri uri) {
  if (uri.hasPort) return uri.port;
  switch (uri.scheme.toLowerCase()) {
    case 'https':
      return 443;
    case 'http':
      return 80;
    default:
      return 0;
  }
}

Uri? _absoluteWebUri(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.isAbsolute || uri.host.isEmpty) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  return uri.path.isEmpty ? uri.replace(path: '/') : uri;
}

/// Picks the URL whose cookie scope should be read.
///
/// When [currentUrl] satisfies [matchUrl], it is preferred so path-scoped
/// cookies for the page actually reached are included. Otherwise the configured
/// [matchUrl] is used as the target, falling back to [currentUrl] and then
/// [fallbackUrl].
Uri? resolveCookieTargetUri({
  required String? matchUrl,
  required String? currentUrl,
  required String? fallbackUrl,
}) {
  final match = matchUrl?.trim() ?? '';
  final current = currentUrl?.trim() ?? '';
  if (match.isNotEmpty &&
      current.isNotEmpty &&
      webViewUrlMatches(current, match)) {
    final reached = _absoluteWebUri(current);
    if (reached != null) return reached;
  }
  return _absoluteWebUri(matchUrl) ??
      _absoluteWebUri(currentUrl) ??
      _absoluteWebUri(fallbackUrl);
}

/// Whether [currentUrl] has reached [matchUrl].
///
/// Compares scheme, host, port, and path only, so a login page whose query
/// string merely contains a `continue=https://music.youtube.com/` URL does not
/// count as having reached YouTube Music. An empty or `/` match path matches
/// any path on the target origin; a longer match path matches that path and
/// its descendants.
bool webViewUrlMatches(String currentUrl, String matchUrl) {
  final current = Uri.tryParse(currentUrl.trim());
  final match = Uri.tryParse(matchUrl.trim());
  if (current == null || match == null) return false;
  if (!current.hasScheme || !current.hasAuthority) return false;
  if (!match.hasScheme || !match.hasAuthority) return false;
  if (current.scheme.toLowerCase() != match.scheme.toLowerCase()) return false;
  if (current.host.toLowerCase() != match.host.toLowerCase()) return false;
  if (_effectivePort(current) != _effectivePort(match)) return false;

  final matchPath = _normalizedPath(match.path);
  if (matchPath == '/') return true;
  final currentPath = _normalizedPath(current.path);
  return currentPath == matchPath || currentPath.startsWith('$matchPath/');
}
