import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/flavor/app_config.dart';
import 'package:webtui_chat/app/flavor/app_flavor.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/workspace_modules.dart';
import 'package:webtui_chat/features/embedded_web/application/embedded_web_access.dart';

/// Ô AutoSocial ở tab Công việc: chỉ máy chủ nội bộ VPSTTT đã bật và có địa chỉ
/// hợp lệ (đọc chặt như địa chỉ IDE).
SelfHostedServerDiscovery _discovery({
  String domain = 'chat.vpsttt.com',
  String kind = 'vpsttt_internal',
  Object? enabled = true,
  Object? url = 'https://autosocial.vpsttt.vn',
}) => SelfHostedServerDiscovery.fromApiResponse(
  requestedServer: Uri.parse('https://$domain'),
  mobileVersion: '1.2.0',
  payload: {
    'data': {
      'version': '1',
      'instance_id': '11111111-1111-4111-8111-111111111111',
      'domain': domain,
      'zone': {'status': 'active', 'name': 'Test', 'kind': kind},
      'runtime': {
        'api_base_url': 'https://$domain',
        'ws_base_url': 'wss://$domain/ws',
        'api_contract_version': 1,
        'server_version': '1.0.0',
        'app_version': '1.0.0',
        'minimum_supported_mobile_version': '1.0.0',
        'autosocial_web_url': ?url,
      },
      'deployment': {'status': 'ready'},
      'capabilities': {
        'self_hosted': true,
        'chat': true,
        'moderation': true,
        'reporting': true,
        'blocking': true,
        'account_deletion': true,
        'legal_acceptance': true,
        'ide': false,
        'ide_web': false,
        'autosocial_web': ?enabled,
      },
    },
  },
);

ProviderContainer _container(SelfHostedServerDiscovery? discovery) {
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(AppConfig.fromFlavor(AppFlavor.dev)),
      activeServerDiscoveryProvider.overrideWithValue(discovery),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Set<String> _enabledTiles(SelfHostedServerDiscovery? discovery) => {
  for (final module in _container(discovery).read(workspaceModulesProvider))
    if (module.enabled) module.id,
};

void main() {
  // Nền mặc định của flutter_test là Android.
  test('bật đủ điều kiện: hiện ô AutoSocial, mở đúng địa chỉ máy chủ báo', () {
    final discovery = _discovery();
    expect(discovery.autosocialWebEnabled, isTrue);
    expect(_enabledTiles(discovery), {'autosocial'});
    final page = _container(discovery).read(autosocialWebPageProvider);
    expect(page?.id, 'autosocial');
    expect(page?.startUri, Uri.parse('https://autosocial.vpsttt.vn'));
    expect(
      _container(discovery)
          .read(workspaceModulesProvider)
          .firstWhere((module) => module.id == 'autosocial')
          .routeFor('ws-1'),
      autosocialWebRoutePath,
    );
  });

  test('thiếu một điều kiện là tắt', () {
    for (final discovery in [
      _discovery(enabled: false),
      _discovery(enabled: null),
      _discovery(enabled: 'true'),
      _discovery(url: null),
      _discovery(kind: 'dedicated'),
      // Máy chủ khách tự dựng (không phải chat.vpsttt.com) không có tiện ích nội bộ.
      _discovery(domain: 'chat.company.example'),
    ]) {
      expect(discovery.autosocialWebEnabled, isFalse);
      expect(_enabledTiles(discovery), isNot(contains('autosocial')));
      expect(_container(discovery).read(autosocialWebPageProvider), isNull);
    }
    expect(_enabledTiles(null), isEmpty);
  });

  test('địa chỉ: đọc chặt, chuẩn hoá; sai dạng coi như tắt', () {
    final cases = {
      'https://autosocial.vpsttt.vn': 'https://autosocial.vpsttt.vn',
      'https://autosocial.vpsttt.vn/': 'https://autosocial.vpsttt.vn',
      'https://AutoSocial.vpsttt.vn:443': 'https://autosocial.vpsttt.vn',
      'https://social.example.com:8443/app/':
          'https://social.example.com:8443/app',
    };
    cases.forEach((raw, normalized) {
      expect(
        _discovery(url: raw).autosocialWebUri,
        Uri.parse(normalized),
        reason: raw,
      );
    });
    for (final url in const [
      'http://autosocial.vpsttt.vn',
      'https://a@autosocial.vpsttt.vn',
      'https://autosocial.vpsttt.vn/?x=1',
      'https://autosocial.vpsttt.vn/#x',
      'https://autosocial.vpsttt.vn/a/../b',
      'https://autosocial.vpsttt.vn/a/%2E%2E/b',
      // Trùng tên miền chat / host nhúng IDE: khác origin mới được nhúng.
      'https://chat.vpsttt.com',
      'https://ide.chat.vpsttt.com',
      'javascript:alert(1)',
      'autosocial.vpsttt.vn',
      '',
    ]) {
      final discovery = _discovery(url: url);
      expect(discovery.autosocialWebUri, isNull, reason: url);
      expect(discovery.autosocialWebEnabled, isFalse, reason: url);
    }
    expect(_discovery(url: 42).autosocialWebUri, isNull);
  });

  test('không trùng host của API / trang quản trị hay trang đăng nhập IDE', () {
    // API ở host riêng (khác tên miền chat): AutoSocial trỏ vào đó bị bỏ.
    final apiHost = SelfHostedServerDiscovery.fromApiResponse(
      requestedServer: Uri.parse('https://chat.vpsttt.com'),
      mobileVersion: '1.2.0',
      payload: {
        'data': {
          'version': '1',
          'instance_id': '11111111-1111-4111-8111-111111111111',
          'domain': 'chat.vpsttt.com',
          'zone': {
            'status': 'active',
            'name': 'Test',
            'kind': 'vpsttt_internal',
          },
          'runtime': {
            'api_base_url': 'https://chat.vpsttt.com',
            'ws_base_url': 'wss://chat.vpsttt.com/ws',
            'api_contract_version': 1,
            'server_version': '1.0.0',
            'app_version': '1.0.0',
            'minimum_supported_mobile_version': '1.0.0',
            'ide_web_auth_base_url': 'https://login.ide.example',
            'autosocial_web_url': 'https://login.ide.example',
          },
          'deployment': {'status': 'ready'},
          'capabilities': {
            'self_hosted': true,
            'chat': true,
            'moderation': true,
            'reporting': true,
            'blocking': true,
            'account_deletion': true,
            'legal_acceptance': true,
            'autosocial_web': true,
          },
        },
      },
    );
    expect(apiHost.autosocialWebUri, isNull);
    expect(apiHost.autosocialWebEnabled, isFalse);
  });

  test('bản discovery lưu trên máy giữ cờ và địa chỉ AutoSocial', () {
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: _discovery().toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.capabilities.autosocialWeb, isTrue);
    expect(
      restored.autosocialWebUri,
      Uri.parse('https://autosocial.vpsttt.vn'),
    );
    expect(restored.autosocialWebEnabled, isTrue);
  });
}
