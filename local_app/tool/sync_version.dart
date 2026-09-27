import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final checkOnly=args.contains('--check');
  final manifestFile=File('version.json');
  if(!manifestFile.existsSync()){
    stderr.writeln('version.json is missing.');
    exitCode=2;
    return;
  }
  final raw=jsonDecode(manifestFile.readAsStringSync()) as Map<String,dynamic>;
  final display=raw['displayVersion']?.toString()??'';
  final flutterVersion=raw['flutterVersion']?.toString()??'';
  final buildCode=raw['buildCode'];
  final packageId=raw['packageId']?.toString()??'';
  if(display.isEmpty||
      !RegExp(r'^\d+\.\d+(?:\.\d+)?$').hasMatch(display)||
      flutterVersion.isEmpty||
      !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(flutterVersion)||
      buildCode is! int||
      buildCode<1||
      !RegExp(r'^[a-zA-Z][a-zA-Z0-9_.]+$').hasMatch(packageId)){
    stderr.writeln('version.json contains invalid release identity values.');
    exitCode=2;
    return;
  }

  final targets=<String,String Function(String)>{
    'pubspec.yaml':(source)=>source.replaceFirst(
      RegExp(r'^version:\s*.*$',multiLine:true),
      'version: $flutterVersion+$buildCode',
    ),
    'lib/app/app_metadata.dart':(source)=>source
      .replaceFirst(
        RegExp(r"const String appDisplayVersion = '[^']*';"),
        "const String appDisplayVersion = '$display';",
      )
      .replaceFirst(
        RegExp(r'const int androidBuildCode = \d+;'),
        'const int androidBuildCode = $buildCode;',
      )
      .replaceFirst(
        RegExp(r"const String androidPackageId = '[^']*';"),
        "const String androidPackageId = '$packageId';",
      ),
    'android/app/build.gradle.kts':(source)=>source
      .replaceFirst(
        RegExp(r'namespace = "[^"]+"'),
        'namespace = "$packageId"',
      )
      .replaceFirst(
        RegExp(r'applicationId = "[^"]+"'),
        'applicationId = "$packageId"',
      )
      .replaceFirst(
        RegExp(r'versionCode = \d+'),
        'versionCode = $buildCode',
      )
      .replaceFirst(
        RegExp(r'versionName = "[^"]+"'),
        'versionName = "$display"',
      ),
  };

  var drift=false;
  for(final entry in targets.entries){
    final file=File(entry.key);
    if(!file.existsSync()){
      stderr.writeln('Missing generated release file: ${entry.key}');
      drift=true;
      continue;
    }
    final before=file.readAsStringSync();
    final after=entry.value(before);
    if(before==after)continue;
    drift=true;
    if(checkOnly){
      stderr.writeln('${entry.key} does not match version.json.');
    }else{
      file.writeAsStringSync(after);
      stdout.writeln('Updated ${entry.key}');
    }
  }
  if(checkOnly&&drift)exitCode=1;
}
