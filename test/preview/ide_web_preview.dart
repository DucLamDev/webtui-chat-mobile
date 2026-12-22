// Điểm vào chỉ để xem giao diện màn VPSTTT IDE (không vào bản phát hành). Dùng
// khung giả thay WebView, không gọi máy chủ. `vpsttt-app run --target` chỉ nhận tệp
// trong lib/: chép tạm tệp này và support/fakes.dart vào lib/ ở một worktree riêng,
// sửa lại dòng import, không commit.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/platform/biometric_auth_service.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/announcements/presentation/controllers/announcement_providers.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_access.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_bridge_dispatcher.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_confirmation.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_keys.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_prompter.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_providers.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_session_cleaner.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_use_cases.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_view.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_device_key.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_host_policy.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_launch.dart';
import 'package:webtui_chat/features/ide_web/presentation/screens/ide_web_screen.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_floating_back.dart';
import 'package:webtui_chat/features/ide_web/presentation/widgets/ide_web_prompt_sheet.dart';
import 'package:webtui_chat/features/invoices/presentation/controllers/invoice_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/controllers/work_hub_providers.dart';
import 'package:webtui_chat/features/work_hub/presentation/widgets/work_apps_grid.dart';

import '../features/ide_web/support/fakes.dart';

void main() => runApp(const _PreviewApp());

class _PreviewApp extends StatelessWidget {
  const _PreviewApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: WebTuiTheme.light(),
    darkTheme: WebTuiTheme.dark(),
    builder: (context, child) {
      WebTuiColors.apply(Theme.of(context).brightness);
      return child!;
    },
    home: const _Menu(),
  );
}

FakeIdeWebRepository _repository(Result<IdeWebLaunch> launch) =>
    FakeIdeWebRepository(launch: launch);

final _scenes = <String, FakeIdeWebRepository Function()>{
  'Đang mở': () =>
      _repository(Success(testBrowserLaunch()))..launchGate = Completer<void>(),
  'Chờ trình duyệt': () => _repository(Success(testBrowserLaunch())),
  'Trang IDE': () => _repository(Success(testDirectLaunch())),
  'Đang tải trang': () => _repository(Success(testDirectLaunch())),
  'Chưa kết nối được': () => _repository(failResult(FailureKind.network)),
  'Mở quá nhiều lần': () => _repository(failResult(FailureKind.rateLimited)),
  'Quản trị tắt': () =>
      _repository(failResult(FailureKind.forbidden, code: 'IDE_WEB_DISABLED')),
  'Chưa được cấp quyền': () => _repository(
    failResult(FailureKind.forbidden, code: 'IDE_WEB_NOT_ALLOWED'),
  ),
  'Hết hạn': () => _repository(
    failResult(FailureKind.unknown, code: 'IDE_WEB_LAUNCH_EXPIRED'),
  ),
  'WebView cũ': () => _repository(Success(testDirectLaunch())),
  'Xác nhận chủ máy': () => _repository(Success(testDirectLaunch())),
  'Huỷ mở khoá': () => _repository(Success(testDirectLaunch())),
  'Máy chưa đặt khoá': () => _repository(Success(testDirectLaunch())),
};

/// Hộp hỏi chủ máy giả theo cảnh: mặc định xác nhận ngay.
Future<DeviceConfirmResult> Function(String) _owner(String scene) =>
    switch (scene) {
      // Hộp hệ thống "đang mở" mãi để xem màn chờ.
      'Xác nhận chủ máy' => (_) => Completer<DeviceConfirmResult>().future,
      'Huỷ mở khoá' => (_) async => DeviceConfirmResult.cancelled,
      'Máy chưa đặt khoá' => (_) async => DeviceConfirmResult.noLock,
      _ => (_) async => DeviceConfirmResult.ok,
    };

final _prompts = <String, IdeWebPrompt>{
  'Hỏi đăng ký khoá': const IdeWebCreateKeyPrompt(IdeWebKeyPurpose.possession),
  'Hỏi lưu tệp': const IdeWebSaveFilePrompt(
    name: 'bao-cao-thang-11.pdf',
    bytes: 2400000,
  ),
  'Hỏi micro': const IdeWebMicrophonePrompt(),
  'Hỏi liên kết ngoài': IdeWebExternalLinkPrompt(
    Uri.parse('https://example.com/tai-lieu'),
  ),
};

/// Tên các cảnh, theo thứ tự trong danh sách.
List<String> get previewScenes => [
  ..._scenes.keys,
  ..._prompts.keys,
  'Chỉ báo đang thu',
  'Ô trong lưới',
];

