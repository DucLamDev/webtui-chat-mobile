import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/enable_ios_share_extension.dart';

// Máy Linux không dựng được app iPhone, nên các chỗ phải khớp nhau giữa phần mở
// rộng Chia sẻ, app chính và CI được kiểm ở đây. Biên dịch thật: job
// ios-compile-check trong .github/workflows/mobile.yml.

const _extensionDir = 'ios/ShareExtension';
const _pluginClasses = 'third_party/receive_sharing_intent/ios/Classes';
const _hostBundleId = 'com.vpsttt.webtuiChat';

void main() {
  String source(String path) => File(path).readAsStringSync();

  final project = source('ios/Runner.xcodeproj/project.pbxproj');
  final enabled = addShareExtensionTarget(project);

  /// Nội dung của đối tượng có chú thích [name] và kiểu [isa].
  String object(String name, String isa) {
    final match = RegExp(
      '\\t\\t[0-9A-F]{24} /\\* ${RegExp.escape(name)} \\*/ = \\{\\n'
      '\\t\\t\\tisa = $isa;\\n(.*?)\\n\\t\\t\\};\\n',
      dotAll: true,
    ).firstMatch(enabled);
    expect(match, isNotNull, reason: '$isa $name');
    return match!.group(1)!;
  }

  test(
    'dự án trong repo chưa có phần mở rộng: bản phát hành cũ vẫn ký được',
    () {
      expect(project, isNot(contains('ShareExtension')));
      for (final name in ['Runner', 'RunnerDebug']) {
        expect(
          source('ios/Runner/$name.entitlements'),
          isNot(contains('application-groups')),
        );
      }
    },
  );

  test('công cụ thêm target, nhúng vào app trước bước Thin Binary', () {
    final runner = object('Runner', 'PBXNativeTarget');
    expect(runner, contains('/* PBXTargetDependency */'));
    expect(
      runner.indexOf('Embed Foundation Extensions'),
      inExclusiveRange(0, runner.indexOf('Thin Binary')),
    );

    final target = object('ShareExtension', 'PBXNativeTarget');
    expect(target, contains('"com.apple.product-type.app-extension"'));
    expect(target, contains('/* Sources */'));

    final embed = object(
      'Embed Foundation Extensions',
      'PBXCopyFilesBuildPhase',
    );
    // 13 = thư mục PlugIns của app.
    expect(embed, contains('dstSubfolderSpec = 13;'));
    expect(embed, contains('ShareExtension.appex'));
  });

  test('phần mở rộng dựng với APPLICATION_EXTENSION_API_ONLY = YES', () {
    // Xcode từ chối phần mở rộng dựng với NO, nên mã Swift không được gọi thẳng
    // lệnh chỉ dành cho app (UIApplication.shared, UIApplication.open).
    expect(enabled, contains('APPLICATION_EXTENSION_API_ONLY = YES;'));
    expect(enabled, isNot(contains('APPLICATION_EXTENSION_API_ONLY = NO;')));
    final controller = File(
      'ios/ShareExtension/ShareViewController.swift',
    ).readAsStringSync();
    expect(controller, isNot(contains('UIApplication.shared')));
    expect(controller, isNot(contains('.open(url')));
    expect(controller, contains('"openURL:options:completionHandler:"'));
  });

  test('mã đối tượng không trùng, chạy lại không đổi thêm', () {
    final ids = RegExp(
      r'^\t\t([0-9A-F]{24})(?: /\*.*?\*/)? = \{',
      multiLine: true,
    ).allMatches(enabled).map((match) => match.group(1)).toList();

    expect(ids.toSet(), hasLength(ids.length));
    expect(ids.length, greaterThan(40));
    expect(addShareExtensionTarget(enabled), enabled);
    expect('{'.allMatches(enabled).length, '}'.allMatches(enabled).length);
    expect('('.allMatches(enabled).length, ')'.allMatches(enabled).length);
  });

  test('mọi tệp của phần mở rộng có thật trong repo', () {
    for (final path in [
      '$_extensionDir/ShareViewController.swift',
      '$_extensionDir/Info.plist',
      '$_extensionDir/ShareExtension.entitlements',
      '$_extensionDir/ShareExtension.xcconfig',
      '$_extensionDir/PrivacyInfo.xcprivacy',
      '$_pluginClasses/ShareInbox.swift',
    ]) {
      expect(File(path).existsSync(), isTrue, reason: path);
      expect(enabled, contains(path.split('/').last));
    }
    expect(enabled, contains('path = ../$_pluginClasses/ShareInbox.swift'));
  });

  test('dự án đổi hình dạng thì dừng, không ghi ra tệp hỏng', () {
    final broken = project.replaceAll('/* Thin Binary */', '/* Thin */');

    expect(() => addShareExtensionTarget(broken), throwsStateError);
  });

  test('app và phần mở rộng dùng chung một App Group', () {
    final extension = source('$_extensionDir/ShareExtension.entitlements');
    expect(shareExtensionAppGroup, 'group.$_hostBundleId');
    expect(extension, contains('<string>$shareExtensionAppGroup</string>'));

    for (final name in ['Runner', 'RunnerDebug']) {
      final app = addShareAppGroup(source('ios/Runner/$name.entitlements'));
      expect(app, contains('<string>$shareExtensionAppGroup</string>'));
      expect(app, contains('aps-environment'));
      expect(app.trimRight(), endsWith('</dict>\n</plist>'));
      expect(addShareAppGroup(app), app);
    }
    expect(
      () => addShareAppGroup(
        '<dict>\n<key>com.apple.security.application-groups</key>\n'
        '<array><string>group.khac</string></array>\n</dict>\n</plist>\n',
      ),
      throwsStateError,
    );
  });

  test('phần mở rộng suy ra đúng app chính để gửi và mở', () {
    final controller = source('$_extensionDir/ShareViewController.swift');
    final plugin = source(
      '$_pluginClasses/SwiftReceiveSharingIntentPlugin.swift',
    );

    // Bỏ đoạn cuối của bundle id phần mở rộng là ra bundle id app.
    expect(shareExtensionBundleId, '$_hostBundleId.ShareExtension');
    for (final swift in [controller, plugin]) {
      expect(swift, contains('forSecurityApplicationGroupIdentifier: "group.'));
    }
    expect(controller, contains(r'"ShareMedia-\(hostBundleId):share"'));
    expect(plugin, contains('static let schemePrefix = "ShareMedia"'));
    expect(
      source('ios/Runner/Info.plist'),
      contains(r'<string>ShareMedia-$(PRODUCT_BUNDLE_IDENTIFIER)</string>'),
    );
    expect(
      enabled,
      contains('CODE_SIGN_ENTITLEMENTS = $_entitlementsSetting;'),
    );
  });

  test('số mục nhận một lần khớp giữa Info.plist và hộp chuyển tiếp', () {
    final plist = source('$_extensionDir/Info.plist');
    final limit = RegExp(
      r'static let maxItems = (\d+)',
    ).firstMatch(source('$_pluginClasses/ShareInbox.swift'))!.group(1);

    for (final kind in ['File', 'Image', 'Movie']) {
      expect(
        plist,
        matches(
          RegExp(
            'NSExtensionActivationSupports${kind}WithMaxCount</key>\\s*'
            '<integer>$limit</integer>',
          ),
        ),
      );
    }
    expect(plist, contains('com.apple.share-services'));
    expect(plist, contains('<string>ShareViewController</string>'));
    expect(
      source('$_extensionDir/ShareViewController.swift'),
      contains('@objc(ShareViewController)'),
    );
  });

  test('CI chỉ ký phần mở rộng khi đã bật, và PR đụng iOS phải dựng thử', () {
    final workflow = source('.github/workflows/mobile.yml');
    final enable = 'dart run tool/enable_ios_share_extension.dart'
        .allMatches(workflow)
        .length;

    expect(enable, 3);
    expect(
      "if: vars.ENABLE_IOS_SHARE_EXTENSION == 'true'"
          .allMatches(workflow)
          .length,
      2,
    );
    expect(
      workflow,
      contains('provisioningProfiles:\$APPLE_BUNDLE_ID.ShareExtension'),
    );
    expect(workflow, contains('> ios/Flutter/ShareExtensionSigning.xcconfig'));
    expect(
      source('$_extensionDir/ShareExtension.xcconfig'),
      contains('#include? "../Flutter/ShareExtensionSigning.xcconfig"'),
    );
    expect(
      source('ios/.gitignore'),
      contains('Flutter/ShareExtensionSigning.xcconfig'),
    );
    expect(workflow, contains('tool/ios_share_inbox_check/main.swift'));
  });
}

const _entitlementsSetting = 'ShareExtension/ShareExtension.entitlements';
