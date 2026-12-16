import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/diagnostics/client_error_queue.dart';
import 'package:webtui_chat/core/diagnostics/client_error_report.dart';
import 'package:webtui_chat/core/diagnostics/client_error_sanitizer.dart';
import 'package:webtui_chat/core/diagnostics/client_error_session.dart';

ClientErrorReport _report(
  String id, {
  String message = 'lỗi',
  String stack = '#0 a\n#1 b\n#2 c\n#3 d',
  ClientErrorKind kind = ClientErrorKind.flutter,
  DateTime? at,
  bool fatal = false,
  ClientErrorSession? session,
}) {
  return ClientErrorReport.fromError(
    id: id,
    kind: kind,
    fatal: fatal,
    message: message,
    stack: stack,
    platform: 'android',
    appVersion: '1.2.3',
    occurredAt: at ?? DateTime.utc(2026, 12, 16, 10),
    session: session,
  );
}

/// Chữ khác nhau cho từng số (số bị bỏ khi gộp lỗi trùng).
String _word(int value) => String.fromCharCodes(
  value.toString().codeUnits.map((unit) => unit - 0x30 + 0x6b),
);

void main() {
  group('lọc chữ nhạy cảm', () {
    test('token Bearer và chuỗi giống JWT', () {
      const jwt =
          'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123_-xyz';
      final text = sanitizeErrorText('lỗi Bearer abc.def-123 và $jwt hết hạn');
      expect(text, isNot(contains('abc.def-123')));
      expect(text, isNot(contains('eyJ')));
      expect(text, contains('Bearer [token]'));
      expect(text, contains('[jwt]'));
    });

    test('khoá bí mật dạng key=value và key: value', () {
      final text = sanitizeErrorText(
        'token=abc123 password: hunter2 "api_key": "k-9x" '
        "refresh_token='r1' Authorization: Bearer xyz",
      );
      for (final secret in ['abc123', 'hunter2', 'k-9x', 'r1', 'xyz']) {
        expect(text, isNot(contains(secret)), reason: secret);
      }
      expect(text, contains('token=[redacted]'));
      expect(text, contains('password: [redacted]'));
    });

    test('email', () {
      final text = sanitizeErrorText('Gửi cho an.nguyen+x@congty.vn lỗi');
      expect(text, 'Gửi cho [email] lỗi');
    });

    test('số điện thoại liền, có dấu cách / chấm / gạch, +84, 00', () {
      for (final phone in [
        '0912345678',
        '0912 345 678',
        '0912.345.678',
        '0912-345-678',
        '028 3822 1234',
        '+84912345678',
        '+84 912 345 678',
        '0084912345678',
      ]) {
        final text = sanitizeErrorText('gọi $phone nhé');
        expect(text, 'gọi [phone] nhé', reason: phone);
      }
    });

    test('URL giữ đường dẫn, bỏ tham số truy vấn và fragment', () {
      final text = sanitizeErrorText(
        'GET https://a.example.com/api/v1/files/7?token=SECRET&x=1#frag lỗi, '
        'webtui://chat/announcements/ab?workspaceId=w và /chat/open?code=XYZ',
      );
      expect(
        text,
        contains('https://a.example.com/api/v1/files/7?[query] lỗi'),
      );
      expect(text, contains('webtui://chat/announcements/ab?[query]'));
      expect(text, contains('/chat/open?[query]'));
      for (final secret in ['SECRET', 'workspaceId', 'frag', 'XYZ']) {
        expect(text, isNot(contains(secret)), reason: secret);
      }
    });

    test('địa chỉ IP và thư mục người dùng', () {
      final text = sanitizeErrorText(
        'kết nối 10.0.12.5 và fe80::1 lỗi tại /home/lan/app và /Users/lan/x',
      );
      expect(text, isNot(contains('10.0.12.5')));
      expect(text, isNot(contains('fe80::1')));
      expect(text, isNot(contains('lan')));
      expect(text, contains('/home/[user]'));
    });

    test('khoá dài trộn chữ số bị che; UUID và tên dài toàn chữ giữ', () {
      const key = 'a1B2c3D4e5F6g7H8i9J0k1L2m3N4o5P6q7';
      const uuid = '123e4567-e89b-12d3-a456-426614174000';
      const name = 'RenderObjectWithChildMixinAndSomethingLonger';
      final text = sanitizeErrorText(
        'khoá $key, mã sk_live_abcdefghijklmnop12, id $uuid, lớp $name',
      );
      expect(text, isNot(contains(key)));
      expect(text, isNot(contains('sk_live')));
      expect(text, contains(uuid));
      expect(text, contains(name));
    });

    test('tên tệp người dùng bị che, đường dẫn mã giữ', () {
      final text = sanitizeErrorText(
        'Không mở được /data/user/0/app/files/Hợp-đồng-lương.pdf tại '
        'package:webtui_chat/main.dart:1',
      );
      expect(text, isNot(contains('Hợp-đồng')));
      expect(text, contains('[file]'));
      expect(text, contains('package:webtui_chat/main.dart:1'));
    });

    test('chữ trong nháy kép bị che, kể cả chuỗi ngắn và nháy cong', () {
      final text = sanitizeErrorText(
        'Invalid argument(s): "hẹn 7h tối" và Text(“chào em”)',
      );
      expect(text, isNot(contains('hẹn')));
      expect(text, isNot(contains('chào em')));
      expect(text, contains('"…"'));
    });

    test('FormatException: bỏ đoạn nguồn (JSON / tin nhắn) ở dòng sau', () {
      final error = FormatException(
        'Unexpected character',
        '{text: chuyen khoan cho anh nhe}',
        1,
      );
      final text = sanitizeErrorText('Lỗi: $error');
      expect(text, startsWith('Lỗi: FormatException: Unexpected character'));
      expect(text, isNot(contains('chuyen khoan')));
      final noOffset = sanitizeErrorText(
        '${const FormatException('Bad', 'nội dung riêng tư')}',
      );
      expect(noOffset, isNot(contains('riêng tư')));
      final described = describeClientError(error);
      expect(described, 'FormatException: Unexpected character (at offset 1)');
    });

    test('chữ thường không bị che nhầm', () {
      const plain =
          "type 'Null' is not a subtype of type 'String' at 1699999\n"
          '#0 main (package:webtui_chat/main.dart:12:5)';
      expect(sanitizeErrorText(plain), plain);
    });
  });

  group('báo cáo', () {
    test('thông điệp 1000 và stack 16000 ký tự, không cắt giữa ký tự', () {
      final report = _report('a', message: 'ễ' * 3000, stack: 'x' * 40000);
      expect(report.message.runes.length, clientErrorMessageMax);
      expect(report.stack.length, clientErrorStackMax);
      final screen = ClientErrorReport.fromError(
        id: 'b',
        kind: ClientErrorKind.dart,
        fatal: false,
        message: 'm',
        stack: 's',
        platform: 'ios',
        appVersion: '1',
        occurredAt: DateTime.utc(2026),
        screen: 'y' * 500,
        osVersion: 'z' * 200,
      );
      expect(screen.screen!.length, clientErrorScreenMax);
      // Máy chủ cắt os_version ở 60 ký tự.
      expect(screen.osVersion!.length, 60);
    });

    test('JSON gửi máy chủ không kèm phiên; bản lưu có phiên', () {
      const session = ClientErrorSession(
        instanceScopeId: 'scope',
        userId: 'user',
        workspaceId: 'ws',
      );
      final report = _report('id-1', session: session);
      final json = report.toJson();
      expect(json['kind'], 'flutter');
      expect(json['occurred_at'], '2026-12-16T10:00:00.000Z');
      expect(json.containsKey('screen'), isFalse);
      expect(json.containsKey('session'), isFalse);
      final stored = ClientErrorReport.tryFromJson(report.toStorageJson());
      expect(stored?.id, 'id-1');
      expect(stored?.session, session);
      expect(ClientErrorReport.tryFromJson({'id': 'x'}), isNull);
      expect(ClientErrorReport.tryFromJson('rác'), isNull);
    });
  });

  group('hàng chờ', () {
    final now = DateTime.utc(2026, 12, 16, 10, 5);

    test('gộp lỗi trùng trong 1 phút, tách khi quá 1 phút hoặc khác loại', () {
      var queue = <ClientErrorReport>[];
      queue = enqueueClientError(queue, _report('1'), now);
      queue = enqueueClientError(
        queue,
        _report('2', at: DateTime.utc(2026, 12, 16, 10, 0, 30)),
        now,
      );
      expect(queue.map((r) => r.id), ['1']);
      queue = enqueueClientError(
        queue,
        _report('3', at: DateTime.utc(2026, 12, 16, 10, 1, 1)),
        now,
      );
      expect(queue.map((r) => r.id), ['1', '3']);
      queue = enqueueClientError(
        queue,
        _report(
          '4',
          kind: ClientErrorKind.dart,
          at: DateTime.utc(2026, 12, 16, 10, 1, 2),
        ),
        now,
      );
      expect(queue.length, 3);
      // Khác ở dòng thứ 4 của stack thì vẫn là cùng lỗi.
      queue = enqueueClientError(
        queue,
        _report(
          '5',
          stack: '#0 a\n#1 b\n#2 c\n#3 khác',
          at: DateTime.utc(2026, 12, 16, 10, 1, 3),
        ),
        now,
      );
      expect(queue.length, 3);
    });

    test('số / mã hex khác nhau vẫn là cùng một lỗi (như máy chủ gộp)', () {
      final a = _report(
        'a',
        message: 'RenderFlex overflowed by 12 pixels, index 3 of 0x1f2e',
        stack: '#0 f (package:x/a.dart:10:3)',
      );
      final b = _report(
        'b',
        message: 'RenderFlex overflowed by 7 pixels, index 41 of 0xab',
        stack: '#0 f (package:x/a.dart:11:9)',
      );
      expect(a.dedupeKey, b.dedupeKey);
      expect(enqueueClientError([a], b, now).map((r) => r.id), ['a']);
    });

    test('cùng lỗi nhưng khác tài khoản thì không gộp', () {
      const first = ClientErrorSession(instanceScopeId: 's', userId: 'u1');
      const second = ClientErrorSession(instanceScopeId: 's', userId: 'u2');
      final a = _report('a', session: first);
      final b = _report('b', session: second);
      expect(enqueueClientError([a], b, now).length, 2);
    });

    test('tối đa 50 bản: bỏ bản thường cũ nhất trước, giữ bản fatal', () {
      var queue = <ClientErrorReport>[
        _report('fatal-0', message: 'sập', fatal: true, at: now),
      ];
      for (var i = 0; i < 60; i++) {
        queue = enqueueClientError(
          queue,
          _report('r$i', message: 'lỗi ${_word(i)}', at: now),
          now,
        );
      }
      expect(queue.length, clientErrorQueueLimit);
      expect(queue.first.id, 'fatal-0');
      expect(queue[1].id, 'r11');
      expect(queue.last.id, 'r59');
    });

    test('toàn bản fatal thì bỏ bản fatal cũ nhất', () {
      final queue = pruneClientErrors([
        for (var i = 0; i < 55; i++)
          _report('f$i', message: 'sập ${_word(i)}', fatal: true, at: now),
      ], now);
      expect(queue.length, clientErrorQueueLimit);
      expect(queue.first.id, 'f5');
    });

    test('bỏ bản quá 7 ngày', () {
      final old = _report(
        'old',
        at: now.subtract(const Duration(days: 7, minutes: 1)),
      );
      final edge = _report(
        'edge',
        message: 'khác',
        at: now.subtract(const Duration(days: 6, hours: 23)),
      );
      final queue = enqueueClientError(
        [old, edge],
        _report('new', message: 'mới', at: now),
        now,
      );
      expect(queue.map((r) => r.id), ['edge', 'new']);
    });

    test('lô gửi tối đa 20 bản', () {
      final queue = [
        for (var i = 0; i < 45; i++) _report('r$i', message: 'lỗi $i'),
      ];
      expect(nextClientErrorBatch(queue).length, clientErrorBatchLimit);
      expect(nextClientErrorBatch(queue.sublist(40)).length, 5);
      // Thân quá lớn thì chia nhỏ nhưng luôn có ít nhất một bản.
      expect(nextClientErrorBatch(queue, maxBytes: 10).length, 1);
    });

    test('chỉ báo cáo cùng tài khoản hoặc chưa gắn phiên mới gửi được', () {
      const current = ClientErrorSession(
        instanceScopeId: 's1',
        userId: 'u1',
        workspaceId: 'ws-now',
      );
      final own = _report(
        'own',
        session: const ClientErrorSession(
          instanceScopeId: 's1',
          userId: 'u1',
          workspaceId: 'ws-old',
        ),
      );
      final otherUser = _report(
        'other-user',
        session: const ClientErrorSession(instanceScopeId: 's1', userId: 'u2'),
      );
      final otherServer = _report(
        'other-server',
        session: const ClientErrorSession(instanceScopeId: 's2', userId: 'u1'),
      );
      final untagged = _report('untagged');
      expect(clientErrorBelongsTo(own, current), isTrue);
      expect(clientErrorBelongsTo(otherUser, current), isFalse);
      expect(clientErrorBelongsTo(otherServer, current), isFalse);
      expect(clientErrorBelongsTo(untagged, current), isTrue);
      expect(clientErrorTargetWorkspace(own, current), 'ws-old');
      expect(clientErrorTargetWorkspace(untagged, current), 'ws-now');
    });
  });
}
