import 'dart:io';

// Gắn mục "WebTUI Chat" trong bảng Chia sẻ của iPhone (target ShareExtension)
// vào dự án Xcode ngay trước khi dựng.
//
// Dự án Xcode trong repo KHÔNG có sẵn target này: ký target mới cần App Group và
// provisioning profile riêng tạo trên trang của Apple, thiếu một thứ là bản phát
// hành hỏng. CI chỉ chạy công cụ này khi đã có đủ (biến
// ENABLE_IOS_SHARE_EXTENSION, xem docs/ios-testflight-release.md mục 1.5).
// Chạy lại nhiều lần không đổi thêm gì.
//
// Dùng: dart run tool/enable_ios_share_extension.dart [thư mục gốc của repo]

const shareExtensionAppGroup = 'group.com.vpsttt.webtuiChat';
const shareExtensionBundleId = 'com.vpsttt.webtuiChat.ShareExtension';

const _projectPath = 'ios/Runner.xcodeproj/project.pbxproj';
const _entitlementPaths = [
  'ios/Runner/Runner.entitlements',
  'ios/Runner/RunnerDebug.entitlements',
];

void main(List<String> arguments) {
  final root = arguments.isEmpty ? '.' : arguments.first;
  _rewrite(File('$root/$_projectPath'), addShareExtensionTarget);
  for (final path in _entitlementPaths) {
    _rewrite(File('$root/$path'), addShareAppGroup);
  }
}

void _rewrite(File file, String Function(String) transform) {
  final before = file.readAsStringSync();
  final after = transform(before);
  if (after == before) {
    stdout.writeln('${file.path}: already enabled');
    return;
  }
  file.writeAsStringSync(after);
  stdout.writeln('${file.path}: share extension enabled');
}

/// Cho app chính vào cùng App Group với phần mở rộng.
String addShareAppGroup(String entitlements) {
  if (entitlements.contains('<string>$shareExtensionAppGroup</string>')) {
    return entitlements;
  }
  if (entitlements.contains('com.apple.security.application-groups')) {
    throw StateError('The app already uses another App Group.');
  }
  return _insertBefore(
    entitlements,
    '</dict>\n</plist>',
    '\t<key>com.apple.security.application-groups</key>\n'
        '\t<array>\n'
        '\t\t<string>$shareExtensionAppGroup</string>\n'
        '\t</array>\n',
  );
}

// Mã cố định (24 ký tự hexa) để chạy trên cùng một dự án luôn ra cùng kết quả.
const _target = '5A4E0001A6C1A5E000000001';
const _product = '5A4E0001A6C1A5E000000002';
const _group = '5A4E0001A6C1A5E000000003';
const _viewControllerRef = '5A4E0001A6C1A5E000000004';
const _inboxRef = '5A4E0001A6C1A5E000000005';
const _infoPlistRef = '5A4E0001A6C1A5E000000006';
const _entitlementsRef = '5A4E0001A6C1A5E000000007';
const _privacyRef = '5A4E0001A6C1A5E000000008';
const _xcconfigRef = '5A4E0001A6C1A5E000000009';
const _viewControllerBuild = '5A4E0001A6C1A5E00000000A';
const _inboxBuild = '5A4E0001A6C1A5E00000000B';
const _privacyBuild = '5A4E0001A6C1A5E00000000C';
const _embedBuild = '5A4E0001A6C1A5E00000000D';
const _sourcesPhase = '5A4E0001A6C1A5E00000000E';
const _frameworksPhase = '5A4E0001A6C1A5E00000000F';
const _resourcesPhase = '5A4E0001A6C1A5E000000010';
const _embedPhase = '5A4E0001A6C1A5E000000011';
const _proxy = '5A4E0001A6C1A5E000000012';
const _dependency = '5A4E0001A6C1A5E000000013';
const _configurationList = '5A4E0001A6C1A5E000000014';
const _debugConfiguration = '5A4E0001A6C1A5E000000015';
const _releaseConfiguration = '5A4E0001A6C1A5E000000016';
const _profileConfiguration = '5A4E0001A6C1A5E000000017';

// Mã do mẫu dự án Flutter sinh ra, có sẵn trong project.pbxproj.
const _projectObject = '97C146E61CF9000F007C117D';
const _runnerTarget = '97C146ED1CF9000F007C117D';
const _runnerProduct = '97C146EE1CF9000F007C117D';
const _runnerGroup = '97C146F01CF9000F007C117D';
const _thinBinaryPhase = '3B06AD1E1E4923F5004D2608';

const _embedPhaseName = 'Embed Foundation Extensions';

