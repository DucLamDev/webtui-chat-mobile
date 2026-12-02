import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/platform/biometric_auth_service.dart';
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

    test('lý do không hỏi được lúc bấm mở: xác nhận xong / clear thì xoá', () {
      final t = tracker()..noteEntryFailure(DeviceConfirmResult.noLock);
      t.markConfirmed();
      expect(t.takeEntryFailure(), isNull);
      t
        ..noteEntryFailure(DeviceConfirmResult.unavailable)
        ..clear();
      expect(t.takeEntryFailure(), isNull);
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

    ProviderContainer container({IdeDeviceConfirmer? confirmer}) {
      token = StateProvider<String?>((_) => 'tok-a');
      server = StateProvider<Uri>((_) => Uri.parse('https://chat.example'));
      enabled = StateProvider<bool>((_) => true);
      final c = ProviderContainer(
        overrides: [
          authAccessTokenProvider.overrideWith((ref) => ref.watch(token)),
          activeServerUriProvider.overrideWith((ref) => ref.watch(server)),
          ideWebEnabledProvider.overrideWith((ref) => ref.watch(enabled)),
          if (confirmer != null)
            ideDeviceConfirmerProvider.overrideWithValue(confirmer),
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

    group('hỏi ngay lúc bấm mở IDE (ideEntryConfirmProvider)', () {
      late List<String> asks;
      late List<Completer<DeviceConfirmResult>> answers;

      ProviderContainer entry() {
        asks = [];
        answers = [];
        return container(
          confirmer: (reason) {
            asks.add(reason);
            final answer = Completer<DeviceConfirmResult>();
            answers.add(answer);
            return answer.future;
          },
        );
      }

      test('còn hạn: mở luôn, không hỏi', () async {
        final c = entry();
        confirmed(c);
        expect(await c.read(ideEntryConfirmProvider)(), isTrue);
        expect(asks, isEmpty);
      });

      test('xác nhận xong: mở và tính hạn 5 phút', () async {
        final c = entry();
        final open = c.read(ideEntryConfirmProvider)();
        expect(asks, ['Xác nhận để mở VPSTTT IDE']);
        answers.single.complete(DeviceConfirmResult.ok);
        expect(await open, isTrue);
        expect(c.read(ideDeviceConfirmationProvider).isFresh, isTrue);
      });

      test('huỷ: ở lại chỗ cũ, không tính hạn', () async {
        final c = entry();
        final open = c.read(ideEntryConfirmProvider)();
        answers.single.complete(DeviceConfirmResult.cancelled);
        expect(await open, isFalse);
        expect(c.read(ideDeviceConfirmationProvider).isFresh, isFalse);
      });

      test(
        'máy chưa đặt khoá / lỗi: vẫn mở để màn IDE che và báo lý do',
        () async {
          for (final result in [
            DeviceConfirmResult.noLock,
            DeviceConfirmResult.unavailable,
          ]) {
            final c = entry();
            final open = c.read(ideEntryConfirmProvider)();
            answers.single.complete(result);
            expect(await open, isTrue, reason: '$result');
            final tracker = c.read(ideDeviceConfirmationProvider);
            expect(
              tracker.takeEntryFailure(),
              result,
              reason: 'màn IDE báo luôn lý do, không hỏi lần hai',
            );
            expect(
              tracker.takeEntryFailure(),
              isNull,
              reason: 'chỉ dùng một lần',
            );
            expect(
              c.read(ideDeviceConfirmationProvider).isFresh,
              isFalse,
              reason: '$result: không được tính là đã xác nhận',
            );
          }
        },
      );

      test('hộp hỏi ném lỗi: coi như không hỏi được, không tính hạn', () async {
        final c = container(confirmer: (_) => Future.error(StateError('hỏng')));
        expect(await c.read(ideEntryConfirmProvider)(), isTrue);
        expect(c.read(ideDeviceConfirmationProvider).isFresh, isFalse);
      });

      test('bấm hai lần khi hộp hỏi đang mở: chỉ hỏi một lần', () async {
        final c = entry();
        final first = c.read(ideEntryConfirmProvider)();
        expect(await c.read(ideEntryConfirmProvider)(), isFalse);
        expect(asks, hasLength(1));
        answers.single.complete(DeviceConfirmResult.ok);
        expect(await first, isTrue);
      });

      test('đăng xuất trong lúc hỏi: không mở, không tính hạn', () async {
        final c = entry();
        final open = c.read(ideEntryConfirmProvider)();
        c.read(token.notifier).state = null;
        await c.pump();
        answers.single.complete(DeviceConfirmResult.ok);
        expect(await open, isFalse);
        expect(c.read(ideDeviceConfirmationProvider).isFresh, isFalse);
      });
    });
  });
}
