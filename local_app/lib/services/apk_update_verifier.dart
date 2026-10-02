import 'package:flutter/services.dart';

import '../app/app_metadata.dart';

class VerifiedApk {
  final String path;
  final String versionName;
  final int versionCode;
  final String signingSha256;

  const VerifiedApk({
    required this.path,
    required this.versionName,
    required this.versionCode,
    required this.signingSha256,
  });
}

class ApkUpdateVerifier {
  static const MethodChannel _channel = MethodChannel('money_calendar/apk');

  static Future<VerifiedApk> verify(String path) async {
    if (!path.toLowerCase().endsWith('.apk')) {
      throw const FormatException('Select an Android APK file.');
    }

    final candidate = await _channel.invokeMapMethod<String, Object?>(
      'inspectApk',
      <String, Object?>{'path': path},
    );
    if (candidate == null) {
      throw const FormatException('Android could not read this APK.');
    }

    final packageName = candidate['packageName']?.toString();
    final versionName = candidate['versionName']?.toString() ?? '';
    final versionCode = (candidate['versionCode'] as num?)?.toInt() ?? -1;
    final candidateSigner = (candidate['signingSha256']?.toString() ?? '')
        .toLowerCase();
    final installedSigner =
        ((await _channel.invokeMethod<String>('currentSigningSha256')) ?? '')
            .toLowerCase();
    final installedVersionCode =
        (await _channel.invokeMethod<num>('currentVersionCode'))?.toInt() ?? -1;

    if (packageName != androidPackageId) {
      throw const FormatException('This APK is not a Money Calendar update.');
    }
    if (versionName.isEmpty || versionCode < 1) {
      throw const FormatException('This APK has invalid version information.');
    }
    if (candidateSigner.isEmpty ||
        installedSigner.isEmpty ||
        candidateSigner != installedSigner) {
      throw const FormatException(
        'This APK was not signed by the installed Money Calendar identity.',
      );
    }
    if (installedVersionCode < 1) {
      throw const FormatException(
        'Android could not read the installed Money Calendar version.',
      );
    }
    if (versionCode <= installedVersionCode) {
      throw FormatException(
        'This APK is not newer than Money Calendar $appDisplayVersion.',
      );
    }

    return VerifiedApk(
      path: path,
      versionName: versionName,
      versionCode: versionCode,
      signingSha256: candidateSigner,
    );
  }
}
