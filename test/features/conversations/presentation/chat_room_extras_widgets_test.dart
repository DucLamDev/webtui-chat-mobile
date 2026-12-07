import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/conversations/application/chat_message_extras.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/link_preview.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/chat_room_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/composer_link_preview_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/message_sender_directory.dart';
import 'package:webtui_chat/features/conversations/presentation/screens/chat_room_screen.dart';

import 'chat_room_body_harness.dart';

const _members = [
  MentionCandidate(userId: 'u-lan', name: 'Nguyễn Lan'),
  MentionCandidate(userId: 'u-minh', name: 'Trần Minh'),
];

final class _Calls {
  final hidden = <String>[];
  final started = <String>[];
  final toggled = <String>[];
  int dismissPreview = 0;
  final opened = <String>[];
  bool allowToggle = true;
}

Future<_Calls> _pump(
  WidgetTester tester, {
  required ChatRoomState state,
  bool canMentionAll = false,
  ComposerLinkPreviewState? linkPreview,
  TextEditingController? draft,
  ValueNotifier<ChatRoomState>? notifier,
  MessageSenderDirectory directory = const MessageSenderDirectory.empty(),
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final calls = _Calls();
  final controller = draft ?? TextEditingController();
  final focusNode = FocusNode();
  if (draft == null) addTearDown(controller.dispose);
  addTearDown(focusNode.dispose);
  void noop() {}
  void noop1(Object? _) {}
  void noop2(Object? a, Object? b) {}
  ChatRoomBody bodyFor(ChatRoomState state) => ChatRoomBody(
    workspaceId: 'ws',
    state: state,
    senderDirectory: directory,
    showSenderNames: true,
    directChat: false,
    directAvatarUrl: null,
    draftController: controller,
    draftFocusNode: focusNode,
    onDraftChanged: noop1,
    onThreadDraftChanged: noop1,
    onPickAttachment: noop1,
    onScanQrCode: noop,
    onStartVoiceRecording: noop,
    onStopVoiceRecording: noop,
    onCancelVoiceRecording: noop,
    onRetryAttachment: noop1,
    onRemoveAttachment: noop1,
    onRetry: noop,
    onRetryOutbox: noop,
    onLoadOlder: noop,
    onClearSearch: noop,
    onSend: noop1,
    onSchedule: noop,
    onCreatePoll: noop,
    onOpenLink: calls.opened.add,
    onSendThread: noop,
    onReply: noop1,
    onCardReply: null,
    onReplyPrivately: noop1,
    blockedUserIds: const {},
    interactionBlocked: false,
    noticeBot: false,
    onManageBlockedConversation: null,
    onReportMessage: noop1,
    onReportUser: noop1,
    onToggleBlockUser: noop1,
    onConvertToTask: noop1,
    onEdit: noop1,
    onDelete: noop1,
    onReact: noop2,
    onPin: noop1,
    onThread: noop1,
    onForward: noop2,
    onClearThread: noop,
    onFocusMessage: noop1,
    onCancelComposerContext: noop,
    onRetryCall: noop1,
    mentionCandidates: _members,
    canMentionAll: canMentionAll,
    mentionMemberCount: 3,
    linkPreview: linkPreview,
    onDismissLinkPreview: () => calls.dismissPreview++,
    onHideMessage: (message) => calls.hidden.add(message.id),
    onStartSelection: (message) => calls.started.add(message.id),
    onToggleSelection: (message) {
      calls.toggled.add(message.id);
      return calls.allowToggle;
    },
    onForwardSelected: noop,
    onCopySelected: noop,
    onHideSelected: noop,
    onRecallSelected: noop,
  );
  final Widget body = notifier == null
      ? bodyFor(state)
      : ValueListenableBuilder<ChatRoomState>(
          valueListenable: notifier,
          builder: (context, value, _) => bodyFor(value),
        );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [activeServerDiscoveryProvider.overrideWithValue(null)],
      child: MaterialApp(
        theme: WebTuiTheme.light(),
        home: Scaffold(
          backgroundColor: WebTuiColors.chatBackground,
          body: body,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  return calls;
}

ChatRoomState _state(
  List<ChatMessage> messages, {
  String? anchor,
  bool selectionMode = false,
  List<String> selected = const [],
}) => ChatRoomState(
  scope: harnessScope,
  messages: messages,
  currentUserId: 'me',
  unreadAnchorId: anchor,
  selectionMode: selectionMode,
  selectedMessageIds: selected,
);

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('xyz.luan/audioplayers.global'),
          (call) async => null,
        );
  });

  testWidgets('vạch "Tin nhắn chưa đọc" nằm ngay trước tin chưa đọc đầu tiên', (
    tester,
  ) async {
    await _pump(
      tester,
      state: _state([
        harnessText('m1', 'Tin đã đọc', mine: false, at: harnessTime(9, 0)),
        harnessText('m2', 'Tin mới', mine: false, at: harnessTime(9, 1)),
      ], anchor: 'm2'),
    );
    final divider = find.byKey(const Key('unread_messages_divider'));
    expect(divider, findsOneWidget);
    expect(find.text('Tin nhắn chưa đọc'), findsOneWidget);
    final dividerY = tester.getCenter(divider).dy;
    expect(
      dividerY,
      greaterThan(
        tester.getCenter(find.text('Tin đã đọc', findRichText: true)).dy,
      ),
    );
    expect(
      dividerY,
      lessThan(tester.getCenter(find.text('Tin mới', findRichText: true)).dy),
    );
  });

  testWidgets('không có tin chưa đọc thì không có vạch', (tester) async {
    await _pump(
      tester,
      state: _state([
        harnessText('m1', 'Xin chào', mine: false, at: harnessTime(9, 0)),
      ]),
    );
    expect(find.byKey(const Key('unread_messages_divider')), findsNothing);
  });

  testWidgets(
    'gõ @ ở nhóm được phép: "Nhắc cả nhóm" đứng đầu, chọn chèn @All',
    (tester) async {
      final draft = TextEditingController();
      addTearDown(draft.dispose);
      await _pump(
        tester,
        state: _state([
          harnessText('m1', 'Xin chào', mine: false, at: harnessTime(9, 0)),
        ]),
        canMentionAll: true,
        draft: draft,
      );
      draft.value = const TextEditingValue(
        text: 'Chào @',
        selection: TextSelection.collapsed(offset: 6),
      );
      await tester.pump();
      expect(find.byKey(const Key('mention_suggestions')), findsOneWidget);
      expect(find.text('Nhắc cả nhóm'), findsOneWidget);
      expect(find.text('@All · 3 thành viên'), findsOneWidget);
      final allY = tester.getCenter(find.byKey(const Key('mention_all'))).dy;
      final lanY = tester.getCenter(find.byKey(const Key('mention_u-lan'))).dy;
      expect(allY, lessThan(lanY));
      expect(
        tester.getSize(find.byKey(const Key('mention_all'))).height,
        greaterThanOrEqualTo(44),
      );

      await tester.tap(find.byKey(const Key('mention_all')));
      await tester.pump();
      expect(draft.text, 'Chào @All ');
      expect(find.byKey(const Key('mention_suggestions')), findsNothing);
    },
  );

  testWidgets('không đủ quyền nhắc cả nhóm: chỉ có thành viên', (tester) async {
    final draft = TextEditingController();
    addTearDown(draft.dispose);
    await _pump(
      tester,
      state: _state([
        harnessText('m1', 'Xin chào', mine: false, at: harnessTime(9, 0)),
      ]),
      draft: draft,
    );
    draft.value = const TextEditingValue(
      text: '@',
      selection: TextSelection.collapsed(offset: 1),
    );
    await tester.pump();
    expect(find.text('Nhắc cả nhóm'), findsNothing);
    expect(find.byKey(const Key('mention_u-lan')), findsOneWidget);
  });

  testWidgets('thẻ xem trước liên kết dưới tin, bấm thẻ mở liên kết', (
    tester,
  ) async {
    final calls = await _pump(
      tester,
      state: _state([
        harnessText(
          'm1',
          'Đọc bài https://vidu.vn/bai',
          mine: false,
          at: harnessTime(9, 0),
          metadata: const {
            'link_preview': {
              'id': 'p-1',
              'url': 'https://vidu.vn/bai',
              'title': 'Bài viết hay',
              'description': 'Mô tả ngắn',
              'site_name': 'Ví Dụ',
              'has_image': false,
            },
          },
        ),
      ]),
    );
    final card = find.byKey(const ValueKey('link_preview_card_p-1'));
    expect(card, findsOneWidget);
    expect(find.text('Bài viết hay'), findsOneWidget);
    expect(find.text('Mô tả ngắn'), findsOneWidget);
    expect(find.text('Ví Dụ'), findsOneWidget);
    await tester.tap(card);
    expect(calls.opened, ['https://vidu.vn/bai']);
  });

  testWidgets('thanh xem trước ở ô soạn: bấm × gọi tắt xem trước', (
    tester,
  ) async {
    final calls = await _pump(
      tester,
      state: _state([
        harnessText('m1', 'Xin chào', mine: false, at: harnessTime(9, 0)),
      ]),
      linkPreview: const ComposerLinkPreviewState(
        url: 'https://vidu.vn',
        preview: LinkPreview(
          id: 'p-1',
          url: 'https://vidu.vn',
          title: 'Trang ví dụ',
        ),
      ),
    );
    expect(find.byKey(const Key('composer_link_preview')), findsOneWidget);
    expect(find.text('Trang ví dụ'), findsOneWidget);
    final dismiss = find.byKey(const Key('composer_link_preview_dismiss'));
    expect(tester.getSize(dismiss).width, greaterThanOrEqualTo(44));
    await tester.tap(dismiss);
    expect(calls.dismissPreview, 1);
  });

  testWidgets('đang tải xem trước: hiện trạng thái đang tải', (tester) async {
    await _pump(
      tester,
      state: _state([
        harnessText('m1', 'Xin chào', mine: false, at: harnessTime(9, 0)),
      ]),
      linkPreview: const ComposerLinkPreviewState(
        url: 'https://vidu.vn',
        loading: true,
      ),
    );
    expect(find.text('Đang tải xem trước…'), findsOneWidget);
  });

  testWidgets('ấn giữ tin có "Chọn nhiều" và "Xoá ở phía tôi"', (tester) async {
    final calls = await _pump(
      tester,
      state: _state([
        harnessText('m1', 'Tin của bạn', mine: false, at: harnessTime(9, 0)),
      ]),
    );
    await tester.longPress(find.text('Tin của bạn', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('message-action-select')), findsOneWidget);
    expect(find.byKey(const Key('message-action-hide')), findsOneWidget);
    await tester.tap(find.byKey(const Key('message-action-hide')));
    await tester.pumpAndSettle();
    expect(calls.hidden, ['m1']);
  });

  testWidgets(
    'chế độ chọn: ô chọn, thanh thao tác, Thu hồi chỉ bật khi toàn tin của mình',
    (tester) async {
      final calls = await _pump(
        tester,
        state: _state(
          [
            harnessText('m1', 'Của bạn', mine: false, at: harnessTime(9, 0)),
            harnessText('m2', 'Của tôi', mine: true, at: harnessTime(9, 1)),
          ],
          selectionMode: true,
          selected: const ['m1', 'm2'],
        ),
      );
      expect(
        find.byKey(const Key('message_selection_actions')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('message_select_m1')), findsOneWidget);
      InkWell recall() => tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('selection_recall')),
          matching: find.byType(InkWell),
        ),
      );
      expect(recall().onTap, isNull);

      calls.allowToggle = false;
      await tester.tap(find.text('Của bạn', findRichText: true));
      await tester.pump();
      expect(calls.toggled, ['m1']);
      expect(find.text('Chỉ chọn tối đa 50 tin'), findsOneWidget);
    },
  );

  testWidgets('chỉ chọn tin của mình thì Thu hồi bật', (tester) async {
    await _pump(
      tester,
      state: _state(
        [
          harnessText('m1', 'Của bạn', mine: false, at: harnessTime(9, 0)),
          harnessText('m2', 'Của tôi', mine: true, at: harnessTime(9, 1)),
        ],
        selectionMode: true,
        selected: const ['m2'],
      ),
    );
    final recall = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('selection_recall')),
        matching: find.byType(InkWell),
      ),
    );
    expect(recall.onTap, isNotNull);
  });

  testWidgets('ẩn / hoàn tác khi đang đọc tin cũ không kéo xuống đáy', (
    tester,
  ) async {
    final messages = [
      for (var i = 0; i < 30; i++)
        harnessText('m$i', 'Tin số $i', mine: i.isOdd, at: harnessTime(8, i)),
    ];
    final notifier = ValueNotifier(_state(messages));
    addTearDown(notifier.dispose);
    await _pump(tester, state: notifier.value, notifier: notifier);
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, 3000));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final before = position.pixels;
    // Tin cuối (của mình) không đổi; chỉ bớt một tin ở giữa.
    notifier.value = _state([...messages]..removeAt(5));
    await tester.pumpAndSettle();
    expect(position.pixels, lessThan(before + 200));
    expect(position.pixels, lessThan(position.maxScrollExtent - 300));

    // Gửi tin mới của mình (tin cuối đổi): kéo xuống đáy.
    notifier.value = _state([
      ...notifier.value.messages,
      harnessText('m-new', 'Tin mới', mine: true, at: harnessTime(9, 30)),
    ]);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
  });

  testWidgets('trang tin mới hơn vừa tải ở đoạn giữa không cộng số ở nút ↓', (
    tester,
  ) async {
    final window = [
      for (var i = 0; i < 20; i++)
        harnessText('w$i', 'Tin đoạn $i', mine: false, at: harnessTime(8, i)),
    ];
    ChatRoomState windowState(
      List<ChatMessage> messages, {
      bool loading = false,
    }) => ChatRoomState(
      scope: harnessScope,
      messages: messages,
      currentUserId: 'me',
      hasNewer: true,
      isLoadingNewer: loading,
    );
    final notifier = ValueNotifier(windowState(window));
    addTearDown(notifier.dispose);
    await _pump(tester, state: notifier.value, notifier: notifier);
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    notifier.value = windowState(window, loading: true);
    await tester.pump();
    notifier.value = windowState([
      ...window,
      for (var i = 20; i < 25; i++)
        harnessText('w$i', 'Tin đoạn $i', mine: false, at: harnessTime(8, i)),
    ]);
    await tester.pumpAndSettle();
    final badge = find.descendant(
      of: find.byKey(const Key('chat_jump_latest')),
      matching: find.text('5'),
    );
    expect(badge, findsNothing);
  });

  testWidgets('tô "@Tên có dấu" của người được nhắc trong bong bóng', (
    tester,
  ) async {
    final message = ChatMessage(
      id: 'm1',
      workspaceId: 'ws',
      channelId: 'ch',
      kind: 'text',
      body: '@Đức Lâm em xem lại mục 3 nhé @All',
      createdAt: harnessTime(9, 0),
      senderId: 'u-lan',
      mentions: const ['u-lam'],
    );
    await _pump(
      tester,
      state: _state([message]),
      directory: MessageSenderDirectory.fromMembers([
        ChannelMember(
          channelId: 'ch',
          userId: 'u-lam',
          email: '',
          username: '',
          displayName: 'Đức Lâm',
          status: 'active',
          joinedAt: DateTime(2026),
        ),
      ]),
    );
    final rich = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((w) => w.text.toPlainText().contains('mục 3'));
    final spans = <TextSpan>[];
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.text != null) spans.add(span);
      return true;
    });
    final lam = spans.firstWhere((span) => span.text == '@Đức Lâm');
    expect(lam.style?.fontWeight, FontWeight.w800);
    final all = spans.firstWhere((span) => span.text == '@All');
    expect(all.style?.fontWeight, FontWeight.w800);
  });
}
