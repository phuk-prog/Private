import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/services/apk_update_verifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('money_calendar/apk');
  Map<String, Object?>? candidate;
  String? installedSigner;

  setUp(() {
    candidate = <String, Object?>{
      'packageName': androidPackageId,
      'versionName': '99.0.0',
      'versionCode': androidBuildCode + 1,
      'signingSha256': 'AABBCC',
    };
    installedSigner = 'aabbcc';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'inspectApk':
              return candidate;
            case 'currentSigningSha256':
              return installedSigner;
            default:
              throw PlatformException(code: 'unexpected');
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('rejects non-APK paths before invoking Android', () async {
    await expectLater(
      ApkUpdateVerifier.verify('/tmp/update.zip'),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'rejects unreadable, wrong-package, invalid-version, signer, and old APKs',
    () async {
      candidate = null;
      await expectLater(
        ApkUpdateVerifier.verify('/tmp/update.apk'),
        throwsA(isA<FormatException>()),
      );

      candidate = <String, Object?>{
        'packageName': 'example.other',
        'versionName': '2.0.0',
        'versionCode': androidBuildCode + 1,
        'signingSha256': 'aabbcc',
      };
      await expectLater(
        ApkUpdateVerifier.verify('/tmp/update.apk'),
        throwsA(isA<FormatException>()),
      );

      candidate = <String, Object?>{
        'packageName': androidPackageId,
        'versionName': '',
        'versionCode': 0,
        'signingSha256': 'aabbcc',
      };
      await expectLater(
        ApkUpdateVerifier.verify('/tmp/update.apk'),
        throwsA(isA<FormatException>()),
      );

      candidate = <String, Object?>{
        'packageName': androidPackageId,
        'versionName': '2.0.0',
        'versionCode': androidBuildCode + 1,
        'signingSha256': 'deadbeef',
      };
      await expectLater(
        ApkUpdateVerifier.verify('/tmp/update.apk'),
        throwsA(isA<FormatException>()),
      );

      candidate = <String, Object?>{
        'packageName': androidPackageId,
        'versionName': appDisplayVersion,
        'versionCode': androidBuildCode,
        'signingSha256': 'aabbcc',
      };
      await expectLater(
        ApkUpdateVerifier.verify('/tmp/update.apk'),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('accepts a newer APK only when package and signer match', () async {
    final verified = await ApkUpdateVerifier.verify('/tmp/UPDATE.APK');
    expect(verified.path, '/tmp/UPDATE.APK');
    expect(verified.versionName, '99.0.0');
    expect(verified.versionCode, androidBuildCode + 1);
    expect(verified.signingSha256, 'aabbcc');
  });
}
