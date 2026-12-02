import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_access.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_confirmation.dart';

void main() {
  late Duration monotonic;
  late DateTime wall;

  IdeDeviceConfirmation tracker() =>
      IdeDeviceConfirmation(monotonic: () => monotonic, wall: () => wall);

  void advance(Duration by, {bool sleeping = false}) {
    // Máy ngủ: đồng hồ đơn điệu đứng, giờ thật vẫn chạy.
    if (!sleeping) monotonic += by;
    wall = wall.add(by);
  }

  setUp(() {
    monotonic = const Duration(hours: 1);
    wall = DateTime.utc(2026, 12, 2, 9);
  });

  group('IdeDeviceConfirmation', () {
    test('chưa xác nhận thì phải hỏi', () {
      expect(tracker().isFresh, isFalse);
    });

    test('trong 5 phút thì khỏi hỏi, quá 5 phút thì hỏi lại', () {
      final t = tracker()..markConfirmed();
      advance(const Duration(minutes: 5));
      expect(t.isFresh, isTrue);
      advance(const Duration(seconds: 1));
      expect(t.isFresh, isFalse);
    });

    test('còn dùng IDE thì tính hạn lại từ lần cuối', () {
      final t = tracker()..markConfirmed();
      advance(const Duration(minutes: 4));
      t.markUsed(t.generation);
      advance(const Duration(minutes: 4));
      expect(t.isFresh, isTrue);
    });

    test('dùng IDE liền hơn 5 phút rồi mới rời: hạn tính từ lúc rời', () {
      final t = tracker()..markConfirmed();
      advance(const Duration(minutes: 20));
      t.markUsed(t.generation);
      advance(const Duration(minutes: 3));
      expect(t.isFresh, isTrue);
    });

    test('chưa xác nhận lần nào thì markUsed không mở hạn', () {
      final t = tracker()..markUsed(0);
      expect(t.isFresh, isFalse);
    });

    test('lần xác nhận đã bị xoá thì markUsed của màn cũ không mở lại hạn', () {
      final t = tracker()..markConfirmed();
      final old = t.generation;
      t.clear();
      expect(t.generation, isNot(old));
      t.markUsed(old);
      expect(t.isFresh, isFalse);
      // Xác nhận lại ở lượt mới rồi màn cũ mới báo rời: vẫn không tính.
      t.markConfirmed();
      advance(const Duration(minutes: 4));
      t.markUsed(old);
      advance(const Duration(minutes: 2));
      expect(t.isFresh, isFalse);
    });

    test('máy ngủ (đồng hồ đơn điệu đứng): giờ thật vẫn làm hết hạn', () {
      final t = tracker()..markConfirmed();
      advance(const Duration(minutes: 30), sleeping: true);
      expect(t.isFresh, isFalse);
    });

    test('lùi giờ máy không kéo dài được hạn', () {
      final t = tracker()..markConfirmed();
      monotonic += const Duration(minutes: 10);
      wall = wall.subtract(const Duration(minutes: 1));
      expect(t.isFresh, isFalse);
    });

    test('giờ lùi ngay sau khi xác nhận: coi như hết hạn', () {
      final t = tracker()..markConfirmed();
      wall = wall.subtract(const Duration(seconds: 1));
      expect(t.isFresh, isFalse);
    });

    test('clear xoá lần xác nhận', () {
      final t = tracker()..markConfirmed();
      t.clear();
      expect(t.isFresh, isFalse);
    });
  });

  group('ideDeviceConfirmationProvider', () {
    late StateProvider<String?> token;
    late StateProvider<Uri> server;
    late StateProvider<bool> enabled;

    ProviderContainer container() {
      token = StateProvider<String?>((_) => 'tok-a');
      server = StateProvider<Uri>((_) => Uri.parse('https://chat.example'));
      enabled = StateProvider<bool>((_) => true);
      final c = ProviderContainer(
        overrides: [
          authAccessTokenProvider.overrideWith((ref) => ref.watch(token)),
          activeServerUriProvider.overrideWith((ref) => ref.watch(server)),
          ideWebEnabledProvider.overrideWith((ref) => ref.watch(enabled)),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    IdeDeviceConfirmation confirmed(ProviderContainer c) {
      final t = c.read(ideDeviceConfirmationProvider)..markConfirmed();
      expect(t.isFresh, isTrue);
      return t;
    }

    test('đăng xuất: xoá', () async {
      final c = container();
      final t = confirmed(c);
      c.read(token.notifier).state = null;
      await c.pump();
      expect(t.isFresh, isFalse);
    });

    test('đổi tài khoản: xoá', () async {
      final c = container();
      final t = confirmed(c);
      c.read(token.notifier).state = 'tok-b';
      await c.pump();
      expect(t.isFresh, isFalse);
    });

    test('đọc lại cùng phiên: giữ', () async {
      final c = container();
      final t = confirmed(c);
      c.invalidate(authAccessTokenProvider);
      await c.read(authAccessTokenProvider.future);
      await c.pump();
      expect(t.isFresh, isTrue);
    });

    test('đổi máy chủ: xoá', () async {
      final c = container();
      final t = confirmed(c);
      c.read(server.notifier).state = Uri.parse('https://other.example');
      await c.pump();
      expect(t.isFresh, isFalse);
    });

    test('mất quyền IDE: xoá', () async {
      final c = container();
      final t = confirmed(c);
      c.read(enabled.notifier).state = false;
      await c.pump();
      expect(t.isFresh, isFalse);
    });
  });
}