class _Menu extends StatelessWidget {
  const _Menu();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Xem thử VPSTTT IDE')),
    body: ListView(
      children: [
        for (final scene in _scenes.entries)
          ListTile(
            title: Text(scene.key),
            onTap: () => _open(
              context,
              _Scene(
                repository: scene.value(),
                supported: scene.key != 'WebView cũ',
                pageLoading: scene.key == 'Đang tải trang',
                owner: _owner(scene.key),
              ),
            ),
          ),
        for (final prompt in _prompts.entries)
          ListTile(
            title: Text(prompt.key),
            onTap: () => Navigator.of(context).push(
              ideWebPromptRoute(
                context: context,
                prompt: prompt.value,
                host: testBase.host,
                onVisibilityChanged: () {},
              ),
            ),
          ),
        ListTile(
          title: const Text('Chỉ báo đang thu'),
          onTap: () => _open(context, const _MicScene()),
        ),
        ListTile(
          title: const Text('Nút đã kéo sang phải'),
          onTap: () => _open(context, const _MicScene(right: true)),
        ),
        ListTile(
          title: const Text('Ô trong lưới'),
          onTap: () => _open(context, const _TileScene()),
        ),
      ],
    ),
  );

  static void _open(BuildContext context, Widget child) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => child)),
  );
}

class _Scene extends StatelessWidget {
  const _Scene({
    required this.repository,
    required this.supported,
    this.pageLoading = false,
    required this.owner,
  });

  final FakeIdeWebRepository repository;
  final bool supported;

  /// Trang giả không báo tải xong, dừng ở 45%: xem màn đang mở lúc tải trang.
  final bool pageLoading;
  final IdeDeviceConfirmer owner;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      ideWebEnabledProvider.overrideWithValue(true),
      ideWebHostPolicyProvider.overrideWithValue(
        IdeWebHostPolicy(testBase, testAuthBase),
      ),
      authAccessTokenProvider.overrideWith((_) async => 'token'),
      ideWebRepositoryProvider.overrideWithValue(repository),
      ideWebPendingStoreProvider.overrideWithValue(FakePendingStore()),
      ideWebSessionReaderProvider.overrideWithValue(
        IdeWebSessionReader(
          tokens: FakeTokenRepository(),
          currentUserId: () async => 'user-1',
        ),
      ),
      ideWebSessionCleanerProvider.overrideWithValue(
        IdeWebSessionCleaner(
          data: FakeDataCleaner(),
          markers: MemoryMarkerStore(),
        ),
      ),
      ideWebDeviceKeysProvider.overrideWithValue(
        IdeWebDeviceKeys(chip: FakeKeyChip(), store: MemoryKeyStore()),
      ),
      ideWebAppInfoProvider.overrideWithValue(
        const IdeWebAppInfo(
          appVersion: '1',
          platform: 'android',
          osVersion: '15',
        ),
      ),
      ideWebBrowserProvider.overrideWithValue(FakeBrowser()),
      ideWebViewFactoryProvider.overrideWithValue((_) {
        final view = FakeIdeWebView()
          ..supported = supported
          ..autoShow = !pageLoading;
        if (pageLoading) {
          Timer(
            const Duration(milliseconds: 300),
            () => view.add(const IdeWebPageProgress(45)),
          );
        }
        return view;
      }),
      // Mỗi cảnh một bộ đếm riêng: luôn hỏi khi vào.
      ideDeviceConfirmationProvider.overrideWithValue(IdeDeviceConfirmation()),
      ideDeviceConfirmerProvider.overrideWithValue(owner),
      // Bản xem trước vẽ nút như máy có Face ID.
      ideDeviceBiometryProvider.overrideWith(
        (ref) async => DeviceBiometry.faceId,
      ),
    ],
    child: const IdeWebScreen(),
  );
}

class _MicScene extends StatelessWidget {
  const _MicScene({this.right = false});

  final bool right;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      ideWebBackDockProvider.overrideWith(
        (_) => IdeWebBackDock(right: right, y: right ? 0.6 : 1),
      ),
    ],
    child: Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(child: FakeIdeWebView().build()),
            Positioned.fill(
              child: IdeWebFloatingBack(
                onPressed: () => Navigator.of(context).pop(),
                capturing: ValueNotifier<bool>(true),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TileScene extends StatelessWidget {
  const _TileScene();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Công việc')),
    body: ProviderScope(
      overrides: [
        workHubEnabledProvider.overrideWithValue(false),
        announcementsEnabledProvider.overrideWithValue(false),
        invoicesEnabledProvider.overrideWithValue(false),
      ],
      child: WorkAppsSection(
        workspaceId: 'ws',
        extraApps: [
          WorkAppItem(
            key: const Key('workspace_module_ide_web'),
            icon: Icons.terminal_rounded,
            color: workAppBlue,
            label: 'VPSTTT IDE',
            onTap: () {},
          ),
        ],
      ),
    ),
  );
}
