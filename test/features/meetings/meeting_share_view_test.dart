import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/meetings/application/meeting_room_controller.dart';
import 'package:webtui_chat/features/meetings/domain/meeting_models.dart';
import 'package:webtui_chat/features/meetings/presentation/meeting_room_screen.dart';

const _longName =
    'Nguyễn Thị Phương Thảo Nguyên Hồng Ngọc Bảo Châu Trần Lê Hoàng Anh Tuấn Kiệt';

MeetingJoinInfo _join() => const MeetingJoinInfo(
  provider: MeetingProviderKind.livekit,
  serverUrl: 'wss://live.example',
  room: 'r',
  token: 't',
);

/// Bản giả cho phép đặt người chia sẻ và hình màn hình.
final class _Client implements MeetingRoomClient {
  final _ctrl = StreamController<MeetingRoomSignal>.broadcast();
  List<MeetingParticipantView> people = const [
    MeetingParticipantView(id: 'me', name: 'Tôi', isLocal: true),
  ];
  List<MeetingScreenShareView> shares = const [];

  void changed() => _ctrl.add(MeetingRoomSignal.participantsChanged);

  @override
  Stream<MeetingRoomSignal> get signals => _ctrl.stream;
  @override
  List<MeetingParticipantView> get participants => people;
  @override
  List<MeetingScreenShareView> get screenShares => shares;
  @override
  Widget? screenFor(String participantId) {
    final share = shares.where((s) => s.participantId == participantId);
    if (share.isEmpty || !share.first.hasFrames) return null;
    return ColoredBox(
      key: Key('fake-screen-$participantId'),
      color: Colors.teal,
    );
  }

  @override
  Widget? videoFor(String participantId) => null;
  @override
  Future<void> connect({
    required String serverUrl,
    required String token,
  }) async {}
  @override
  Future<void> setMicrophone(bool enabled) async {}
  @override
  Future<void> setCamera(bool enabled) async {}
  @override
  Future<void> flipCamera() async {}
  @override
  Future<void> setSpeakerphone(bool enabled) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> dispose() async {}
}

MeetingScreenShareView _share(String id, {String? name, bool frames = true}) =>
    MeetingScreenShareView(
      participantId: id,
      name: name ?? 'Người $id',
      hasFrames: frames,
    );