/// Thêm target ShareExtension vào nội dung `project.pbxproj`. Dự án không còn
/// đúng hình dạng mong đợi thì ném [StateError] thay vì ghi ra tệp hỏng.
String addShareExtensionTarget(String project) {
  if (project.contains(_target)) {
    return project;
  }
  var result = project;

  result = _insertIntoSection(result, 'PBXBuildFile', [
    _buildFile(
      _viewControllerBuild,
      _viewControllerRef,
      'ShareViewController.swift',
      'Sources',
    ),
    _buildFile(_inboxBuild, _inboxRef, 'ShareInbox.swift', 'Sources'),
    _buildFile(
      _privacyBuild,
      _privacyRef,
      'PrivacyInfo.xcprivacy',
      'Resources',
    ),
    '\t\t$_embedBuild /* ShareExtension.appex in $_embedPhaseName */ = '
        '{isa = PBXBuildFile; fileRef = $_product /* ShareExtension.appex */; '
        'settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };\n',
  ]);

  result = _insertIntoSection(result, 'PBXContainerItemProxy', [
    '\t\t$_proxy /* PBXContainerItemProxy */ = {\n'
        '\t\t\tisa = PBXContainerItemProxy;\n'
        '\t\t\tcontainerPortal = $_projectObject /* Project object */;\n'
        '\t\t\tproxyType = 1;\n'
        '\t\t\tremoteGlobalIDString = $_target;\n'
        '\t\t\tremoteInfo = ShareExtension;\n'
        '\t\t};\n',
  ]);

  result = _insertIntoSection(result, 'PBXCopyFilesBuildPhase', [
    '\t\t$_embedPhase /* $_embedPhaseName */ = {\n'
        '\t\t\tisa = PBXCopyFilesBuildPhase;\n'
        '\t\t\tbuildActionMask = 2147483647;\n'
        '\t\t\tdstPath = "";\n'
        '\t\t\tdstSubfolderSpec = 13;\n'
        '\t\t\tfiles = (\n'
        '\t\t\t\t$_embedBuild /* ShareExtension.appex in $_embedPhaseName */,\n'
        '\t\t\t);\n'
        '\t\t\tname = "$_embedPhaseName";\n'
        '\t\t\trunOnlyForDeploymentPostprocessing = 0;\n'
        '\t\t};\n',
  ]);

  result = _insertIntoSection(result, 'PBXFileReference', [
    '\t\t$_product /* ShareExtension.appex */ = {isa = PBXFileReference; '
        'explicitFileType = "wrapper.app-extension"; includeInIndex = 0; '
        'path = ShareExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; };\n',
    _fileReference(
      _viewControllerRef,
      'ShareViewController.swift',
      'sourcecode.swift',
    ),
    // Một tệp dùng chung với plugin: hai bên luôn cùng định dạng hộp chia sẻ.
    '\t\t$_inboxRef /* ShareInbox.swift */ = {isa = PBXFileReference; '
        'lastKnownFileType = sourcecode.swift; name = ShareInbox.swift; '
        'path = ../third_party/receive_sharing_intent/ios/Classes/ShareInbox.swift; '
        'sourceTree = SOURCE_ROOT; };\n',
    _fileReference(_infoPlistRef, 'Info.plist', 'text.plist.xml'),
    _fileReference(
      _entitlementsRef,
      'ShareExtension.entitlements',
      'text.plist.entitlements',
    ),
    _fileReference(_privacyRef, 'PrivacyInfo.xcprivacy', 'text.xml'),
    _fileReference(_xcconfigRef, 'ShareExtension.xcconfig', 'text.xcconfig'),
  ]);

  result = _insertIntoSection(result, 'PBXFrameworksBuildPhase', [
    _buildPhase(_frameworksPhase, 'PBXFrameworksBuildPhase', 'Frameworks'),
  ]);

  result = _insertIntoSection(result, 'PBXGroup', [
    '\t\t$_group /* ShareExtension */ = {\n'
        '\t\t\tisa = PBXGroup;\n'
        '\t\t\tchildren = (\n'
        '\t\t\t\t$_viewControllerRef /* ShareViewController.swift */,\n'
        '\t\t\t\t$_inboxRef /* ShareInbox.swift */,\n'
        '\t\t\t\t$_infoPlistRef /* Info.plist */,\n'
        '\t\t\t\t$_entitlementsRef /* ShareExtension.entitlements */,\n'
        '\t\t\t\t$_privacyRef /* PrivacyInfo.xcprivacy */,\n'
        '\t\t\t\t$_xcconfigRef /* ShareExtension.xcconfig */,\n'
        '\t\t\t);\n'
        '\t\t\tpath = ShareExtension;\n'
        '\t\t\tsourceTree = "<group>";\n'
        '\t\t};\n',
  ]);
  result = _insertAfter(
    result,
    '\t\t\t\t$_runnerGroup /* Runner */,\n',
    '\t\t\t\t$_group /* ShareExtension */,\n',
  );
  result = _insertAfter(
    result,
    '\t\t\t\t$_runnerProduct /* Runner.app */,\n',
    '\t\t\t\t$_product /* ShareExtension.appex */,\n',
  );

  result = _insertIntoSection(result, 'PBXNativeTarget', [
    '\t\t$_target /* ShareExtension */ = {\n'
        '\t\t\tisa = PBXNativeTarget;\n'
        '\t\t\tbuildConfigurationList = $_configurationList '
        '/* Build configuration list for PBXNativeTarget "ShareExtension" */;\n'
        '\t\t\tbuildPhases = (\n'
        '\t\t\t\t$_sourcesPhase /* Sources */,\n'
        '\t\t\t\t$_frameworksPhase /* Frameworks */,\n'
        '\t\t\t\t$_resourcesPhase /* Resources */,\n'
        '\t\t\t);\n'
        '\t\t\tbuildRules = (\n'
        '\t\t\t);\n'
        '\t\t\tdependencies = (\n'
        '\t\t\t);\n'
        '\t\t\tname = ShareExtension;\n'
        '\t\t\tproductName = ShareExtension;\n'
        '\t\t\tproductReference = $_product /* ShareExtension.appex */;\n'
        '\t\t\tproductType = "com.apple.product-type.app-extension";\n'
        '\t\t};\n',
  ]);
  result = _editObject(result, '$_runnerTarget /* Runner */', (runner) {
    // Chép phần mở rộng vào app TRƯỚC "Thin Binary": để sau thì Xcode báo vòng
    // phụ thuộc (Thin Binary đọc Info.plist của app đã ghép xong).
    final embedded = _insertBefore(
      runner,
      '\t\t\t\t$_thinBinaryPhase /* Thin Binary */,\n',
      '\t\t\t\t$_embedPhase /* $_embedPhaseName */,\n',
    );
    return _insertAfter(
      embedded,
      '\t\t\tdependencies = (\n',
      '\t\t\t\t$_dependency /* PBXTargetDependency */,\n',
    );
  });

  result = _editObject(result, '$_projectObject /* Project object */', (
    object,
  ) {
    return _insertAfter(
      object,
      '\t\t\t\t$_runnerTarget /* Runner */,\n',
      '\t\t\t\t$_target /* ShareExtension */,\n',
    );
  });

  result = _insertIntoSection(result, 'PBXResourcesBuildPhase', [
    _buildPhase(_resourcesPhase, 'PBXResourcesBuildPhase', 'Resources', [
      '$_privacyBuild /* PrivacyInfo.xcprivacy in Resources */',
    ]),
  ]);

  result = _insertIntoSection(result, 'PBXSourcesBuildPhase', [
    _buildPhase(_sourcesPhase, 'PBXSourcesBuildPhase', 'Sources', [
      '$_viewControllerBuild /* ShareViewController.swift in Sources */',
      '$_inboxBuild /* ShareInbox.swift in Sources */',
    ]),
  ]);

  result = _insertIntoSection(result, 'PBXTargetDependency', [
    '\t\t$_dependency /* PBXTargetDependency */ = {\n'
        '\t\t\tisa = PBXTargetDependency;\n'
        '\t\t\ttarget = $_target /* ShareExtension */;\n'
        '\t\t\ttargetProxy = $_proxy /* PBXContainerItemProxy */;\n'
        '\t\t};\n',
  ]);

  result = _insertIntoSection(result, 'XCBuildConfiguration', [
    _configuration(_debugConfiguration, 'Debug', const [
      'SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;',
      'SWIFT_OPTIMIZATION_LEVEL = "-Onone";',
    ]),
    _configuration(_releaseConfiguration, 'Release'),
    _configuration(_profileConfiguration, 'Profile'),
  ]);

  return _insertIntoSection(result, 'XCConfigurationList', [
    '\t\t$_configurationList '
        '/* Build configuration list for PBXNativeTarget "ShareExtension" */ = {\n'
        '\t\t\tisa = XCConfigurationList;\n'
        '\t\t\tbuildConfigurations = (\n'
        '\t\t\t\t$_debugConfiguration /* Debug */,\n'
        '\t\t\t\t$_releaseConfiguration /* Release */,\n'
        '\t\t\t\t$_profileConfiguration /* Profile */,\n'
        '\t\t\t);\n'
        '\t\t\tdefaultConfigurationIsVisible = 0;\n'
        '\t\t\tdefaultConfigurationName = Release;\n'
        '\t\t};\n',
  ]);
}

