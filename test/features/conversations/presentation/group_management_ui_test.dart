import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';
import 'package:webtui_chat/features/conversations/application/use_cases/group_management_use_cases.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/domain/entities/conversation_summary.dart';
import 'package:webtui_chat/features/conversations/domain/entities/group_management_policy.dart';
import 'package:webtui_chat/features/conversations/domain/entities/group_role.dart';
import 'package:webtui_chat/features/conversations/domain/repositories/group_management_repository.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/channel_detail_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/group_management_controller.dart';
import 'package:webtui_chat/features/conversations/presentation/screens/channel_detail_screen.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/group_management_widgets.dart';

import '../../../support/system_font.dart';
import 'chat_room_body_harness.dart';

ConversationSummary _group({
  bool manage = true,
  PostingMode mode = PostingMode.everyone,
}) => ConversationSummary(
  id: 'c1',
  workspaceId: 'ws',
  channelId: 'c1',
  kind: ConversationKind.channel,
  title: 'Nhóm A',
  preview: '',
  updatedAt: DateTime.utc(2026, 12, 10),
  canManageGroup: manage,
  canAssignAdmins: manage,
  postingMode: mode,
);

final class _Repo implements GroupManagementRepository {
  Result<String> renameResult = const Success('Tên mới');
  Result<PostingMode> postingResult = const Success(PostingMode.admins);
  Result<void> memberResult = const Success(null);
  final renames = <String>[];
  final removed = <String>[];
  final roles = <String>[];

  @override
  Future<Result<String>> rename({
    required String workspaceId,
    required String channelId,
    required String name,
  }) async {
    renames.add(name);
    return renameResult;
  }

  @override
  Future<Result<PostingMode>> setPostingMode({
    required String workspaceId,
    required String channelId,
    required PostingMode mode,
  }) async => postingResult;

  @override
  Future<Result<void>> setMemberRole({
    required String workspaceId,
    required String channelId,
    required String userId,
    required bool admin,
  }) async {
    roles.add('$userId:$admin');
    return memberResult;
  }

  @override
  Future<Result<void>> removeMember({
    required String workspaceId,
    required String channelId,
    required String userId,
  }) async {
    removed.add(userId);
    return memberResult;
  }
}

/// Kho chờ [gate] mới trả kết quả đổi tên (để thử bấm lần hai khi đang lưu).
final class _SlowRepo extends _Repo {
  final gate = Completer<void>();

  @override
  Future<Result<String>> rename({
    required String workspaceId,
    required String channelId,
    required String name,
  }) async {
    renames.add(name);
    await gate.future;
    return Success(name);
  }
}

