import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/media_auto_download_policy.dart';
import 'package:webtui_chat/features/ide_web/application/ide_web_entry_log.dart';
import 'package:webtui_chat/features/ide_web/presentation/controllers/ide_web_prewarmer.dart';

void main() {
  group('nhật ký các lần vào IDE', () {
    late ProviderContainer container;
    late IdeWebEntryLogNotifier log;
    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      log = container.read(ideWebEntryLogProvider.notifier);
    });
    List<IdeWebEntryRecord> entries() => container.read(ideWebEntryLogProvider);

    test('lần đầu ghi "chưa có trang từ khi mở app"', () {
      log.add(log.newId(), IdeWebEntryKind.fresh);
      expect(entries().single.previousClose, IdeWebCloseReason.firstInApp);
    });

    test('lần mở mới mang lý do đóng của trang trước, chỉ một lần', () {
      log.add(log.newId(), IdeWebEntryKind.fresh);
      log.noteClosed(IdeWebCloseReason.pageGone);
      log.add(log.newId(), IdeWebEntryKind.prewarmed);
      log.add(log.newId(), IdeWebEntryKind.fresh);
      expect(entries().map((e) => e.previousClose), [
        IdeWebCloseReason.unknown,
        IdeWebCloseReason.pageGone,
        IdeWebCloseReason.firstInApp,
      ]);
    });

    test('dùng lại trang không ăn mất lý do của lần mở mới sau', () {
      log.add(log.newId(), IdeWebEntryKind.fresh);
      log.noteClosed(IdeWebCloseReason.signedOut);
      log.add(log.newId(), IdeWebEntryKind.reused);
      log.add(log.newId(), IdeWebEntryKind.fresh);
      expect(entries().first.previousClose, IdeWebCloseReason.signedOut);
      expect(entries()[1].previousClose, IdeWebCloseReason.unknown);
    });

    test('cập nhật các mốc theo số lần vào', () {
      final id = log.newId();
      log.add(id, IdeWebEntryKind.fresh);
      log.update(id, (r) => r.copyWith(launchMs: 40, shownMs: 2100));
      log.update(id, (r) => r.copyWith(waitMs: 900));
      log.update(999, (r) => r.copyWith(waitMs: 1));
      final r = entries().single;
      expect((r.launchMs, r.shownMs, r.waitMs), (40, 2100, 900));
    });

    test('giữ tối đa 20 lần, mới nhất trước', () {
      for (var i = 0; i < 25; i++) {
        log.add(log.newId(), IdeWebEntryKind.fresh);
      }
      expect(entries(), hasLength(IdeWebEntryLogNotifier.maxRecords));
      expect(entries().first.id, 24);
    });

    test('đăng xuất / đổi tài khoản thì xoá hết', () {
      log.add(log.newId(), IdeWebEntryKind.fresh);
      log.noteClosed(IdeWebCloseReason.cleanup);
      expect(entries(), isEmpty);
      log.add(log.newId(), IdeWebEntryKind.fresh);
      expect(entries().single.previousClose, IdeWebCloseReason.cleanup);
    });

    test('xoá từ lối đăng xuất (màn IDE đã đóng hẳn)', () {
      log.add(log.newId(), IdeWebEntryKind.fresh);
      log.clear();
      expect(entries(), isEmpty);
      log.add(log.newId(), IdeWebEntryKind.fresh);
      expect(entries().single.previousClose, IdeWebCloseReason.cleanup);
    });

    test('bỏ lần tải sẵn không ai vào, giữ các lần khác', () {
      final kept = log.newId();
      log.add(kept, IdeWebEntryKind.fresh);
      final warm = log.newId();
      log.add(warm, IdeWebEntryKind.prewarmed);
      log.remove(warm);
      log.remove(999);
      expect(entries().map((e) => e.id), [kept]);
    });
  });

  group('tải sẵn trang IDE trên Wi-Fi', () {
    var allowed = true;
    var network = MediaNetworkType.wifi;
    var prewarms = 0;
    var started = true;
    var now = DateTime.utc(2026, 12, 8, 9);
    late IdeWebPrewarmer prewarmer;
    setUp(() {
      allowed = true;
      network = MediaNetworkType.wifi;
      prewarms = 0;
      started = true;
      now = DateTime.utc(2026, 12, 8, 9);
      prewarmer = IdeWebPrewarmer(
        allowed: () => allowed,
        network: () async => network,
        prewarm: () {
          prewarms++;
          return started;
        },
        now: () => now,
        minGap: const Duration(minutes: 10),
      );
    });

    test('Wi-Fi, đã đăng nhập, có quyền IDE: tải sẵn', () async {
      expect(await prewarmer.run(), isTrue);
      expect(prewarms, 1);
    });

    test('không tải khi dùng dữ liệu di động / mất mạng / không rõ', () async {
      for (final type in [
        MediaNetworkType.cellular,
        MediaNetworkType.offline,
        MediaNetworkType.other,
        MediaNetworkType.unknown,
      ]) {
        network = type;
        expect(await prewarmer.run(), isFalse, reason: '$type');
      }
      expect(prewarms, 0);
    });

    test('không tải khi chưa đăng nhập / không có quyền IDE', () async {
      allowed = false;
      expect(await prewarmer.run(), isFalse);
      expect(prewarms, 0);
    });

    test('cách lần trước dưới 10 phút thì thôi', () async {
      expect(await prewarmer.run(), isTrue);
      now = now.add(const Duration(minutes: 9));
      expect(await prewarmer.run(), isFalse);
      now = now.add(const Duration(minutes: 1));
      expect(await prewarmer.run(), isTrue);
      expect(prewarms, 2);
    });

    test(
      'vừa tải sẵn ở cổng vào IDE: tính một lượt, 10 phút sau mới tải',
      () async {
        prewarmer.noteStarted();
        expect(await prewarmer.run(), isFalse);
        now = now.add(const Duration(minutes: 10));
        expect(await prewarmer.run(), isTrue);
        expect(prewarms, 1);
      },
    );

    test('đã có trang đang giữ: không tính lượt, lần sau thử lại', () async {
      started = false;
      expect(await prewarmer.run(), isFalse);
      started = true;
      expect(await prewarmer.run(), isTrue);
    });

    test('đọc mạng lỗi thì thôi, không vỡ', () async {
      final failing = IdeWebPrewarmer(
        allowed: () => true,
        network: () async => throw StateError('plugin'),
        prewarm: () {
          prewarms++;
          return true;
        },
      );
      expect(await failing.run(), isFalse);
      expect(prewarms, 0);
    });
  });
}