Future<void> _pump(
  WidgetTester tester,
  _Client client, {
  Size size = const Size(390, 800),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MeetingRoomScreen(
          title: 'Họp',
          join: _join(),
          autoJoin: true,
          clientFactory: () => client,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _setShares(
  WidgetTester tester,
  _Client client,
  List<MeetingScreenShareView> shares,
) async {
  client.shares = shares;
  client.changed();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('không ai chia sẻ: hiện lưới, không có khung lớn', (t) async {
    final client = _Client();
    await _pump(t, client);
    expect(find.byKey(const Key('meeting-grid')), findsOneWidget);
    expect(find.byKey(const Key('meeting-share-view')), findsNothing);
  });

  testWidgets('có người chia sẻ: khung lớn, tên và dải người thu nhỏ', (
    t,
  ) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [_share('a', name: 'Lan')]);
    expect(find.byKey(const Key('meeting-share-view')), findsOneWidget);
    expect(find.byKey(const Key('fake-screen-a')), findsOneWidget);
    expect(find.text('Màn hình của Lan'), findsOneWidget);
    expect(find.byKey(const Key('meeting-share-strip')), findsOneWidget);
    expect(find.text('Tôi (Bạn)'), findsOneWidget);
    expect(find.byKey(const Key('meeting-grid')), findsNothing);
    // Không có người thứ hai thì không hiện bộ chọn.
    expect(find.byKey(const Key('meeting-share-picker')), findsNothing);
  });

  testWidgets('người chia sẻ dừng thì tự về lưới', (t) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [_share('a')]);
    await _setShares(t, client, const []);
    expect(find.byKey(const Key('meeting-grid')), findsOneWidget);
    expect(find.byKey(const Key('meeting-share-view')), findsNothing);
  });

  testWidgets('track chưa có khung hình: báo đang tải', (t) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [_share('a', name: 'Lan', frames: false)]);
    expect(find.byKey(const Key('meeting-share-loading')), findsOneWidget);
    expect(find.text('Đang tải màn hình của Lan...'), findsOneWidget);
    // Có khung hình thì thay bằng hình.
    await _setShares(t, client, [_share('a', name: 'Lan')]);
    expect(find.byKey(const Key('meeting-share-loading')), findsNothing);
    expect(find.byKey(const Key('fake-screen-a')), findsOneWidget);
  });

  testWidgets('nhiều người chia sẻ: mặc định mới nhất, chạm để đổi', (t) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [
      _share('a', name: 'Lan'),
      _share('b', name: 'Minh'),
    ]);
    expect(find.text('Màn hình của Minh'), findsOneWidget);
    await t.tap(find.byKey(const Key('meeting-share-pick-a')));
    await t.pump();
    expect(find.text('Màn hình của Lan'), findsOneWidget);
    expect(find.byKey(const Key('fake-screen-a')), findsOneWidget);
  });

  testWidgets('chạm hai lần đưa hình về cỡ gốc', (t) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [_share('a')]);
    final viewer = t.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final transform = viewer.transformationController!;
    transform.value = Matrix4.identity()..scaleByDouble(3, 3, 1, 1);
    expect(transform.value.getMaxScaleOnAxis(), 3);
    await t.tap(find.byKey(const Key('meeting-share-video')));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const Key('meeting-share-video')));
    await t.pump(const Duration(milliseconds: 400));
    expect(transform.value.getMaxScaleOnAxis(), 1);
  });

  testWidgets('toàn màn hình: mở được, và tự đóng khi người chia sẻ dừng', (
    t,
  ) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [_share('a')]);
    await t.tap(find.byKey(const Key('meeting-share-fullscreen')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('meeting-share-close')), findsOneWidget);
    expect(find.byKey(const Key('meeting-share-rotate')), findsOneWidget);
    await _setShares(t, client, const []);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('meeting-share-close')), findsNothing);
    expect(find.byKey(const Key('meeting-grid')), findsOneWidget);
  });

  testWidgets('toàn màn hình: nút thoát đưa về màn họp', (t) async {
    final client = _Client();
    await _pump(t, client);
    await _setShares(t, client, [_share('a')]);
    await t.tap(find.byKey(const Key('meeting-share-fullscreen')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('meeting-share-rotate')));
    await t.pump();
    await t.tap(find.byKey(const Key('meeting-share-close')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('meeting-share-view')), findsOneWidget);
  });

  testWidgets('tên dài, màn 320 px, cỡ chữ lớn: không vỡ bố cục', (t) async {
    final client = _Client()
      ..people = const [
        MeetingParticipantView(id: 'me', name: 'Tôi', isLocal: true),
        MeetingParticipantView(id: 'a', name: _longName),
      ];
    await _pump(t, client, size: const Size(320, 640), textScale: 1.3);
    await _setShares(t, client, [
      _share('a', name: _longName),
      _share('b', name: _longName),
    ]);
    expect(find.byKey(const Key('meeting-share-view')), findsOneWidget);
    expect(find.byKey(const Key('meeting-share-picker')), findsOneWidget);
    expect(t.takeException(), isNull);
    final label = t.getSize(find.byKey(const Key('meeting-share-label')));
    expect(label.width, lessThanOrEqualTo(320));
  });

  testWidgets('cỡ chữ rất lớn ở khung chia sẻ không tràn', (t) async {
    final client = _Client();
    await _pump(t, client, size: const Size(320, 640), textScale: 2);
    await _setShares(t, client, [_share('a', name: _longName, frames: false)]);
    expect(find.byKey(const Key('meeting-share-loading')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