String _buildFile(String id, String fileRef, String name, String phase) =>
    '\t\t$id /* $name in $phase */ = '
    '{isa = PBXBuildFile; fileRef = $fileRef /* $name */; };\n';

String _fileReference(String id, String name, String type) =>
    '\t\t$id /* $name */ = {isa = PBXFileReference; lastKnownFileType = $type; '
    'path = $name; sourceTree = "<group>"; };\n';

String _buildPhase(
  String id,
  String isa,
  String name, [
  List<String> files = const [],
]) =>
    '\t\t$id /* $name */ = {\n'
    '\t\t\tisa = $isa;\n'
    '\t\t\tbuildActionMask = 2147483647;\n'
    '\t\t\tfiles = (\n'
    '${files.map((file) => '\t\t\t\t$file,\n').join()}'
    '\t\t\t);\n'
    '\t\t\trunOnlyForDeploymentPostprocessing = 0;\n'
    '\t\t};\n';

String _configuration(String id, String name, [List<String> extra = const []]) {
  const runpath =
      'LD_RUNPATH_SEARCH_PATHS = (\n'
      '\t\t\t\t\t"\$(inherited)",\n'
      '\t\t\t\t\t"@executable_path/Frameworks",\n'
      '\t\t\t\t\t"@executable_path/../../Frameworks",\n'
      '\t\t\t\t);';
  final settings = [
    // Xcode bắt phần mở rộng dựng với YES. Vì vậy ShareViewController.openHostApp
    // gọi lệnh mở app chính qua bộ máy Objective-C, không gọi thẳng.
    'APPLICATION_EXTENSION_API_ONLY = YES;',
    'CLANG_ENABLE_MODULES = YES;',
    'CODE_SIGN_ENTITLEMENTS = ShareExtension/ShareExtension.entitlements;',
    'CURRENT_PROJECT_VERSION = "\$(FLUTTER_BUILD_NUMBER)";',
    'ENABLE_BITCODE = NO;',
    'GENERATE_INFOPLIST_FILE = NO;',
    'INFOPLIST_FILE = ShareExtension/Info.plist;',
    'IPHONEOS_DEPLOYMENT_TARGET = 15.0;',
    runpath,
    'MARKETING_VERSION = "\$(FLUTTER_BUILD_NAME)";',
    'PRODUCT_BUNDLE_IDENTIFIER = $shareExtensionBundleId;',
    'PRODUCT_NAME = "\$(TARGET_NAME)";',
    'SKIP_INSTALL = YES;',
    ...extra,
    'SWIFT_VERSION = 5.0;',
    'TARGETED_DEVICE_FAMILY = "1,2";',
    'VERSIONING_SYSTEM = "apple-generic";',
  ];
  return '\t\t$id /* $name */ = {\n'
      '\t\t\tisa = XCBuildConfiguration;\n'
      '\t\t\tbaseConfigurationReference = $_xcconfigRef '
      '/* ShareExtension.xcconfig */;\n'
      '\t\t\tbuildSettings = {\n'
      '${settings.map((setting) => '\t\t\t\t$setting\n').join()}'
      '\t\t\t};\n'
      '\t\t\tname = $name;\n'
      '\t\t};\n';
}

