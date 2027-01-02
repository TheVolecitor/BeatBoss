import 'dart:io';

import 'package:beatboss/core/services/download_manager_service.dart';
import 'package:beatboss/core/services/settings_service.dart';
import 'package:beatboss/core/utils/platform_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const safChannel = MethodChannel('com.beatboss.app/saf');
  final List<MethodCall> safCalls = [];

  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('bb_saf_test_');
    Hive.init(tmp.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmp.path);
  });

  setUp(() {
    safCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(safChannel, (call) async {
      safCalls.add(call);
      if (call.method == 'pickSafDirectory') {
        return 'content://com.android.externalstorage.documents/tree/primary%3AMusic';
      }
      if (call.method == 'deleteUri') {
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(safChannel, null);
  });

  test('AndroidManifest.xml does not declare MANAGE_EXTERNAL_STORAGE', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest.contains('MANAGE_EXTERNAL_STORAGE'), isFalse);
  });

  test('PlatformHelper.fileExists treats SAF content:// URIs as present', () {
    expect(
      PlatformHelper.fileExists(
          'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/1'),
      isTrue,
    );
  });

  test('DownloadManagerService picks SAF directory and deletes content:// URIs',
      () async {
    final settings = SettingsService();
    await settings.init();
    final dm = DownloadManagerService(settingsService: settings);

    final picked = await dm.pickAndroidDownloadDirectory();
    expect(picked,
        'content://com.android.externalstorage.documents/tree/primary%3AMusic');
    expect(safCalls.any((c) => c.method == 'pickSafDirectory'), isTrue);

    await settings.registerDownload(
      'test_saf_track',
      'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/99',
    );
    final deleted = await dm.deleteDownload('test_saf_track');
    expect(deleted, isTrue);
    expect(safCalls.any((c) => c.method == 'deleteUri'), isTrue);
  });
}

