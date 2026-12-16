import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_android_manifest.dart';

String _merged(String extra, {String application = ''}) =>
    '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.vpsttt.webtui_chat">
    <uses-sdk android:minSdkVersion="24" android:targetSdkVersion="36" />
    <uses-permission android:name="android.permission.INTERNET" />
$extra
    <application android:allowBackup="false" android:usesCleartextTraffic="false">
$application
    </application>
</manifest>
''';

void main() {
  group('quyền vị trí Android: chỉ lúc dùng', () {
    test('COARSE + FINE được phép', () {
      final report = checkAndroidManifestPolicy(
        _merged('''
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />'''),
      );
      expect(report.failures, isEmpty);
    });

    test('vị trí nền / dịch vụ nền kiểu vị trí bị chặn', () {
      final report = checkAndroidManifestPolicy(
        _merged(
          '''
<uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />''',
          application:
              '<service android:name="x.Svc" android:exported="false" '
              'android:foregroundServiceType="location" />',
        ),
      );
      expect(
        report.failures,
        containsAll([
          'forbidden broad permission present: '
              'android.permission.ACCESS_BACKGROUND_LOCATION',
          'forbidden broad permission present: '
              'android.permission.FOREGROUND_SERVICE_LOCATION',
          'forbidden foreground service type present: location',
        ]),
      );
    });

    test(
      'manifest nguồn: khai đúng hai quyền, gỡ nền và dịch vụ geolocator',
      () {
        final source = File(
          'android/app/src/main/AndroidManifest.xml',
        ).readAsStringSync();
        final declared = RegExp(r'<uses-permission\b[^>]*>')
            .allMatches(source)
            .map((m) => m.group(0)!)
            .where((e) => !e.contains('tools:node="remove"'))
            .join('\n');
        expect(declared, contains('ACCESS_COARSE_LOCATION'));
        expect(declared, contains('ACCESS_FINE_LOCATION'));
        expect(declared, isNot(contains('BACKGROUND_LOCATION')));
        expect(declared, isNot(contains('FOREGROUND_SERVICE_LOCATION')));
        expect(
          RegExp(
            r'GeolocatorLocationService"\s*tools:node="remove"',
          ).hasMatch(source),
          isTrue,
        );
        expect(
          source,
          isNot(contains('android:foregroundServiceType="location"')),
        );
        expect(checkAndroidManifestPolicy(_merged(declared)).failures, isEmpty);
      },
    );
  });

  group('iOS: vị trí khi dùng, không nền', () {
    test('Info.plist có chuỗi quyền, không bật chế độ nền vị trí', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('<key>NSLocationWhenInUseUsageDescription</key>'));
      expect(
        plist,
        isNot(contains('NSLocationAlwaysAndWhenInUseUsageDescription')),
      );
      expect(plist, isNot(contains('NSLocationAlwaysUsageDescription')));
      expect(plist, isNot(contains('<string>location</string>')));
    });

    test(
      'Podfile bật cờ BYPASS_PERMISSION_LOCATION_ALWAYS cho geolocator_apple',
      () {
        final podfile = File('ios/Podfile').readAsStringSync();
        expect(podfile, contains("target.name == 'geolocator_apple'"));
        expect(podfile, contains('BYPASS_PERMISSION_LOCATION_ALWAYS=1'));
        expect(podfile, contains(r'$(inherited)'));
        // Cờ nằm trong post_install, không chỉ là dòng chú thích.
        expect(
          RegExp(
            r'^\s*(?!#).*BYPASS_PERMISSION_LOCATION_ALWAYS=1',
            multiLine: true,
          ).hasMatch(podfile),
          isTrue,
        );
      },
    );

    test('PrivacyInfo khai vị trí chính xác + gần đúng, không theo dõi', () {
      final text = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
      for (final type in ['PreciseLocation', 'CoarseLocation']) {
        final i = text.indexOf('NSPrivacyCollectedDataType$type');
        expect(i, greaterThan(0), reason: type);
        final block = text.substring(i, text.indexOf('</dict>', i));
        expect(
          block,
          contains('NSPrivacyCollectedDataTypeLinked</key>\n\t\t\t<true/>'),
        );
        expect(
          block,
          contains('NSPrivacyCollectedDataTypeTracking</key>\n\t\t\t<false/>'),
        );
        expect(
          block,
          contains('NSPrivacyCollectedDataTypePurposeAppFunctionality'),
        );
      }
    });
  });

  test('pubspec ghim geolocator và có chú thích tiếng Việt', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('  geolocator: 14.0.2'));
    expect(pubspec, contains('Lấy vị trí hiện tại MỘT lần'));
  });
}