Future<void> _pumpSettings(
  WidgetTester tester,
  _Repo repo,
  ConversationSummary channel, {
  required List<(String?, PostingMode?)> applied,
  bool enabled = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        groupManagementRepositoryProvider.overrideWithValue(repo),
        groupManagementEnabledProvider.overrideWithValue(enabled),
      ],
      child: MaterialApp(
        theme: WebTuiTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: GroupManagementSettings(
              workspaceId: 'ws',
              channel: channel,
              onApplied: ({title, postingMode}) =>
                  applied.add((title, postingMode)),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Màn điện thoại 390 × 844 (cỡ chụp giao diện).
void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('đổi tên nhóm', () {
    testWidgets(
      'Lưu khoá khi không đổi / rỗng, mở khi đã đổi, cắt khoảng trắng',
      (tester) async {
        final repo = _Repo();
        final applied = <(String?, PostingMode?)>[];
        await _pumpSettings(tester, repo, _group(), applied: applied);
        await tester.tap(find.byKey(const ValueKey('group-rename')));
        await tester.pumpAndSettle();

        WebTuiDialogAction save() =>
            tester.widget<WebTuiDialog>(find.byType(WebTuiDialog)).actions.last;
        expect(save().onPressed, isNull, reason: 'chưa đổi gì');

        await tester.enterText(
          find.byKey(const Key('webtui_dialog_input')),
          '   ',
        );
        await tester.pump();
        expect(save().onPressed, isNull, reason: 'rỗng');

        await tester.enterText(
          find.byKey(const Key('webtui_dialog_input')),
          '  Tên mới  ',
        );
        await tester.pump();
        expect(save().onPressed, isNotNull);
        await tester.tap(find.byKey(const Key('webtui_dialog_confirm')));
        await tester.pumpAndSettle();

        expect(repo.renames, ['Tên mới']);
        expect(applied.single.$1, 'Tên mới');
        expect(find.byType(WebTuiDialog), findsNothing);
      },
    );

    testWidgets('quá 100 ký tự: báo ngay ở ô, giữ chữ đã gõ, khoá Lưu', (
      tester,
    ) async {
      final repo = _Repo();
      await _pumpSettings(tester, repo, _group(), applied: []);
      await tester.tap(find.byKey(const ValueKey('group-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('webtui_dialog_input')),
        'a' * 150,
      );
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text.length, 150, reason: 'không cắt chữ');
      expect(find.text('Tên nhóm dài tối đa 100 ký tự.'), findsOneWidget);
      final save = tester
          .widget<WebTuiDialog>(find.byType(WebTuiDialog))
          .actions
          .last;
      expect(save.onPressed, isNull);
      expect(repo.renames, isEmpty);
    });

    testWidgets('màn 390 px: câu báo quá dài hiện đủ, bộ đếm bên phải', (
      tester,
    ) async {
      // Phông thật của app (phông giả của test rộng 1em mỗi ký tự, đo sai).
      await tester.runAsync(loadSystemRobotoForTests);
      _phone(tester);
      await _pumpSettings(tester, _Repo(), _group(), applied: []);
      await tester.tap(find.byKey(const ValueKey('group-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('webtui_dialog_input')),
        'a' * 101,
      );
      await tester.pump();
      final error = find.text('Tên nhóm dài tối đa 100 ký tự.');
      expect(
        tester.renderObject<RenderParagraph>(error).didExceedMaxLines,
        isFalse,
      );
      final counter = find.text('101/100');
      expect(
        tester.getTopLeft(counter).dx,
        greaterThan(tester.getTopRight(error).dx),
      );
    });

    testWidgets('bị bỏ qua (đang bận): hộp còn mở, không báo đã lưu', (
      tester,
    ) async {
      String? closedWith = 'chưa đóng';
      await tester.pumpWidget(
        MaterialApp(
          theme: WebTuiTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  closedWith = await showRenameGroupDialog(
                    context,
                    currentName: 'Nhóm A',
                    run: (_) async => const GroupRenameSkipped(),
                  );
                },
                child: const Text('Mở'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('webtui_dialog_input')),
        'Tên khác',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('webtui_dialog_confirm')));
      await tester.pumpAndSettle();

      expect(find.byType(WebTuiDialog), findsOneWidget);
      expect(closedWith, 'chưa đóng');
      expect(
        find.text('Đang lưu thay đổi khác của nhóm, hãy thử lại sau giây lát.'),
        findsOneWidget,
      );
    });

    test('bộ điều khiển: đang bận thì bỏ qua, không coi là đã lưu', () async {
      final repo = _SlowRepo();
      final controller = GroupManagementController(
        scope: (workspaceId: 'ws', channelId: 'c1'),
        useCases: GroupManagementUseCases(repo),
        onChanged: () {},
      );
      addTearDown(controller.dispose);
      final first = controller.rename('Một');
      final second = await controller.rename('Hai');
      expect(second, isA<GroupRenameSkipped>());
      repo.gate.complete();
      final done = await first;
      expect(done, isA<GroupRenameSaved>());
      expect((done as GroupRenameSaved).name, 'Một');
      expect(repo.renames, ['Một']);
    });

    testWidgets('máy chủ báo lỗi: hiện ngay trong hộp, hộp còn mở', (
      tester,
    ) async {
      final repo = _Repo()
        ..renameResult = const FailureResult(
          Failure(
            kind: FailureKind.forbidden,
            message: 'Bạn không đổi được tên.',
          ),
        );
      final applied = <(String?, PostingMode?)>[];
      await _pumpSettings(tester, repo, _group(), applied: applied);
      await tester.tap(find.byKey(const ValueKey('group-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('webtui_dialog_input')),
        'Khác',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('webtui_dialog_confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Bạn không đổi được tên.'), findsOneWidget);
      expect(find.byType(WebTuiDialog), findsOneWidget);
      expect(applied, isEmpty);
    });
  });

  group('công tắc chế độ nhắn', () {
    testWidgets('thành công: gọi máy chủ và báo màn áp ngay', (tester) async {
      final repo = _Repo();
      final applied = <(String?, PostingMode?)>[];
      await _pumpSettings(tester, repo, _group(), applied: applied);
      await tester.tap(find.byKey(const ValueKey('group-posting-mode')));
      await tester.pumpAndSettle();
      expect(applied.single.$2, PostingMode.admins);
    });

    testWidgets('lỗi: không áp, báo câu của máy chủ, công tắc về vị trí cũ', (
      tester,
    ) async {
      final repo = _Repo()
        ..postingResult = const FailureResult(
          Failure(
            kind: FailureKind.conflict,
            message: 'Nhóm chưa có phó nhóm.',
          ),
        );
      final applied = <(String?, PostingMode?)>[];
      await _pumpSettings(tester, repo, _group(), applied: applied);
      await tester.tap(find.byKey(const ValueKey('group-posting-mode')));
      await tester.pumpAndSettle();
      expect(applied, isEmpty);
      expect(find.text('Nhóm chưa có phó nhóm.'), findsOneWidget);
      expect(
        tester.widget<WebTuiToggle>(find.byType(WebTuiToggle)).value,
        isFalse,
      );
    });
  });

  group('ẩn khi không đủ điều kiện', () {
    testWidgets('màn 390 px: nhãn công tắc xuống dòng, không bị cắt', (
      tester,
    ) async {
      await tester.runAsync(loadSystemRobotoForTests);
      _phone(tester);
      await _pumpSettings(tester, _Repo(), _group(), applied: []);
      final label = find.text('Chỉ trưởng nhóm, phó nhóm được nhắn');
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(paragraph.didExceedMaxLines, isFalse);
      // Công tắc canh giữa theo chiều dọc với dòng.
      final row = find.byKey(const ValueKey('group-posting-mode'));
      final toggle = find.descendant(
        of: row,
        matching: find.byType(WebTuiToggle),
      );
      expect(tester.getCenter(toggle).dy, closeTo(tester.getCenter(row).dy, 1));
    });

    testWidgets('máy chủ cũ (không cờ) hoặc không có quyền quản lý nhóm', (
      tester,
    ) async {
      await _pumpSettings(
        tester,
        _Repo(),
        _group(),
        applied: [],
        enabled: false,
      );
      expect(find.byKey(const ValueKey('group-rename')), findsNothing);
      await _pumpSettings(tester, _Repo(), _group(manage: false), applied: []);
      expect(find.byKey(const ValueKey('group-rename')), findsNothing);
      expect(find.byKey(const ValueKey('group-posting-mode')), findsNothing);
    });
  });

  group('danh sách thành viên', () {
    ChannelMember member(String id, GroupRole role) => ChannelMember(
      channelId: 'c1',
      userId: id,
      email: '$id@x.vn',
      username: id,
      displayName: 'Người $id',
      status: 'active',
      joinedAt: DateTime.utc(2026, 12, 1),
      role: role,
    );

    testWidgets('nhãn vai trò, bấm mở bảng dưới, 320 px + chữ to không tràn', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final channel = _group();
      ChannelMember? tapped;
      List<GroupMemberAction>? tappedActions;
      await tester.pumpWidget(
        MaterialApp(
          theme: WebTuiTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.6),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ChannelMembersTab(
                  state: ChannelDetailState(
                    scope: const ChannelDetailScope(
                      workspaceId: 'ws',
                      channelId: 'c1',
                      initialTitle: 'Nhóm A',
                    ),
                    channel: channel,
                    members: [
                      member('own', GroupRole.owner),
                      member('adm', GroupRole.admin),
                      member('me', GroupRole.member),
                      member('mem', GroupRole.member),
                    ],
                  ),
                  inviteController: controller,
                  onInvite: () {},
                  onApprove: (_) {},
                  onReject: (_) {},
                  currentUserId: 'me',
                  blockedUserIds: const {},
                  presenceByUserId: const {},
                  onSafety: (_) {},
                  groupActionsFor: (m) => groupMemberActions(
                    channel: channel,
                    member: m,
                    currentUserId: 'me',
                    hasWorkspaceChannelManage: false,
                  ),
                  onGroupMember: (m, a) {
                    tapped = m;
                    tappedActions = a;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Trưởng nhóm'), findsOneWidget);
      expect(find.text('Phó nhóm'), findsOneWidget);
      // Chủ nhóm không có mục (thiếu channel.manage), chính mình không có mục.
      expect(
        find.byKey(const ValueKey('group-member-manage-own')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('group-member-manage-me')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('group-member-manage-mem')));
      expect(tapped?.userId, 'mem');
      expect(tappedActions, [
        GroupMemberAction.makeAdmin,
        GroupMemberAction.remove,
      ]);
    });
  });

  group('ô soạn khi không được nhắn', () {
    testWidgets('thay bằng dải chữ, giữ bản nháp trong ô', (tester) async {
      final draft = TextEditingController(text: 'Bản nháp dở');
      addTearDown(draft.dispose);
      await pumpChatRoom(
        tester,
        messages: [
          harnessText('m1', 'Chào', mine: false, at: harnessTime(9, 0)),
        ],
        draftController: draft,
        directChat: false,
        postingRestricted: true,
      );
      expect(find.byType(PostingRestrictedBar), findsOneWidget);
      expect(
        find.text('Chỉ trưởng nhóm, phó nhóm được nhắn trong nhóm này.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(draft.text, 'Bản nháp dở');

      // Được nhắn lại: ô soạn quay về, nháp còn nguyên.
      await pumpChatRoom(
        tester,
        messages: [
          harnessText('m1', 'Chào', mine: false, at: harnessTime(9, 0)),
        ],
        draftController: draft,
        directChat: false,
      );
      await tester.pumpAndSettle();
      expect(find.byType(PostingRestrictedBar), findsNothing);
      expect(find.text('Bản nháp dở'), findsOneWidget);
    });

    testWidgets('chế độ bật khi đang mở nhóm: ô soạn mờ đi rồi mới tới thanh '
        'báo', (tester) async {
      final draft = TextEditingController(text: 'Đang gõ dở');
      addTearDown(draft.dispose);
      final messages = [
        harnessText('m1', 'Chào', mine: false, at: harnessTime(9, 0)),
      ];
      await pumpChatRoom(
        tester,
        messages: messages,
        draftController: draft,
        directChat: false,
      );
      expect(find.byType(TextField), findsOneWidget);

      // pumpChatRoom chạy tiếp 300 ms: ô soạn đã mờ hẳn, thanh báo đang hiện.
      await pumpChatRoom(
        tester,
        messages: messages,
        draftController: draft,
        directChat: false,
        postingRestricted: true,
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(PostingRestrictedBar), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(PostingRestrictedBar), findsOneWidget);
      expect(draft.text, 'Đang gõ dở');
    });

    testWidgets('bảng thao tác tin không còn Trả lời / Sửa', (tester) async {
      await pumpChatRoom(
        tester,
        messages: [
          harnessText('m1', 'Của tôi', mine: true, at: harnessTime(9, 0)),
        ],
        directChat: false,
        postingRestricted: true,
      );
      await tester.longPress(find.text('Của tôi', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Sao chép'), findsWidgets);
      expect(find.text('Trả lời'), findsNothing);
      expect(find.text('Sửa'), findsNothing);
    });

    testWidgets('bình thường vẫn có Trả lời / Sửa', (tester) async {
      await pumpChatRoom(
        tester,
        messages: [
          harnessText('m1', 'Của tôi', mine: true, at: harnessTime(9, 0)),
        ],
        directChat: false,
      );
      await tester.longPress(find.text('Của tôi', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Trả lời'), findsOneWidget);
      expect(find.text('Sửa'), findsOneWidget);
    });
  });
}
