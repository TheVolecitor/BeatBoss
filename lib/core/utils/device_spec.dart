/// Runtime graphics tier for blur and heavy visual effects.
enum GraphicsTier { high, balanced, low }

/// Runtime device specification (e.g. TV / leanback mode).
///
/// Enable during Windows/desktop testing with either:
/// - `flutter run -d windows --dart-define=DEVICESPEC=TV`
/// - `beatboss.exe --devicespec TV`
class DeviceSpec {
  DeviceSpec._();

  static const String _envSpec =
      String.fromEnvironment('DEVICESPEC', defaultValue: '');

  static bool _isTv = _envSpec.trim().toUpperCase() == 'TV';

  /// True when running in TV / 10-foot leanback mode.
  static bool get isTv => _isTv;

  /// Automatic graphics tier: TVs default to [GraphicsTier.balanced] (no live
  /// BackdropFilter readbacks) while mobile/desktop default to [GraphicsTier.high].
  static GraphicsTier get graphicsTier =>
      _isTv ? GraphicsTier.balanced : GraphicsTier.high;

  static void init({List<String> args = const [], bool? forceTv}) {
    if (forceTv != null) {
      _isTv = forceTv;
      return;
    }
    var fromArgs = false;
    for (var i = 0; i < args.length; i++) {
      final a = args[i].trim().toLowerCase();
      if (a == '--devicespec=tv') {
        fromArgs = true;
        break;
      }
      if (a == '--devicespec' &&
          i + 1 < args.length &&
          args[i + 1].trim().toLowerCase() == 'tv') {
        fromArgs = true;
        break;
      }
    }
    _isTv = fromArgs || _envSpec.trim().toUpperCase() == 'TV';
  }
}

