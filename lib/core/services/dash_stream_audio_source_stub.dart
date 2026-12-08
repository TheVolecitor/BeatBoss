import 'dash_native_parser.dart';

class DashStreamProxy {
  final DashManifest manifest;
  final String? proxyUrl;

  DashStreamProxy(this.manifest, {this.proxyUrl});

  Future<Uri> start() async => Uri();
  Future<void> stop() async {}
  Future<void> dispose() async {}
}

