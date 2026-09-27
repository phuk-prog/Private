import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../app/app_metadata.dart';

class VerifiedApk {
  final String path;
  final String versionName;
  final int versionCode;
  final String signingSha256;
  final String apkSha256;

  const VerifiedApk({
    required this.path,
    required this.versionName,
    required this.versionCode,
    required this.signingSha256,
    required this.apkSha256,
  });

}

class ApkUpdateVerifier {
  static const MethodChannel _channel = MethodChannel('money_calendar/apk');

  static Future<VerifiedApk> verify(String path) async {
    if (!path.toLowerCase().endsWith('.apk')) {
      throw const FormatException('Select an Android APK file.');
    }

    final apk=File(path);
    if(!await apk.exists()){
      throw const FormatException('The selected APK no longer exists.');
    }
    final size=await apk.length();
    const maxApkBytes=500*1024*1024;
    if(size<=0||size>maxApkBytes){
      throw const FormatException(
        'The selected APK has an invalid or unsafe file size.',
      );
    }
    final apkSha256=(await sha256.bind(apk.openRead()).first).toString();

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
    final candidateSigner =
        (candidate['signingSha256']?.toString() ?? '').toLowerCase();
    final installedSigner =
        ((await _channel.invokeMethod<String>('currentSigningSha256')) ?? '')
            .toLowerCase();

    if (packageName != androidPackageId) {
      throw const FormatException(
        'This APK is not a Money Calendar update.',
      );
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
    if (versionCode <= androidBuildCode) {
      throw FormatException(
        'This APK is not newer than Money Calendar $appDisplayVersion.',
      );
    }

    return VerifiedApk(
      path: path,
      versionName: versionName,
      versionCode: versionCode,
      signingSha256: candidateSigner,
      apkSha256: apkSha256,
    );
  }
  static Future<void> install(VerifiedApk verified) async {
    final source=File(verified.path);
    if(!await source.exists()){
      throw const FormatException('The verified APK is no longer available.');
    }

    final tempRoot=await getTemporaryDirectory();
    final installDir=Directory(
      '${tempRoot.path}${Platform.pathSeparator}verified_updates',
    );
    await installDir.create(recursive:true);
    final safeHash=verified.apkSha256.substring(0,12);
    final target=File(
      '${installDir.path}${Platform.pathSeparator}'
      'money-calendar-${verified.versionCode}-$safeHash.apk',
    );
    final sink=target.openWrite();
    try{
      await source.openRead().pipe(sink);
    }catch(_){
      await sink.close();
      if(await target.exists())await target.delete();
      rethrow;
    }

    final copiedHash=(await sha256.bind(target.openRead()).first).toString();
    if(copiedHash!=verified.apkSha256){
      await target.delete();
      throw const FormatException(
        'The APK changed after verification; installation was cancelled.',
      );
    }

    await _channel.invokeMethod<void>(
      'installApk',
      <String,Object?>{'path':target.path},
    );
  }
}
