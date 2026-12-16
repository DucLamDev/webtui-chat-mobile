import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:webtui_chat/core/platform/chat_share_intent_service.dart';

void main() {
  late _FakeShareIntent native;
  late ChatShareIntentService service;

  setUp(() {
    final previous = ReceiveSharingIntent.instance;
    native = _FakeShareIntent();
    ReceiveSharingIntent.instance = native;
    service = ChatShareIntentService(isSupported: true);
    addTearDown(() async {
      await service.dispose();
      await native.events.close();
      ReceiveSharingIntent.instance = previous;
    });
  });

  /// Như màn Home: nghe, bắt đầu service và nhận hẳn từng nội dung.
  ({List<ChatSharePayload> received, Future<void> Function() close}) openHome({
    bool take = true,
  }) {
    final received = <ChatSharePayload>[];
    unawaited(service.start());
    final subscription = service.payloads.listen((payload) {
      if (!take || service.take(payload)) {
        received.add(payload);
      }
    });
    return (received: received, close: subscription.cancel);
  }

  test(
    'chia sẻ lúc ở màn đăng nhập sau khi đã từng vào Home: vào lại nhận đúng '
    'một lần, native chỉ được xoá sau khi nhận',
    () async {
      final firstHome = openHome();
      await pumpEventQueue();
      await firstHome.close();

      native.events.add([_text('xin chào', 'lan-1')]);
      await pumpEventQueue();
      expect(firstHome.received, isEmpty);
      expect(native.resets, isEmpty);

      final secondHome = openHome();
      await pumpEventQueue();
      expect(secondHome.received.map((item) => item.text), ['xin chào']);
      expect(native.resets, [
        ['lan-1'],
      ]);
      await secondHome.close();

      final thirdHome = openHome();
      await pumpEventQueue();
      expect(thirdHome.received, isEmpty);
      expect(native.resets, hasLength(1));
    },
  );

  test('nội dung có sẵn khi mở app được giao đúng một lần', () async {
    native.initial = [_text('mở nguội', 'lan-1')];

    final home = openHome();
    await pumpEventQueue();

    expect(home.received.single.text, 'mở nguội');
    expect(native.resets, [
      ['lan-1'],
    ]);
  });

  test('Home đóng trước khi nhận hẳn: nội dung còn cho Home sau', () async {
    final expired = openHome(take: false);
    native.events.add([_text('chưa nhận', 'lan-1')]);
    await pumpEventQueue();
    expect(expired.received, hasLength(1));
    expect(native.resets, isEmpty);
    await expired.close();

    final home = openHome();
    await pumpEventQueue();
    expect(home.received.single.text, 'chưa nhận');
    // Home cũ xử lý xong muộn thì không nhận được lần hai.
    expect(service.take(expired.received.single), isFalse);
    expect(native.resets, hasLength(1));
  });

  test('nhiều lần chia sẻ chờ cùng lúc được gộp, xác nhận đủ', () async {
    final login = openHome();
    await pumpEventQueue();
    await login.close();
    native.events
      ..add([_text('một', 'lan-1')])
      ..add([
        SharedMediaFile(
          path: '/cache/receive_sharing_intent/a/0/anh.jpg',
          type: SharedMediaType.image,
          shareId: 'lan-2',
        ),
        _text('hai', 'lan-2'),
      ]);
    await pumpEventQueue();

    final home = openHome();
    await pumpEventQueue();

    expect(home.received.single.text, 'một\nhai');
    expect(home.received.single.files.single.name, 'anh.jpg');
    expect(native.resets, [
      ['lan-1', 'lan-2'],
    ]);
  });

  test('nhận một nội dung không xác nhận thay nội dung khác', () async {
    final home = openHome(take: false);
    native.events
      ..add([_text('một', 'lan-1')])
      ..add([_text('hai', 'lan-2')]);
    await pumpEventQueue();

    expect(service.take(home.received.last), isTrue);
    expect(native.resets, [
      ['lan-2'],
    ]);
  });

  test('native báo lỗi khi xác nhận thì vẫn nhận được', () async {
    native.resetError = StateError('reset');
    final home = openHome();
    native.events.add([_text('xin chào', 'lan-1')]);
    await pumpEventQueue();

    expect(home.received, hasLength(1));
  });
}

SharedMediaFile _text(String text, String shareId) =>
    SharedMediaFile(path: text, type: SharedMediaType.text, shareId: shareId);

final class _FakeShareIntent extends ReceiveSharingIntent {
  final events = StreamController<List<SharedMediaFile>>.broadcast();
  final resets = <List<String>>[];
  List<SharedMediaFile> initial = [];
  Object? resetError;

  @override
  Future<List<SharedMediaFile>> getInitialMedia() async => initial;

  @override
  Stream<List<SharedMediaFile>> getMediaStream() => events.stream;

  @override
  Future<dynamic> reset({List<String> shareIds = const []}) async {
    resets.add(shareIds);
    if (resetError case final error?) {
      throw error;
    }
  }
}
