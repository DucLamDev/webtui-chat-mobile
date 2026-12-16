import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';
import 'package:webtui_chat/design_system/icons/webtui_icons.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/design_system/tokens/webtui_density.dart';
import 'package:webtui_chat/features/approvals/application/approval_access_policy.dart';
import 'package:webtui_chat/features/approvals/presentation/controllers/approval_access_provider.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/channel_use_cases.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/load_conversation_home_use_case.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/open_direct_conversation_use_case.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/conversation_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/conversation_home_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/messages_tab_unread.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/notice_bot_identity.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/conversation_home_views.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/conversation_quick_actions.dart';
import 'package:webtui_chat/features/customer_tickets/application/customer_ticket_access_policy.dart';
import 'package:webtui_chat/features/customer_tickets/presentation/controllers/customer_ticket_access_provider.dart';
import 'package:webtui_chat/features/inbox/application/inbox_access_policy.dart';
import 'package:webtui_chat/features/inbox/presentation/controllers/inbox_access_provider.dart';
import 'package:webtui_chat/features/moderation/domain/entities/moderation.dart';
import 'package:webtui_chat/features/moderation/domain/repositories/moderation_repository.dart';
import 'package:webtui_chat/features/workspace/domain/repositories/workspace_session_repository.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool automation,
    List<ConversationSummary> channels = const [],
    List<ConversationSummary> directs = const [],
    VoidCallback? onCompose,
    List<BlockedUser> blocked = const [],
    bool showTabBadge = false,
    // Rộng đủ để cả hàng chip nằm gọn (không cần cuộn ngang); < 720 để
    // không vào bố cục chia đôi.
    double width = 390,
    _Repository? repository,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo =
        repository ?? _Repository(directs: directs, channels: channels);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noticeBotIdentityProvider.overrideWithValue(
            NoticeBotIdentity.fromOrganization(name: 'Công ty A'),
          ),
          moderationRepositoryProvider.overrideWithValue(_Moderation(blocked)),
          conversationRepositoryProvider.overrideWithValue(repo),
          approvalAccessProvider.overrideWith(
            (ref, id) => const ApprovalAccess(
              serverSupported: true,
              permissionsLoaded: true,
              canView: true,
            ),
          ),
          customerTicketAccessProvider.overrideWith(
            (ref) => const CustomerTicketAccess(
              serverSupported: true,
              permissionsLoaded: true,
              canView: true,
              canReply: true,
            ),
          ),
          customerTicketUnansweredCountProvider.overrideWith(
            (ref, id) async => 2,
          ),
          inboxAccessProvider.overrideWith(
            (ref, id) => const InboxAccess(
              serverSupported: true,
              permissionsLoaded: true,
              canView: true,
            ),
          ),
          conversationHomeControllerProvider.overrideWith(
            (ref, id) => ConversationHomeController(
              workspaceId: id,
              loadConversationHomeUseCase: LoadConversationHomeUseCase(
                conversationRepository: repo,
                workspaceSessionRepository: _Session(),
              ),
              openDirectConversationUseCase: OpenDirectConversationUseCase(
                repo,
              ),
              openPrivateChannelSessionUseCase:
                  OpenPrivateChannelSessionUseCase(repo),
              automationEnabled: automation,
            )..load(),
          ),
        ],
        child: MaterialApp(
          theme: WebTuiTheme.light(),
          home: Scaffold(
            body: showTabBadge
                ? Column(
                    children: [
                      // Cùng nguồn với số đỏ tab Tin nhắn ở thanh dưới.
                      Consumer(
                        builder: (context, ref, _) => Text(
                          'badge ${ref.watch(messagesTabUnreadCountProvider('ws'))}',
                          key: const ValueKey('tab-badge'),
                        ),
                      ),
                      Expanded(
                        child: MessagesHomeView(
                          workspaceId: 'ws',
                          onCompose: onCompose,
                        ),
                      ),
                    ],
                  )
                : MessagesHomeView(workspaceId: 'ws', onCompose: onCompose),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  WebTuiFilterChipBar chipBar(WidgetTester tester) =>
      tester.widget<WebTuiFilterChipBar>(
        find.byKey(const ValueKey('inbox-filter-chips')),
      );

  List<String> chipLabels(WidgetTester tester) => [
    for (final chip in chipBar(tester).chips) chip.label,
  ];

  Future<void> tapChip(WidgetTester tester, String filter) async {
    final chip = find.byKey(ValueKey('inbox-filter-$filter'));
    // Hàng chip cuộn ngang và dựng dần: cuộn tới chip trước khi bấm.
    if (chip.hitTestable().evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        chip.hitTestable(),
        80,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('inbox-filter-chips')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  testWidgets('bộ lọc đúng 5 chip khi bật nghiệp vụ, không dải kênh nhanh', (
    tester,
  ) async {
    await pump(
      tester,
      automation: true,
      directs: [_item('dm', 'Lan', channel: false)],
      channels: [
        _item('orders', 'Đơn hàng', automation: true, slug: 'orders'),
        _item('team', 'Nhóm team'),
      ],
    );
    expect(chipLabels(tester), [
      'Tất cả',
      'Nhóm',
      'Cá nhân',
      'Nghiệp vụ',
      'Chưa đọc',
    ]);
    expect(find.text('Ghim'), findsNothing);
    expect(find.byKey(const ValueKey('quick-channel-strip')), findsNothing);
    expect(find.text('Lan'), findsOneWidget);
    expect(find.text('Nhóm team'), findsOneWidget);
    expect(find.text('Đơn hàng'), findsNothing);
  });

  testWidgets('Tin nhắn: kênh nội bộ luôn hiện, kênh chưa có tin thì không, '
      'bỏ khu nhóm có thể tham gia', (tester) async {
    await pump(
      tester,
      automation: false,
      directs: [_item('dm', 'Lan', channel: false)],
      channels: [
        _item('g', 'Chung', slug: 'general', hasMessages: false),
        _item('a', 'Dự án A'),
        _item('q', 'Nhóm im lặng', hasMessages: false),
        _item('m', 'Kênh mở', member: false),
      ],
    );
    expect(find.text('Lan'), findsOneWidget);
    expect(find.text('Chung'), findsOneWidget);
    expect(find.text('Dự án A'), findsOneWidget);
    expect(find.text('Nhóm im lặng'), findsNothing);
    expect(find.text('Kênh mở'), findsNothing);
    expect(find.text('Nhóm có thể tham gia'), findsNothing);
  });

  testWidgets('tắt nghiệp vụ: chỉ còn 4 chip', (tester) async {
    await pump(
      tester,
      automation: false,
      channels: [_item('team', 'Nhóm team')],
    );
    expect(chipLabels(tester), ['Tất cả', 'Nhóm', 'Cá nhân', 'Chưa đọc']);
  });

  testWidgets('tab Nghiệp vụ: mục đặc biệt và kênh bot là dòng hội thoại', (
    tester,
  ) async {
    await pump(
      tester,
      width: 700,
      automation: true,
      channels: [
        _item('orders', 'Đơn hàng', automation: true, slug: 'orders'),
        _item('renew', 'Gia hạn', automation: true, slug: 'gia-han'),
      ],
    );
    await tapChip(tester, 'bot');

    expect(find.byType(GridView), findsNothing);
    for (final key in [
      'business_entry',
      'approval_entry',
      'inbox_entry',
      'customer_ticket_entry',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget);
      expect(
        tester.widget(find.byKey(Key(key))),
        isA<WebTuiConversationListItem>(),
      );
    }
    expect(
      find.widgetWithText(WebTuiConversationListItem, 'Đơn hàng'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(WebTuiConversationListItem, 'Gia hạn'),
      findsOneWidget,
    );
  });

  testWidgets(
    'không có tiêu đề "Tin nhắn": nút soạn bên trái ô tìm, cùng hàng',
    (tester) async {
      var composed = 0;
      await pump(
        tester,
        automation: true,
        channels: [_item('team', 'Nhóm team')],
        onCompose: () => composed++,
      );
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(WebTuiLargeTitleBar), findsNothing);
      expect(find.text('Tin nhắn'), findsNothing);
      final compose = find.byKey(const Key('compose_button'));
      expect(tester.widget(compose), isA<WebTuiHeaderIconButton>());
      expect(
        tester.widget<WebTuiHeaderIconButton>(compose).tooltip,
        'Tin nhắn mới hoặc tạo nhóm',
      );
      final search = find.byType(WebTuiSearchBar);
      expect(find.text('Tìm tin nhắn, nhóm...'), findsOneWidget);
      final composeRect = tester.getRect(compose);
      final searchRect = tester.getRect(search);
      expect(composeRect.right, lessThanOrEqualTo(searchRect.left));
      expect(composeRect.center.dy, closeTo(searchRect.center.dy, 1));
      expect(composeRect.width, greaterThanOrEqualTo(44));
      expect(composeRect.top, lessThan(12), reason: 'hàng sát đầu thân tab');
      final chips = find.byKey(const ValueKey('inbox-filter-chips'));
      expect(
        tester.getTopLeft(chips).dy,
        greaterThanOrEqualTo(searchRect.bottom),
        reason: 'thanh lọc nằm dưới ô tìm',
      );
      expect(find.byIcon(WebTuiIcons.compose), findsOneWidget);
      await tester.tap(compose);
      expect(composed, 1);
    },
  );

  testWidgets(
    'chip lọc kiểu Messenger: chọn / chưa chọn khác màu nền, cao 32',
    (tester) async {
      await pump(
        tester,
        automation: true,
        channels: [_item('team', 'Nhóm team')],
      );
      Color? fill(String key) =>
          (tester
                      .widget<AnimatedContainer>(
                        find.descendant(
                          of: find.byKey(ValueKey(key)),
                          matching: find.byType(AnimatedContainer),
                        ),
                      )
                      .decoration!
                  as BoxDecoration)
              .color;
      final selected = fill('inbox-filter-all');
      final other = fill('inbox-filter-group');
      expect(selected, isNot(other));
      expect(other, WebTuiColors.chipBackground);
      expect(selected!.a, lessThan(0.3), reason: 'nền xanh trong suốt');
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byKey(const ValueKey('inbox-filter-all')),
                matching: find.byType(AnimatedContainer),
              ),
            )
            .height,
        32,
      );
    },
  );

  testWidgets('cuộn: hàng nút soạn + ô tìm và thanh lọc dính trên cùng', (
    tester,
  ) async {
    await pump(
      tester,
      automation: false,
      directs: [
        for (var i = 0; i < 20; i++)
          _item('dm$i', 'Người $i', channel: false, peer: 'u$i'),
      ],
    );
    final searchTop = tester.getTopLeft(find.byType(WebTuiSearchBar)).dy;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    final pinnedTop = tester.getTopLeft(find.byType(WebTuiSearchBar)).dy;
    expect(pinnedTop, searchTop, reason: 'ô tìm dính, không trôi đi');
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('inbox-filter-chips'))).dy,
      greaterThan(pinnedTop),
    );
    expect(find.byKey(const ValueKey('inbox-filter-chips')), findsOneWidget);
  });

  testWidgets('không truyền onCompose thì không có nút soạn', (tester) async {
    await pump(tester, automation: false, channels: [_item('t', 'Nhóm')]);
    expect(find.byKey(const Key('compose_button')), findsNothing);
  });

  testWidgets('bấm chip đổi bộ lọc của controller và danh sách', (
    tester,
  ) async {
    await pump(
      tester,
      width: 700,
      automation: true,
      directs: [_item('dm', 'Lan', channel: false, unread: 2)],
      channels: [_item('t', 'Nhóm team')],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MessagesHomeView)),
    );
    ConversationListFilter current() =>
        container.read(conversationHomeControllerProvider('ws')).messageFilter;

    expect(chipBar(tester).selectedIndex, 0);
    expect(current(), ConversationListFilter.all);
    expect(find.text('Lan'), findsOneWidget);
    expect(find.text('Nhóm team'), findsOneWidget);

    await tapChip(tester, 'group');
    expect(current(), ConversationListFilter.group);
    expect(chipBar(tester).selectedIndex, 1);
    expect(find.text('Lan'), findsNothing);
    expect(find.text('Nhóm team'), findsOneWidget);

    await tapChip(tester, 'unread');
    expect(current(), ConversationListFilter.unread);
    expect(chipBar(tester).selectedIndex, 4);
    expect(find.text('Lan'), findsOneWidget);
    expect(find.text('Nhóm team'), findsNothing);

    await tapChip(tester, 'all');
    expect(current(), ConversationListFilter.all);
    expect(find.text('Nhóm team'), findsOneWidget);
  });

  testWidgets('chip lọc: chỉ "Chưa đọc" hiện số, nhãn không kèm số', (
    tester,
  ) async {
    await pump(
      tester,
      automation: false,
      directs: [_item('dm', 'Lan', channel: false, unread: 12)],
      channels: [_item('t', 'Nhóm', unread: 3)],
    );
    final chips = chipBar(tester).chips;
    expect(
      [for (final chip in chips) chip.label],
      ['Tất cả', 'Nhóm', 'Cá nhân', 'Chưa đọc'],
    );
    expect([for (final chip in chips) chip.count], [null, null, null, 2]);
    expect(
      [for (final chip in chips) chip.key],
      [
        const ValueKey('inbox-filter-all'),
        const ValueKey('inbox-filter-group'),
        const ValueKey('inbox-filter-direct'),
        const ValueKey('inbox-filter-unread'),
      ],
    );
  });

  testWidgets('chip lọc: vùng bấm cao ≥ 44dp, thiếu chỗ thì cuộn ngang', (
    tester,
  ) async {
    await pump(
      tester,
      automation: true,
      directs: [_item('dm', 'Lan', channel: false, unread: 12)],
      channels: [
        _item('t', 'Nhóm', unread: 3),
        _item('o', 'Đơn hàng', automation: true, slug: 'orders', unread: 1),
      ],
    );
    // Màn hẹp: không thu nhỏ cả hàng (chữ, vùng bấm giữ nguyên) mà cuộn ngang.
    tester.view.physicalSize = const Size(320, 844);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('inbox-filter-chips'));
    expect(
      find.descendant(of: row, matching: find.byType(FittedBox)),
      findsNothing,
    );
    for (final filter in ['all', 'group', 'direct']) {
      expect(
        tester.getSize(find.byKey(ValueKey('inbox-filter-$filter'))).height,
        greaterThanOrEqualTo(44),
      );
    }
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: row, matching: find.byType(Scrollable)),
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));

    // Chip cuối nằm ngoài màn vẫn cuộn tới và bấm được.
    await tapChip(tester, 'unread');
    expect(chipBar(tester).selectedIndex, 4);
  });

  testWidgets('danh sách hội thoại: nền trang, kẻ mảnh thụt tới chữ', (
    tester,
  ) async {
    await pump(
      tester,
      automation: false,
      directs: [
        _item('a', 'An', channel: false),
        _item('b', 'Bình', channel: false),
      ],
    );
    final surface = tester.widget<WebTuiSliverListSurface>(
      find.byType(WebTuiSliverListSurface),
    );
    expect(surface.dividerIndent, WebTuiListDensity.conversationDividerIndent);
    expect(find.byType(WebTuiHairline), findsWidgets);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('dòng chat: kênh = ô vuông + biểu tượng, người = ảnh tròn', (
    tester,
  ) async {
    await pump(
      tester,
      automation: false,
      directs: [_item('dm', 'Bùi Tú Thiên', channel: false, unread: 2)],
      channels: [
        _item('g', 'Chung', slug: 'general'),
        _item('b', 'Bảng tin', slug: 'announcements'),
        _item('o', 'Đơn hàng', slug: 'orders'),
        _item('t', 'Ticket', slug: 'ticket'),
        _item('c', 'Trò chuyện'),
        _item('k', 'Kế toán', slug: 'ke-toan'),
        _item('p', 'Nhóm kín', private: true),
        _item('x', 'Dự án X'),
      ],
    );
    ({bool square, IconData? icon}) look(String title) {
      final item = tester.widget<WebTuiConversationListItem>(
        find.widgetWithText(WebTuiConversationListItem, title),
      );
      return (
        square: item.squareAvatar || item.avatarIcon != null,
        icon: item.avatarIcon,
      );
    }

    expect(look('Chung').icon, WebTuiIcons.channel);
    expect(look('Bảng tin').icon, WebTuiIcons.announcement);
    expect(look('Đơn hàng').icon, WebTuiIcons.orders);
    // Kênh hệ thống (Ticket) bị ẩn khỏi app.
    expect(find.text('Ticket'), findsNothing);
    expect(look('Trò chuyện').icon, WebTuiIcons.chitchat);
    expect(look('Kế toán').icon, WebTuiIcons.accounting);
    expect(look('Nhóm kín').icon, WebTuiIcons.channelPrivate);
    expect(look('Dự án X').icon, WebTuiIcons.channel);
    expect(look('Chung').square, isTrue);
    expect(look('Bùi Tú Thiên').icon, isNull);
    expect(look('Bùi Tú Thiên').square, isFalse);
    final avatar = tester.widget<WebTuiAvatar>(
      find.descendant(
        of: find.widgetWithText(WebTuiConversationListItem, 'Bùi Tú Thiên'),
        matching: find.byType(WebTuiAvatar),
      ),
    );
    expect(avatar.square, isFalse);
  });

  testWidgets('dòng ghim có biểu tượng ghim, số chưa đọc tròn xanh', (
    tester,
  ) async {
    await pump(
      tester,
      automation: false,
      channels: [
        _item('a', 'Kênh ghim', favorite: true, unread: 3),
        _item('b', 'Kênh thường'),
      ],
    );
    final pinned = find.widgetWithText(WebTuiConversationListItem, 'Kênh ghim');
    final plain = find.widgetWithText(
      WebTuiConversationListItem,
      'Kênh thường',
    );
    expect(
      find.descendant(of: pinned, matching: find.byIcon(WebTuiIcons.pinFilled)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: plain, matching: find.byIcon(WebTuiIcons.pinFilled)),
      findsNothing,
    );
    expect(
      find.descendant(of: pinned, matching: find.byType(WebTuiUnreadBadge)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: pinned, matching: find.text('3')),
      findsOneWidget,
    );
  });

  testWidgets('chat bot thông báo: tên tổ chức + Bot và nhãn BOT', (
    tester,
  ) async {
    await pump(
      tester,
      automation: false,
      channels: [
        _item('n', 'Thông báo', notice: true, favorite: true, unread: 2),
        _item('g', 'Chung'),
      ],
    );
    final bot = find.widgetWithText(
      WebTuiConversationListItem,
      'Công ty A Bot',
    );
    expect(bot, findsOneWidget);
    expect(
      find.descendant(of: bot, matching: find.text('BOT')),
      findsOneWidget,
    );
    expect(find.text('BOT'), findsOneWidget, reason: 'chỉ chat bot có nhãn');
  });

  testWidgets(
    'số đỏ tab Tin nhắn không nhảy khi đổi chip / gõ tìm, bỏ người đã chặn',
    (tester) async {
      await pump(
        tester,
        width: 700,
        automation: true,
        showTabBadge: true,
        blocked: [
          BlockedUser(
            blockedUserId: 'user-binh',
            createdAt: DateTime.utc(2026, 11, 1),
          ),
        ],
        directs: [
          _item('dm-a', 'An', channel: false, unread: 2, peer: 'user-an'),
          _item('dm-b', 'Bình', channel: false, unread: 5, peer: 'user-binh'),
          _item('dm-c', 'Chi', channel: false, unread: 7, muted: true),
        ],
        channels: [
          _item('team', 'Nhóm team', unread: 3),
          _item(
            'orders',
            'Đơn hàng',
            automation: true,
            slug: 'orders',
            unread: 4,
          ),
        ],
      );
      String badge() =>
          tester.widget<Text>(find.byKey(const ValueKey('tab-badge'))).data!;

      // An 2 + Nhóm team 3 + Đơn hàng 4; Bình bị chặn, Chi tắt tiếng.
      expect(badge(), 'badge 9');
      // Bấm lần lượt Chưa đọc, Nghiệp vụ, Cá nhân, Nhóm rồi về Tất cả.
      expect(chipLabels(tester).length, 5);
      const order = ['all', 'group', 'direct', 'bot', 'unread'];
      for (final index in [4, 3, 2, 1, 0]) {
        await tapChip(tester, order[index]);
        expect(
          chipBar(tester).selectedIndex,
          index,
          reason: 'đã chọn ${chipLabels(tester)[index]}',
        );
        expect(badge(), 'badge 9', reason: chipLabels(tester)[index]);
      }
      await tester.enterText(find.byType(TextField).first, 'An');
      await tester.pumpAndSettle();
      expect(badge(), 'badge 9');
    },
  );

  group('ấn giữ dòng chat mở menu thao tác', () {
    List<String> menuLabels(WidgetTester tester) => [
      for (final element
          in find
              .byWidgetPredicate(
                (widget) =>
                    widget.key is ValueKey<String> &&
                    (widget.key! as ValueKey<String>).value.startsWith(
                      'conversation-action-',
                    ),
              )
              .evaluate())
        (element.widget.key! as ValueKey<String>).value.substring(
          'conversation-action-'.length,
        ),
    ];

    testWidgets('mỗi mục có icon đầu dòng; Xoá: icon cùng màu đỏ với chữ', (
      tester,
    ) async {
      await pump(
        tester,
        automation: false,
        directs: [_item('dm-a', 'An', channel: false, peer: 'user-an')],
      );
      await tester.longPress(find.text('An'));
      await tester.pumpAndSettle();
      final names = menuLabels(tester);
      expect(names, isNotEmpty);
      for (final name in names) {
        final item = find.byKey(ValueKey('conversation-action-$name'));
        final action = ConversationQuickAction.values.byName(name);
        expect(
          find.descendant(
            of: item,
            matching: find.byIcon(conversationQuickActionIcon(action)),
          ),
          findsOneWidget,
          reason: name,
        );
      }
      final remove = find.byKey(
        const ValueKey('conversation-action-removeFromList'),
      );
      final icon = tester.widget<Icon>(
        find.descendant(of: remove, matching: find.byType(Icon)),
      );
      final label = tester.widget<Text>(
        find.descendant(of: remove, matching: find.text('Xoá hội thoại')),
      );
      expect(icon.color, label.style!.color);
    });

    testWidgets('chat 1-1: đủ thao tác kiểu Zalo, bấm Ghim thì lên đầu', (
      tester,
    ) async {
      await pump(
        tester,
        automation: false,
        directs: [
          _item('dm-a', 'An', channel: false, peer: 'user-an'),
          _item('dm-b', 'Bình', channel: false, peer: 'user-binh'),
        ],
      );
      double top(String name) => tester
          .getTopLeft(find.widgetWithText(WebTuiConversationListItem, name))
          .dy;
      // Cùng giờ: An trước Bình theo thứ tự máy chủ trả.
      expect(top('An'), lessThan(top('Bình')));
      await tester.longPress(find.text('Bình'));
      await tester.pumpAndSettle();

      expect(menuLabels(tester), [
        'pin',
        'markUnread',
        'mute',
        'hide',
        'removeFromList',
        'report',
      ]);
      expect(find.text('Ghim hội thoại'), findsOneWidget);
      expect(find.text('Xoá hội thoại'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('conversation-action-pin')));
      await tester.pumpAndSettle();
      expect(top('Bình'), lessThan(top('An')));
      expect(
        find.descendant(
          of: find.widgetWithText(WebTuiConversationListItem, 'Bình'),
          matching: find.byIcon(WebTuiIcons.pinFilled),
        ),
        findsOneWidget,
      );
    });

    testWidgets('ẩn trò chuyện: biến khỏi danh sách, tìm tên thì thấy lại', (
      tester,
    ) async {
      await pump(
        tester,
        automation: false,
        directs: [
          _item('dm-a', 'An', channel: false, peer: 'user-an'),
          _item('dm-b', 'Bình', channel: false, peer: 'user-binh'),
        ],
      );
      await tester.longPress(find.text('Bình'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('conversation-action-hide')));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(WebTuiConversationListItem, 'Bình'),
        findsNothing,
      );

      await tester.enterText(find.byType(TextField).first, 'Bình');
      await tester.pumpAndSettle();
      await tester.longPress(
        find.widgetWithText(WebTuiConversationListItem, 'Bình'),
      );
      await tester.pumpAndSettle();
      expect(menuLabels(tester), contains('unhide'));
    });

    testWidgets('xoá chat 1-1 hỏi lại rồi gỡ khỏi danh sách', (tester) async {
      await pump(
        tester,
        automation: false,
        directs: [_item('dm-a', 'An', channel: false, peer: 'user-an')],
      );
      await tester.longPress(find.text('An'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('conversation-action-removeFromList')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Xoá hội thoại?'), findsOneWidget);
      await tester.tap(find.text('Xoá').last);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(WebTuiConversationListItem, 'An'),
        findsNothing,
      );
    });

    testWidgets('nhóm riêng rời được: có Rời nhóm, không có Báo xấu', (
      tester,
    ) async {
      await pump(
        tester,
        automation: false,
        channels: [
          _item('g', 'Nhóm bạn', private: true, canLeave: true, unread: 2),
        ],
      );
      await tester.longPress(find.text('Nhóm bạn'));
      await tester.pumpAndSettle();
      expect(menuLabels(tester), [
        'pin',
        'markRead',
        'mute',
        'hide',
        'leaveGroup',
      ]);

      await tester.tap(
        find.byKey(const ValueKey('conversation-action-markRead')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.widgetWithText(WebTuiConversationListItem, 'Nhóm bạn'),
          matching: find.byType(WebTuiUnreadBadge),
        ),
        findsNothing,
      );
    });

    testWidgets(
      'đánh dấu đã đọc báo máy chủ tới tin mới nhất; đồng bộ lại không hiện số',
      (tester) async {
        final repository = _Repository(
          directs: const [],
          channels: [_item('g', 'Nhóm bạn', private: true, unread: 4)],
        );
        await pump(tester, automation: false, repository: repository);
        await tester.longPress(find.text('Nhóm bạn'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('conversation-action-markRead')),
        );
        await tester.pumpAndSettle();
        expect(repository.readMarks, ['g@g-m2']);

        final container = ProviderScope.containerOf(
          tester.element(find.text('Nhóm bạn')),
        );
        await container
            .read(conversationHomeControllerProvider('ws').notifier)
            .syncSilently();
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.widgetWithText(WebTuiConversationListItem, 'Nhóm bạn'),
            matching: find.byType(WebTuiUnreadBadge),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('đánh dấu đã đọc lỗi máy chủ: giữ số chưa đọc, báo lỗi', (
      tester,
    ) async {
      final repository = _Repository(
        directs: const [],
        channels: [_item('g', 'Nhóm bạn', private: true, unread: 4)],
        failMarkRead: true,
      );
      await pump(tester, automation: false, repository: repository);
      await tester.longPress(find.text('Nhóm bạn'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('conversation-action-markRead')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Không đánh dấu được đã đọc, thử lại sau'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(WebTuiConversationListItem, 'Nhóm bạn'),
          matching: find.byType(WebTuiUnreadBadge),
        ),
        findsOneWidget,
      );
    });

    testWidgets('kênh nghiệp vụ: chỉ đánh dấu đã đọc / chưa đọc', (
      tester,
    ) async {
      await pump(
        tester,
        width: 700,
        automation: true,
        channels: [
          _item('orders', 'Đơn hàng', automation: true, slug: 'orders'),
        ],
      );
      await tapChip(tester, 'bot');
      await tester.longPress(
        find.widgetWithText(WebTuiConversationListItem, 'Đơn hàng'),
      );
      await tester.pumpAndSettle();
      expect(menuLabels(tester), ['markUnread']);
    });
  });
}

ConversationSummary _item(
  String id,
  String title, {
  bool channel = true,
  bool automation = false,
  String? slug,
  bool favorite = false,
  int unread = 0,
  bool notice = false,
  bool private = false,
  String? peer,
  bool muted = false,
  bool member = true,
  bool canLeave = false,
  // Kênh trong bài test mặc định đã có tin (máy chủ trả `last_message_at`).
  bool hasMessages = true,
}) {
  return ConversationSummary(
    id: id,
    workspaceId: 'ws',
    channelId: id,
    kind: channel ? ConversationKind.channel : ConversationKind.direct,
    title: title,
    preview: 'xin chào',
    updatedAt: DateTime.utc(2026, 7, 16),
    channelVisibility: !channel
        ? ChannelVisibility.direct
        : private
        ? ChannelVisibility.private
        : ChannelVisibility.public,
    favorite: favorite,
    unreadCount: unread,
    noticeBot: notice,
    membershipStatus: member ? MembershipStatus.active : MembershipStatus.none,
    isAutomation: automation,
    slug: slug,
    peerUserId: peer,
    muted: muted,
    canLeave: canLeave,
    lastMessageAt: channel && hasMessages ? DateTime.utc(2026, 7, 16) : null,
  );
}

final class _Session implements WorkspaceSessionRepository {
  @override
  Future<String?> readActiveWorkspaceId() async => 'ws';

  @override
  Future<void> resetRuntimeForSwitch({
    required String? previousWorkspaceId,
    required String nextWorkspaceId,
  }) async {}

  @override
  Future<void> saveActiveWorkspaceId(String workspaceId) async {}
}

final class _Moderation implements ModerationRepository {
  _Moderation([this.blocked = const []]);

  final List<BlockedUser> blocked;

  @override
  Future<Result<List<BlockedUser>>> listBlockedUsers({
    required String workspaceId,
  }) async => Success(blocked);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _Repository implements ConversationRepository {
  _Repository({
    required this.directs,
    required this.channels,
    this.failMarkRead = false,
  });

  final List<ConversationSummary> directs;
  // Đổi được: đánh dấu đã đọc thành công thì máy chủ giả trả số 0 ở lần tải sau.
  List<ConversationSummary> channels;
  final bool failMarkRead;
  final List<String> readMarks = [];

  @override
  Future<Result<List<ChatMessage>>> listMessages({
    required String workspaceId,
    required String channelId,
    int limit = 50,
    String? beforeId,
  }) async => Success([
    for (final id in ['$channelId-m1', '$channelId-m2'].skip(2 - limit))
      ChatMessage(
        id: id,
        workspaceId: workspaceId,
        channelId: channelId,
        kind: 'user',
        body: 'xin chào',
        createdAt: DateTime.utc(2026, 7, 16),
      ),
  ]);

  @override
  Future<Result<void>> markRead({
    required String workspaceId,
    required String channelId,
    required String lastReadMessageId,
  }) async {
    if (failMarkRead) {
      return const FailureResult(
        Failure(kind: FailureKind.unknown, message: 'Mất mạng'),
      );
    }
    readMarks.add('$channelId@$lastReadMessageId');
    channels = [
      for (final item in channels)
        item.channelId == channelId ? item.copyWith(unreadCount: 0) : item,
    ];
    return const Success(null);
  }

  @override
  Future<Result<List<ConversationSummary>>> listDirectConversations({
    required String workspaceId,
  }) async => Success(directs);

  @override
  Future<Result<List<ConversationSummary>>> listChannels({
    required String workspaceId,
  }) async => Success(channels);

  @override
  Future<Result<List<ContactSummary>>> listContacts() async =>
      const Success([]);

  @override
  Future<Result<List<ContactSummary>>> listContactRequests({
    String status = 'all',
  }) async => const Success([]);

  @override
  Future<Result<List<ContactSummary>>> listWorkspaceMembers({
    required String workspaceId,
  }) async => const Success([]);

  @override
  Future<Result<List<PresenceSummary>>> listPresence({
    required String workspaceId,
  }) async => const Success([]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