String _insertIntoSection(String text, String isa, List<String> objects) =>
    _insertBefore(text, '/* End $isa section */', objects.join());

/// Sửa đúng một đối tượng (từ `<mã> /* tên */ = {` tới `\t\t};`).
String _editObject(String text, String header, String Function(String) edit) {
  final start = _singleIndex(text, '\t\t$header = {\n');
  final end = text.indexOf('\n\t\t};\n', start);
  if (end < 0) {
    throw StateError('Unexpected project.pbxproj: "$header" has no end.');
  }
  return text.substring(0, start) +
      edit(text.substring(start, end)) +
      text.substring(end);
}

String _insertBefore(String text, String anchor, String insertion) {
  final index = _singleIndex(text, anchor);
  return text.substring(0, index) + insertion + text.substring(index);
}

String _insertAfter(String text, String anchor, String insertion) {
  final index = _singleIndex(text, anchor) + anchor.length;
  return text.substring(0, index) + insertion + text.substring(index);
}

int _singleIndex(String text, String anchor) {
  final index = text.indexOf(anchor);
  if (index < 0 || text.indexOf(anchor, index + anchor.length) >= 0) {
    throw StateError(
      'Unexpected file content: "${anchor.trim()}" must appear exactly once.',
    );
  }
  return index;
}
