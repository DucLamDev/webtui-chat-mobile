// Bộ dữ liệu thử dùng chung (đặc tả E2EE v1, mục 9): mọi ca đúng phải khớp
// từng byte (cả chiều đọc lẫn chiều dựng lại), mọi ca tấn công phải dừng với
// đúng nhóm lỗi "expect".
import 'package:flutter_test/flutter_test.dart';

import 'support/e2ee_vectors.dart';

typedef _Check = Future<void> Function(Json v);

void main() {
  final doc = loadVectors();

  test('định dạng và độ phủ của bộ dữ liệu thử', () {
    expect(doc['format'], 'chathub-e2ee-vectors');
    expect(doc['version'], 1);
    // Như DisallowUnknownFields của bản Go: không có trường lạ.
    expect(unknownTopLevelFields(doc), isEmpty);
    final invalid = listOf(doc, 'invalid');
    final checks = <String, int>{};
    final expects = <String, int>{};
    for (final iv in invalid) {
      checks.update(iv['check'] as String, (n) => n + 1, ifAbsent: () => 1);
      expects.update(iv['expect'] as String, (n) => n + 1, ifAbsent: () => 1);
    }
    // Mỗi bước kiểm phải có ca tấn công, mỗi nhóm lỗi phải xuất hiện.
    for (final c in const [
      'recovery_code_parse',
      'secret_storage',
      'device_list',
      'epoch',
      'envelope',
      'message',
      'file',
      'backup',
      'history',
      'membership',
      'link_scan',
      'link',
      'safety_number',
    ]) {
      expect(checks[c] ?? 0, greaterThan(0), reason: 'bước kiểm $c');
    }
    for (final e in const [
      'malformed',
      'unsupported',
      'signature',
      'decrypt',
      'mismatch',
      'recovery_code',
      'record_by_removed_device',
    ]) {
      expect(expects[e] ?? 0, greaterThan(0), reason: 'nhóm lỗi $e');
    }
    // Mỗi nhóm luật phải có ca thử.
    for (final group in const [
      'epoch_sendable',
      'epoch_membership',
      'key_request',
      'sender_device',
      'member_at',
      'edit',
      'edit_order',
      'edit_apply',
    ]) {
      expect(listOf(doc, group), isNotEmpty, reason: 'nhóm $group');
    }
  });

  final groups = <String, _Check>{
    'recovery_code': checkRecoveryVector,
    'secret_storage': (v) => checkSecretStorageVector(v, rebuild: true),
    'device_list': (v) => checkDeviceListVector(v, rebuild: true),
    'epoch': (v) => checkEpochVector(v, rebuild: true),
    'epoch_sendable': checkEpochSendableVector,
    'epoch_membership': checkEpochMembershipVector,
    'key_request': checkKeyRequestVector,
    'sender_device': checkSenderDeviceVector,
    'member_at': checkMemberAtVector,
    'edit': checkEditVector,
    'edit_order': checkEditOrderVector,
    'edit_apply': checkEditApplyVector,
    'envelope': (v) => checkEnvelopeVector(v, rebuild: true),
    'message': (v) => checkMessageVector(v, rebuild: true),
    'file': (v) => checkFileVector(v, rebuild: true),
    'backup': (v) => checkBackupVector(v, rebuild: true),
    'history': (v) => checkHistoryVector(v, rebuild: true),
    'membership': (v) => checkMembershipVector(v, rebuild: true),
    'link_scan': checkLinkScan,
    'link': (v) => checkLinkVector(v, rebuild: true),
    'safety_number': checkSafetyVector,
  };

  group('ca đúng', () {
    for (final entry in groups.entries) {
      // link_scan đọc cùng các mục "link" như Go.
      final source = entry.key == 'link_scan' ? 'link' : entry.key;
      for (final v in listOf(doc, source)) {
        test('${entry.key}/${v['name']}', () async {
          final err = await capture(() async {
            checkKnownFields(entry.key, v);
            await entry.value(v);
          });
          expect(errCategory(err), 'ok');
        });
      }
    }
  });

  group('ca tấn công', () {
    for (final iv in listOf(doc, 'invalid')) {
      test('${iv['check']}/${iv['name']}', () async {
        final err = await capture(() => runInvalid(iv));
        expect(errCategory(err), iv['expect'], reason: '$err');
      });
    }
  });
}
