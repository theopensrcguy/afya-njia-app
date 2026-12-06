import 'dart:io';

import 'package:afya_njia_app/core/app_release.dart';
import 'package:flutter_test/flutter_test.dart';

/// The version the app tells the server (X-App-Version) must be the one in
/// pubspec.yaml, or the server would call new installs "old" and ask them to update.
void main() {
  test('appVersion matches pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final pubspec = line.split(':').last.trim().split('+').first;
    expect(appVersion, pubspec, reason: 'Set appVersion in lib/core/app_release.dart to $pubspec');
  });
}
