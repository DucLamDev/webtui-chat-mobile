import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/platform/biometric_auth_service.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_access.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_device_confirmation.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_owner.dart';
import 'package:webtui_chat/features/ide_web/domain/ide_web_ports.dart';

void main() {
  late Duration monotonic;
  late DateTime wall;

  // Hạn ngắn để thử cơ chế; hạn thật là [ideConfirmWindow].
  IdeDeviceConfirmation tracker() => IdeDeviceConfirmation(
    monotonic: () => monotonic,
    wall: () => wall,
    window: const Duration(minutes: 5),
  );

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

    test('hạn mặc định 7 ngày: trong 7 ngày khỏi hỏi, quá thì hỏi lại', () {
      expect(ideConfirmWindow, const Duration(days: 7));
      final confirmation = IdeDeviceConfirmation(
        monotonic: () => monotonic,
        wall: () => wall,
      )..markConfirmed();
      advance(const Duration(days: 6, hours: 23));
      expect(confirmation.isFresh, isTrue);
      advance(const Duration(hours: 2));
      expect(confirmation.isFresh, isFalse);
      // Tắt hẳn app / đăng xuất: hỏi lại ngay dù còn hạn.
      confirmation.markConfirmed();
      confirmation.clear();
      expect(confirmation.isFresh, isFalse);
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
            DeviceConfirmResult.resetFailed,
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

  group('IdeOwnerGate: một lần quét cho cả cổng lẫn chữ ký', () {
    const owner = IdeWebOwner(scopeId: 's', userId: 'u');
    late List<String> log;
    late IdeWebArmResult armResult;
    late List<IdeWebArmResult> armQueue;
    late DeviceConfirmResult plainResult;
    late DeviceConfirmResult unlockResult;
    late bool unlockThrows;
    late bool resetOk;
    late bool ownerFails;
    late IdeWebOwner? currentOwner;

    setUp(() {
      log = [];
      armResult = IdeWebArmResult.ok;
      armQueue = [];
      plainResult = DeviceConfirmResult.ok;
      unlockResult = DeviceConfirmResult.ok;
      unlockThrows = false;
      resetOk = true;
      ownerFails = false;
      currentOwner = owner;
    });

    IdeOwnerGate gate() => IdeOwnerGate(
      plain: (reason) async {
        log.add('plain:$reason');
        return plainResult;
      },
      unlock: (reason) async {
        log.add('unlock:$reason');
        if (unlockThrows) throw StateError('x');
        return unlockResult;
      },
      owner: () async {
        if (ownerFails) throw StateError('x');
        return currentOwner;
      },
      arm: (who, reason) async {
        log.add('arm:${who.userId}:$reason');
        return armQueue.isNotEmpty ? armQueue.removeAt(0) : armResult;
      },
      resetWebSession: () async {
        log.add('reset-session');
        return resetOk;
      },
      resetWebData: () async {
        log.add('reset-all');
        return resetOk;
      },
    );

    test('có khoá, quét xong: vào luôn, không hỏi mã mở máy', () async {
      expect(await gate().confirm('r'), DeviceConfirmResult.ok);
      expect(log, ['arm:u:r']);
    });

    test('có khoá, huỷ: ở ngoài, không hỏi tiếp, không xoá phiên', () async {
      armResult = IdeWebArmResult.cancelled;
      expect(await gate().confirm('r'), DeviceConfirmResult.cancelled);
      expect(log, ['arm:u:r']);
    });

    test('chưa có khoá: hỏi như cũ, không xoá phiên', () async {
      armResult = IdeWebArmResult.noKey;
      plainResult = DeviceConfirmResult.noLock;
      expect(await gate().confirm('r'), DeviceConfirmResult.noLock);
      expect(log, ['arm:u:r', 'plain:r']);
    });

    test(
      'khoá hỏng thật (keyInvalid): xoá SẠCH (cả bộ nhớ đệm) rồi mới cho dùng '
      'mã mở máy',
      () async {
        armResult = IdeWebArmResult.keyInvalid;
        expect(await gate().confirm('r'), DeviceConfirmResult.ok);
        expect(log, ['arm:u:r', 'reset-all', 'plain:r']);
      },
    );

    test('quét trục trặc (failed): giữ phiên, báo biometricFailed, không mời '
        'mã mở máy', () async {
      armResult = IdeWebArmResult.failed;
      expect(await gate().confirm('r'), DeviceConfirmResult.biometricFailed);
      expect(log, ['arm:u:r']);
    });

    test('trục trặc liền nhiều lần vẫn KHÔNG tự xoá phiên (chỉ người dùng tự '
        'chọn đăng nhập lại)', () async {
      final g = gate();
      armResult = IdeWebArmResult.failed;
      for (var i = 0; i < 5; i++) {
        expect(await g.confirm('r'), DeviceConfirmResult.biometricFailed);
      }
      expect(log, everyElement('arm:u:r'));
      expect(log, isNot(contains('reset-session')));
      expect(log, isNot(contains('reset-all')));
    });

    group('sinh trắc tạm khoá vì sai nhiều lần (locked)', () {
      test(
        'hỏi mã mở máy để mở lại, rồi quét lại qua khoá: vào được',
        () async {
          armQueue = [IdeWebArmResult.locked, IdeWebArmResult.ok];
          expect(await gate().confirm('r'), DeviceConfirmResult.ok);
          expect(log, ['arm:u:r', 'unlock:${ideUnlockReason()}', 'arm:u:r']);
        },
      );

      test(
        'mã mở máy đúng mà quét lại không được: KHÔNG cho vào, giữ phiên',
        () async {
          armQueue = [IdeWebArmResult.locked, IdeWebArmResult.failed];
          expect(
            await gate().confirm('r'),
            DeviceConfirmResult.biometricFailed,
          );
          armQueue = [IdeWebArmResult.locked, IdeWebArmResult.cancelled];
          expect(await gate().confirm('r'), DeviceConfirmResult.cancelled);
          expect(log, isNot(contains('reset-session')));
          expect(log, isNot(contains('reset-all')));
        },
      );

      test(
        'vẫn khoá sau khi nhập mã: báo biometricFailed, chỉ hỏi mã một lần',
        () async {
          armResult = IdeWebArmResult.locked;
          expect(
            await gate().confirm('r'),
            DeviceConfirmResult.biometricFailed,
          );
          expect(log, ['arm:u:r', 'unlock:${ideUnlockReason()}', 'arm:u:r']);
        },
      );

      test('huỷ hộp mã mở máy: huỷ, không quét lại, không xoá phiên', () async {
        armResult = IdeWebArmResult.locked;
        unlockResult = DeviceConfirmResult.cancelled;
        expect(await gate().confirm('r'), DeviceConfirmResult.cancelled);
        expect(log, ['arm:u:r', 'unlock:${ideUnlockReason()}']);
      });

      test('hộp mã mở máy lỗi: báo biometricFailed, không quét lại', () async {
        armResult = IdeWebArmResult.locked;
        for (final r in [
          DeviceConfirmResult.unavailable,
          DeviceConfirmResult.noLock,
          DeviceConfirmResult.biometricFailed,
          DeviceConfirmResult.resetFailed,
        ]) {
          log.clear();
          unlockResult = r;
          expect(
            await gate().confirm('r'),
            DeviceConfirmResult.biometricFailed,
          );
          expect(log, ['arm:u:r', 'unlock:${ideUnlockReason()}']);
        }
      });

      test('quét lại báo "chưa có khoá": KHÔNG hỏi mã mở máy để vào', () async {
        armQueue = [IdeWebArmResult.locked, IdeWebArmResult.noKey];
        expect(await gate().confirm('r'), DeviceConfirmResult.biometricFailed);
        expect(log, ['arm:u:r', 'unlock:${ideUnlockReason()}', 'arm:u:r']);
      });

      test(
        'hộp mã mở máy ném lỗi: báo biometricFailed, không quét lại',
        () async {
          armResult = IdeWebArmResult.locked;
          unlockThrows = true;
          expect(
            await gate().confirm('r'),
            DeviceConfirmResult.biometricFailed,
          );
          expect(log, ['arm:u:r', 'unlock:${ideUnlockReason()}']);
        },
      );

      test('mã mở máy đúng không bao giờ dẫn tới lối hỏi mã thường', () async {
        for (final again in IdeWebArmResult.values) {
          if (again == IdeWebArmResult.keyInvalid) continue;
          log.clear();
          armQueue = [IdeWebArmResult.locked, again];
          await gate().confirm('r');
          expect(
            log.where((e) => e.startsWith('plain:')),
            isEmpty,
            reason: '$again',
          );
        }
      });

      test(
        'khoá hỏng thật lộ ra sau khi mở lại: xoá sạch như keyInvalid',
        () async {
          armQueue = [IdeWebArmResult.locked, IdeWebArmResult.keyInvalid];
          expect(await gate().confirm('r'), DeviceConfirmResult.ok);
          expect(log, [
            'arm:u:r',
            'unlock:${ideUnlockReason()}',
            'arm:u:r',
            'reset-all',
            'plain:r',
          ]);
        },
      );
    });

    test('không đọc được người đăng nhập (lỗi hoặc rỗng): giữ phiên, báo '
        'biometricFailed', () async {
      final g = gate();
      ownerFails = true;
      expect(await g.confirm('r'), DeviceConfirmResult.biometricFailed);
      ownerFails = false;
      currentOwner = null;
      expect(await g.confirm('r'), DeviceConfirmResult.biometricFailed);
      expect(log, isEmpty);
    });

    test('người dùng chọn "Đăng nhập lại bằng mật khẩu": chỉ xoá phiên (giữ bộ '
        'nhớ đệm) rồi hỏi mã mở máy', () async {
      expect(await gate().fallback('r'), DeviceConfirmResult.ok);
      expect(log, ['reset-session', 'plain:r']);
    });

    test(
      'đăng nhập lại mà xoá phiên không xong: không cho qua bằng mã mở máy',
      () async {
        resetOk = false;
        expect(await gate().fallback('r'), DeviceConfirmResult.resetFailed);
        armResult = IdeWebArmResult.keyInvalid;
        expect(await gate().confirm('r'), DeviceConfirmResult.resetFailed);
        expect(log, ['reset-session', 'arm:u:r', 'reset-all']);
      },
    );

    test('xoá phiên ném lỗi: coi như chưa xoá được', () async {
      final g = IdeOwnerGate(
        plain: (reason) async {
          log.add('plain:$reason');
          return plainResult;
        },
        unlock: (reason) async => unlockResult,
        owner: () async => owner,
        arm: (who, reason) async => armResult,
        resetWebSession: () async => throw StateError('x'),
        resetWebData: () async => throw StateError('x'),
      );
      expect(await g.fallback('r'), DeviceConfirmResult.resetFailed);
      armResult = IdeWebArmResult.keyInvalid;
      expect(await g.confirm('r'), DeviceConfirmResult.resetFailed);
      expect(log, isEmpty);
    });
  });
}
