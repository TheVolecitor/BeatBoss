class HrirInfo {
  final String path;
  final String name;
  final int channels;
  final int sampleRate;

  const HrirInfo({
    required this.path,
    required this.name,
    required this.channels,
    required this.sampleRate,
  });
}

class HrirService {
  HrirService._();
  static final HrirService instance = HrirService._();

  static const String airtableUrl =
      'https://airtable.com/appayGNkn3nSuXkaz/shruimhjdSakUPg2m/tbloLjoZKWJDnLtTc';

  Future<HrirInfo?> ensureDefaultHrir() async => null;

  Future<List<HrirInfo>> listInstalledHrirs() async => const [];

  Future<HrirInfo> importHrirFile(String sourcePath, {String? fileName}) =>
      Future.error(UnsupportedError('HRIR import is not supported on web'));

  Future<void> removeHrirFile(String? path) async {}

  String? buildLavfiHeadphoneFilter({
    required String path,
    required int channels,
    required int sampleRate,
    double gainDb = 5.0,
  }) =>
      null;
}

