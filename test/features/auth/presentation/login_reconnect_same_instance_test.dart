import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';
import 'package:webtui_chat/features/auth/presentation/controllers/login_controller.dart';

SelfHostedServerDiscovery _discovery({
  String instanceId = '11111111-1111-4111-8111-111111111111',
  String host = 'chat.company.example',
}) => SelfHostedServerDiscovery(
  instanceId: instanceId,
  discoveryVersion: '1',
  domain: host,
  name: 'Máy chủ thử',
  apiBaseUri: Uri.parse('https://$host'),
  wsBaseUri: Uri.parse('wss://$host/ws'),
  registrationMode: 'closed',
  appVersion: '1.0.0',
  apiContractVersion: 1,
  serverVersion: '1.0.0',
  minimumSupportedMobileVersion: '1.0.0',
  capabilities: const SelfHostedCapabilities(),
  zoneKind: 'dedicated',
);

void main() {
  group('kết nối lại đúng máy chủ đang lưu (giữ phiên VPSTTT IDE)', () {
    final server = _discovery();

    test('mở app lúc mạng lỗi rồi kết nối lại cùng máy chủ: không phải đổi '
        'máy chủ', () {
      expect(
        isReconnectToStoredInstance(
          activeDiscovery: null,
          storedScopeId: server.instanceScope.storageId,
          discovery: server,
        ),
        isTrue,
      );
    });

    test('máy chủ khác (khác mã hoặc khác địa chỉ): là đổi máy chủ thật', () {
      for (final other in [
        _discovery(instanceId: '22222222-2222-4222-8222-222222222222'),
        _discovery(host: 'chat.other.example'),
      ]) {
        expect(
          isReconnectToStoredInstance(
            activeDiscovery: null,
            storedScopeId: server.instanceScope.storageId,
            discovery: other,
          ),
          isFalse,
        );
      }
    });

    test('chưa lưu máy chủ nào hoặc đang có discovery: không coi là kết nối '
        'lại', () {
      for (final stored in [null, '', '   ']) {
        expect(
          isReconnectToStoredInstance(
            activeDiscovery: null,
            storedScopeId: stored,
            discovery: server,
          ),
          isFalse,
        );
      }
      expect(
        isReconnectToStoredInstance(
          activeDiscovery: _discovery(host: 'chat.other.example'),
          storedScopeId: server.instanceScope.storageId,
          discovery: server,
        ),
        isFalse,
      );
    });
  });
}
