import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';

Map<String, Object?> _payload(Map<String, Object?> extra) => {
  'data': {
    'discovery': {
      'version': '1',
      'instance_id': '11111111-1111-4111-8111-111111111111',
      'domain': 'chat.company.example',
      'zone': {'name': 'C', 'status': 'active', 'registration_mode': 'open'},
      'runtime': {
        'app_name': 'C',
        'app_version': 's',
        'server_version': 's',
        'api_contract_version': 1,
        'minimum_supported_mobile_version': '1.1.0',
        'api_base_url': 'https://chat.company.example',
        'ws_base_url': 'wss://chat.company.example/ws',
      },
      'capabilities': {
        'self_hosted': true,
        'chat': true,
        'moderation': true,
        'reporting': true,
        'blocking': true,
        'account_deletion': true,
        'legal_acceptance': true,
        ...extra,
      },
      'deployment': {'status': 'ready'},
    },
  },
};

SelfHostedCapabilities _caps(Map<String, Object?> extra) =>
    SelfHostedServerDiscovery.fromApiResponse(
      payload: _payload(extra),
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    ).capabilities;

void main() {
  test('cờ Sổ hoá đơn: thiếu = tắt, lưu lại được', () {
    expect(_caps(const {}).invoices, isFalse);
    expect(_caps(const {'invoices': true}).invoices, isTrue);
    expect(_caps(const {'invoices': true}).toJson()['invoices'], isTrue);
  });

  test('thiếu cờ nhãn dán / vị trí / trạng thái = ẩn', () {
    final caps = _caps(const {});
    expect(caps.stickers, isFalse);
    expect(caps.locations, isFalse);
    expect(caps.userStatus, isFalse);
  });

  test('đọc đủ ba cờ, từng cờ độc lập, giữ qua bản lưu', () {
    final caps = _caps(const {'stickers': true, 'user_status': true});
    expect(caps.stickers, isTrue);
    expect(caps.locations, isFalse);
    expect(caps.userStatus, isTrue);
    expect(caps.toJson()['stickers'], isTrue);
    expect(caps.toJson()['locations'], isFalse);
  });
}
