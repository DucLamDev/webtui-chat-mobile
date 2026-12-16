import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/error/failure.dart';
import 'package:webtui_chat/design_system/components/webtui_mobile_scaffold.dart';
import 'package:webtui_chat/design_system/icons/webtui_icons.dart';
import 'package:webtui_chat/features/conversations/domain/entities/collaboration_room.dart';
import 'package:webtui_chat/features/conversations/presentation/screens/workspace_tools_screen.dart';
import 'package:webtui_chat/features/meeting_calendar/domain/entities/calendar_meeting.dart';
import 'package:webtui_chat/features/work_hub/domain/entities/work_hub.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/meetings_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/my_tasks_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/shared_files_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/screens/shortcuts_manage_screen.dart';
import 'package:webtui_chat/features/work_hub/presentation/widgets/shared_file_widgets.dart';
import 'package:webtui_chat/features/work_hub/presentation/widgets/work_apps_grid.dart';

import '../../meeting_calendar/meeting_calendar_fakes.dart';
import '../work_hub_fakes.dart';
import 'work_hub_harness.dart';

void main() {
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('form thêm / sửa lối tắt', () {
    Future<FakeWorkHubRepository> openAddForm(
      WidgetTester tester, {
      Failure? saveFailure,
    }) async {
      phone(tester);
      final repository = FakeWorkHubRepository(
        canManage: true,
        saveFailure: saveFailure,
      );
      await tester.pumpWidget(
        workHubApp(repository: repository, tasks: FakeTaskRepository([])),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('app_add')));
      await tester.tap(find.byKey(const Key('app_add')));
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('có lưới 20 biểu tượng và hàng 7 màu', (tester) async {
      await openAddForm(tester);
      expect(find.text('Thêm lối tắt'), findsOneWidget);
      expect(find.byKey(const Key('shortcut_icon_server')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'shortcut_icon_',
              ),
        ),
        findsNWidgets(20),
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'shortcut_color_',
              ),
        ),
        findsNWidgets(7),
      );
    });

    testWidgets('tên trống và đường dẫn http: báo lỗi, không gọi máy chủ', (
      tester,
    ) async {
      final repository = await openAddForm(tester);
      await tester.enterText(
        find.byKey(const Key('shortcut_url')),
        'http://panel.example.com',
      );
      await tester.tap(find.byKey(const Key('shortcut_save')));
      await tester.pumpAndSettle();

      expect(find.text('Hãy nhập tên lối tắt.'), findsOneWidget);
      expect(find.text('Đường dẫn phải bắt đầu bằng https://'), findsOneWidget);
      expect(repository.calls.where((c) => c.startsWith('create')), isEmpty);
    });

    testWidgets('tên quá 40 ký tự bị chặn', (tester) async {
      final repository = await openAddForm(tester);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('shortcut_title')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.maxLength, 40);
      expect(repository.calls.where((c) => c.startsWith('create')), isEmpty);
    });

    testWidgets('nhập đúng: gửi tên, https, biểu tượng và màu đã chọn', (
      tester,
    ) async {
      final repository = await openAddForm(tester);
      await tester.enterText(
        find.byKey(const Key('shortcut_title')),
        '  Máy chủ  ',
      );
      await tester.enterText(
        find.byKey(const Key('shortcut_url')),
        'https://panel.example.com',
      );
      await tester.tap(find.byKey(const Key('shortcut_icon_server')));
      await tester.tap(find.byKey(const Key('shortcut_color_violet')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('shortcut_save')));
      await tester.pumpAndSettle();

      final draft = repository.savedDrafts.single;
      expect(draft.title, 'Máy chủ');
      expect(draft.url, 'https://panel.example.com');
      expect(draft.icon, 'server');
      expect(draft.color, 'violet');
      // Đóng form và ô mới hiện ở lưới.
      expect(find.byKey(const Key('shortcut_form')), findsNothing);
      expect(find.text('Máy chủ'), findsOneWidget);
    });

    testWidgets('máy chủ báo đủ 24 lối tắt: hiện câu dễ hiểu, giữ form', (
      tester,
    ) async {
      await openAddForm(
        tester,
        saveFailure: const Failure(
          kind: FailureKind.conflict,
          message: 'limit',
          code: 'SHORTCUT_LIMIT_REACHED',
        ),
      );
      await tester.enterText(find.byKey(const Key('shortcut_title')), 'A');
      await tester.enterText(
        find.byKey(const Key('shortcut_url')),
        'https://a.example',
      );
      await tester.tap(find.byKey(const Key('shortcut_save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shortcut_form')), findsOneWidget);
      expect(find.textContaining('Đã đủ 24 lối tắt'), findsOneWidget);
    });

    testWidgets('không có quyền (403): báo chỉ quản trị viên được thay đổi', (
      tester,
    ) async {
      await openAddForm(
        tester,
        saveFailure: const Failure(
          kind: FailureKind.forbidden,
          message: 'Forbidden',
          code: 'FORBIDDEN',
        ),
      );
      await tester.enterText(find.byKey(const Key('shortcut_title')), 'A');
      await tester.enterText(
        find.byKey(const Key('shortcut_url')),
        'https://a.example',
      );
      await tester.tap(find.byKey(const Key('shortcut_save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shortcut_server_error')), findsOneWidget);
      expect(find.textContaining('quản trị viên'), findsOneWidget);
    });
  });

  group('màn Quản lý lối tắt', () {
    final items = [
      const AppShortcut(id: 's1', title: 'Một', url: 'https://1.example'),
      const AppShortcut(id: 's2', title: 'Hai', url: 'https://2.example'),
    ];

    Future<FakeWorkHubRepository> openManage(
      WidgetTester tester, {
      bool canManage = true,
    }) async {
      phone(tester);
      final repository = FakeWorkHubRepository(
        canManage: canManage,
        shortcuts: [...items],
      );
      await tester.pumpWidget(
        workHubApp(repository: repository, tasks: FakeTaskRepository([])),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('apps_manage')));
      await tester.tap(find.byKey(const Key('apps_manage')));
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('xoá có hộp xác nhận, Huỷ thì giữ nguyên', (tester) async {
      final repository = await openManage(tester);
      await tester.tap(find.byKey(const Key('shortcut_delete_s1')));
      await tester.pumpAndSettle();
      expect(find.text('Xoá lối tắt?'), findsOneWidget);
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(repository.calls.where((c) => c.startsWith('delete')), isEmpty);

      await tester.tap(find.byKey(const Key('shortcut_delete_s1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shortcut_delete_confirm')));
      await tester.pumpAndSettle();
      expect(repository.calls, contains('deleteShortcut:s1'));
      expect(find.text('Một'), findsNothing);
      expect(find.text('Hai'), findsOneWidget);
    });

    testWidgets('kéo tay cầm đổi thứ tự rồi gửi đủ mọi id', (tester) async {
      final repository = await openManage(tester);
      await tester.timedDrag(
        find.byIcon(WebTuiIcons.dragHandle).first,
        const Offset(0, 150),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(repository.lastOrder, ['s2', 's1']);
    });

    testWidgets('không có quyền quản lý: báo rõ, không có danh sách', (
      tester,
    ) async {
      phone(tester);
      final repository = FakeWorkHubRepository(shortcuts: [...items]);
      await tester.pumpWidget(
        workHubApp(
          repository: repository,
          tasks: FakeTaskRepository([]),
          home: const _ManageOnly(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Chỉ quản trị viên mới được quản lý lối tắt.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('shortcut_reorder_list')), findsNothing);
    });
  });

  group('màn Lịch họp', () {
    final now = DateTime(2026, 11, 14, 8);

    testWidgets(
      'nhóm theo ngày: Hôm nay, Ngày mai, thứ + ngày; nhãn trạng thái',
      (tester) async {
        phone(tester);
        final calendar = FakeMeetingCalendarRepository(
          meetings: [
            fakeMeeting(
              'm1',
              title: 'Họp tuần',
              startsAt: DateTime(2026, 11, 14, 9),
              endsAt: DateTime(2026, 11, 14, 10, 30),
              status: 'active',
            ),
            fakeMeeting(
              'm2',
              channelId: 'c2',
              channelName: 'Kinh doanh',
              title: 'Chốt bảng giá',
              startsAt: DateTime(2026, 11, 15, 14),
              endsAt: DateTime(2026, 11, 15, 15),
            ),
            CalendarMeeting(
              id: 'm3',
              workspaceId: 'ws',
              channelId: 'c1',
              channelName: 'Nhóm Kỹ thuật',
              title: 'Tổng kết',
              startsAt: DateTime(2026, 11, 20, 16),
            ),
          ],
        );
        await tester.pumpWidget(
          workHubApp(
            repository: FakeWorkHubRepository(),
            tasks: FakeTaskRepository([]),
            calendar: calendar,
            home: MeetingsScreen(workspaceId: 'ws', now: now),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hôm nay'), findsOneWidget);
        expect(find.text('Ngày mai'), findsOneWidget);
        expect(find.text('Thứ Sáu, 20/11'), findsOneWidget);
        expect(find.text('09:00 – 10:30'), findsOneWidget);
        expect(find.text('16:00'), findsOneWidget);
        expect(find.text('Đang diễn ra'), findsOneWidget);
        expect(find.text('Sắp bắt đầu'), findsNWidgets(2));
        expect(find.text('Họp tuần'), findsOneWidget);
        expect(find.text('Kinh doanh'), findsOneWidget);
      },
    );

    testWidgets('không có cuộc họp: báo rỗng', (tester) async {
      phone(tester);
      await tester.pumpWidget(
        workHubApp(
          repository: FakeWorkHubRepository(),
          tasks: FakeTaskRepository([]),
          home: const MeetingsScreen(workspaceId: 'ws'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa có cuộc họp sắp tới'), findsOneWidget);
    });

    test(
      'meetingsForTab: Sắp tới theo giờ tăng dần, Đã qua mới nhất trước',
      () {
        final now = DateTime(2026, 11, 14, 12);
        final meetings = [
          fakeMeeting('b', startsAt: DateTime(2026, 11, 14, 15)),
          fakeMeeting('a', startsAt: DateTime(2026, 11, 14, 13)),
          fakeMeeting('old1', startsAt: DateTime(2026, 11, 10, 9)),
          fakeMeeting('old2', startsAt: DateTime(2026, 11, 12, 9)),
        ];
        expect(
          meetingsForTab(meetings, past: false, now: now).map((m) => m.id),
          ['a', 'b'],
        );
        expect(
          meetingsForTab(meetings, past: true, now: now).map((m) => m.id),
          ['old2', 'old1'],
        );
      },
    );
  });

  group('màn Tệp chia sẻ', () {
    final files = [
      SharedFile(
        id: 'f1',
        name: 'anh-san-pham.png',
        mimeType: 'image/png',
        byteSize: 2 * 1024 * 1024,
        createdAt: DateTime(2026, 11, 10),
      ),
      SharedFile(
        id: 'f2',
        name: 'quay-man-hinh.mp4',
        mimeType: 'video/mp4',
        byteSize: 5000,
        createdAt: DateTime(2026, 11, 11),
      ),
      SharedFile(
        id: 'f3',
        name: 'bao-cao.pdf',
        mimeType: 'application/pdf',
        byteSize: 800,
        createdAt: DateTime(2026, 11, 12),
      ),
      SharedFile(
        id: 'f4',
        name: 'ghi-am.m4a',
        mimeType: 'audio/mp4',
        byteSize: 3000,
        createdAt: DateTime(2026, 11, 13),
      ),
    ];

    Future<void> openFiles(WidgetTester tester, List<SharedFile> data) async {
      phone(tester);
      await tester.pumpWidget(
        workHubApp(
          repository: FakeWorkHubRepository(files: data),
          tasks: FakeTaskRepository([]),
          home: SharedFilesScreen(
            workspaceId: 'ws',
            now: DateTime(2026, 11, 14, 9),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lọc theo loại: Ảnh / Video / Tài liệu / Ghi âm', (
      tester,
    ) async {
      await openFiles(tester, files);
      expect(find.byKey(const Key('files_list')), findsOneWidget);
      for (final id in ['f1', 'f2', 'f3', 'f4']) {
        expect(find.byKey(Key('file_$id')), findsOneWidget);
      }
      // Nhóm theo thời gian; dòng phụ gọn: kích thước · ngày (cùng năm bỏ năm).
      expect(find.text('Hôm qua'), findsOneWidget);
      expect(find.text('Tháng này'), findsOneWidget);
      expect(find.text('2,0 MB · 10/11'), findsOneWidget);
      expect(find.text('PDF · 800 B · 12/11'), findsOneWidget);

      Future<void> choose(String key, Set<String> expected) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        for (final id in ['f1', 'f2', 'f3', 'f4']) {
          expect(
            find.byKey(Key('file_$id')),
            expected.contains(id) ? findsOneWidget : findsNothing,
            reason: '$key / $id',
          );
        }
      }

      await choose('files_filter_image', {'f1'});
      await choose('files_filter_video', {'f2'});
      await choose('files_filter_document', {'f3'});
      await choose('files_filter_audio', {'f4'});
      await choose('files_filter_all', {'f1', 'f2', 'f3', 'f4'});
    });

    testWidgets('chưa có tệp / lọc không còn tệp nào', (tester) async {
      await openFiles(tester, const []);
      expect(find.text('Chưa có tệp nào'), findsOneWidget);

      await openFiles(tester, [files.first]);
      await tester.ensureVisible(find.byKey(const Key('files_filter_audio')));
      await tester.tap(find.byKey(const Key('files_filter_audio')));
      await tester.pumpAndSettle();
      expect(find.text('Không có tệp nào ở mục này'), findsOneWidget);
    });

    testWidgets(
      'bộ lọc kèm số tệp; Ảnh / Video hiện lưới, Tất cả hiện khối dòng',
      (tester) async {
        await openFiles(tester, files);
        expect(find.byType(SharedFileRow), findsNWidgets(4));
        expect(find.byType(SharedMediaGridTile), findsNothing);
        expect(
          tester.getSemantics(find.byKey(const Key('files_filter_all'))).label,
          'Tất cả 4',
        );
        expect(
          tester
              .getSemantics(find.byKey(const Key('files_filter_video')))
              .label,
          'Video 1',
        );

        await tester.tap(find.byKey(const Key('files_filter_video')));
        await tester.pumpAndSettle();
        expect(find.byType(SharedMediaGridTile), findsOneWidget);
        expect(find.byType(SharedFileRow), findsNothing);
        // Video chưa có ảnh bìa (máy chủ không trả thumbnail_url): ô thay thế,
        // không gọi tải ảnh lỗi.
        expect(find.byKey(const Key('file_video_fallback')), findsOneWidget);
      },
    );

    testWidgets('tìm theo tên lọc danh sách và số đếm', (tester) async {
      await openFiles(tester, files);
      await tester.tap(find.byKey(const Key('files_search_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('files_search')), 'bao');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('file_f3')), findsOneWidget);
      expect(find.byKey(const Key('file_f1')), findsNothing);
      expect(
        tester.getSemantics(find.byKey(const Key('files_filter_all'))).label,
        'Tất cả 1',
      );
      await tester.enterText(find.byKey(const Key('files_search')), 'không có');
      await tester.pumpAndSettle();
      expect(find.text('Không thấy tệp nào tên "không có"'), findsOneWidget);
    });

    test('nhãn kích thước tệp', () {
      expect(sharedFileSizeLabel(500), '500 B');
      expect(sharedFileSizeLabel(1536), '1,5 KB');
      expect(sharedFileSizeLabel(20 * 1024), '20 KB');
      expect(sharedFileSizeLabel(3 * 1024 * 1024), '3,0 MB');
    });
  });

  group('màn Việc của tôi', () {
    testWidgets('ô lọc có số việc, nhóm Quá hạn, trạng thái trống theo mục', (
      tester,
    ) async {
      phone(tester);
      final tasks = FakeTaskRepository([
        fakeTask(
          'q',
          'Gửi hợp đồng',
          CollaborationTaskStatus.open,
          // Màn dùng mốc 14/11 12:00 UTC; hạn tính theo UTC để không phụ
          // thuộc múi giờ máy chạy test.
          dueAt: DateTime.utc(2026, 11, 13, 12),
        ),
        fakeTask(
          't',
          'Họp khách',
          CollaborationTaskStatus.open,
          dueAt: DateTime.utc(2026, 11, 14, 15),
        ),
      ]);
      await tester.pumpWidget(
        workHubApp(
          repository: FakeWorkHubRepository(),
          tasks: tasks,
          home: const _MyTasksOnly(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .getSemantics(find.byKey(const Key('my_tasks_filter_open')))
            .label,
        'Chưa nhận 2',
      );
      expect(find.text('Quá hạn'), findsOneWidget);
      expect(find.text('Quá hạn 1 ngày'), findsOneWidget);
      expect(find.text('Hôm nay'), findsOneWidget);
      expect(find.textContaining('Hôm nay '), findsOneWidget);

      await tester.tap(find.byKey(const Key('my_tasks_filter_in_progress')));
      await tester.pumpAndSettle();
      expect(find.text('Bạn chưa nhận việc nào'), findsOneWidget);
      expect(find.text('Gửi hợp đồng'), findsNothing);
    });

    testWidgets('lọc Chưa nhận / Đã nhận / Hoàn thành và tìm theo tên', (
      tester,
    ) async {
      phone(tester);
      final tasks = FakeTaskRepository([
        fakeTask('a', 'Viết tài liệu API', CollaborationTaskStatus.open),
        fakeTask(
          'b',
          'Kiểm tra cụm lưu trữ',
          CollaborationTaskStatus.inProgress,
        ),
        fakeTask(
          'c',
          'Gửi báo cáo tuần',
          CollaborationTaskStatus.done,
          completedAt: DateTime.utc(2026, 11, 12),
        ),
        // Xong quá 7 ngày: không nằm ở "Hoàn thành" (khớp ô đếm ở thẻ), vẫn
        // tìm được theo tên.
        fakeTask(
          'd',
          'Chốt báo cáo tháng 9',
          CollaborationTaskStatus.done,
          completedAt: DateTime.utc(2026, 10, 1),
        ),
      ]);
      await tester.pumpWidget(
        workHubApp(
          repository: FakeWorkHubRepository(),
          tasks: tasks,
          home: const _MyTasksOnly(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Viết tài liệu API'), findsOneWidget);
      expect(find.text('Kiểm tra cụm lưu trữ'), findsNothing);

      await tester.tap(find.byKey(const Key('my_tasks_filter_in_progress')));
      await tester.pumpAndSettle();
      expect(find.text('Kiểm tra cụm lưu trữ'), findsOneWidget);
      expect(find.text('Viết tài liệu API'), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('my_tasks_filter_done')));
      await tester.tap(find.byKey(const Key('my_tasks_filter_done')));
      await tester.pumpAndSettle();
      expect(find.text('Gửi báo cáo tuần'), findsOneWidget);
      expect(find.text('Chốt báo cáo tháng 9'), findsNothing);
      expect(find.byKey(const Key('my_tasks_done_hint')), findsOneWidget);
      expect(tasks.listStatuses.last, 'all');

      await tester.tap(find.byKey(const Key('my_tasks_search_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('my_tasks_search')), 'cụm');
      await tester.pumpAndSettle();
      expect(find.text('Kiểm tra cụm lưu trữ'), findsOneWidget);
      expect(find.text('Gửi báo cáo tuần'), findsNothing);

      await tester.enterText(
        find.byKey(const Key('my_tasks_search')),
        'tháng 9',
      );
      await tester.pumpAndSettle();
      expect(find.text('Chốt báo cáo tháng 9'), findsOneWidget);
    });
  });

  group('khu Ứng dụng', () {
    test('màu ô ứng dụng: sáng pastel + biểu tượng màu, tối đậm + trắng', () {
      const palette = [
        workAppBlue,
        workAppOrange,
        workAppGreen,
        workAppViolet,
        workAppRed,
        workAppTeal,
        workAppGray,
      ];
      for (final base in palette) {
        final light = workAppTileColors(base, Brightness.light);
        for (final bg in [light.top, light.bottom]) {
          expect(bg.computeLuminance(), greaterThan(0.75), reason: '$base');
          expect(_contrast(light.icon, bg), greaterThanOrEqualTo(3));
        }
        final dark = workAppTileColors(base, Brightness.dark);
        expect(dark.icon, Colors.white);
        for (final bg in [dark.top, dark.bottom]) {
          expect(_contrast(Colors.white, bg), greaterThanOrEqualTo(3));
        }
      }
    });

    testWidgets(
      'ô Lịch họp, Tệp, Ghi chú: ô màu bo 14 gradient riêng; ô Thêm khác kiểu',
      (tester) async {
        phone(tester);
        await tester.pumpWidget(
          workHubApp(
            repository: FakeWorkHubRepository(canManage: true),
            tasks: FakeTaskRepository([]),
          ),
        );
        await tester.pumpAndSettle();
        final keys = [
          'app_meetings',
          'app_shared_files',
          'app_scheduled',
          'workspace_module_my_notes',
          'app_add',
        ];
        Finder colorBox(String key) => find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byKey(const Key('app_tile_color')),
        );
        final firstColors = <Color>{};
        for (final key in keys.take(4)) {
          expect(tester.getSize(colorBox(key)), const Size(52, 52));
          final decoration =
              tester.widget<DecoratedBox>(colorBox(key)).decoration
                  as BoxDecoration;
          expect(decoration.borderRadius, BorderRadius.circular(14));
          final gradient = decoration.gradient! as LinearGradient;
          firstColors.add(gradient.colors.first);
          final icon = tester.widget<Icon>(
            find.descendant(of: colorBox(key), matching: find.byType(Icon)),
          );
          expect(icon.size, 26);
          // Nền sáng: ô pastel nhạt, biểu tượng mang màu riêng (không trắng),
          // tương phản biểu tượng / nền ≥ 3:1; không bóng.
          expect(icon.color, isNot(Colors.white));
          expect(decoration.boxShadow, isNull);
          for (final color in gradient.colors) {
            expect(color.computeLuminance(), greaterThan(0.75));
            expect(_contrast(icon.color!, color), greaterThanOrEqualTo(3));
          }
        }
        expect(firstColors, hasLength(4), reason: 'mỗi ứng dụng một màu');
        // Ô Thêm: nền surface + viền đứt, không gradient.
        expect(colorBox('app_add'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('app_add')),
            matching: find.byKey(const Key('app_tile_dashed')),
          ),
          findsOneWidget,
        );
        // Lưới 4 cột: 4 ô đầu cùng hàng, cùng cỡ, chữ thẳng hàng; ô Thêm xuống hàng sau.
        final rects = [
          for (final key in keys.take(4)) tester.getRect(find.byKey(Key(key))),
        ];
        for (final rect in rects) {
          expect(rect.top, moreOrLessEquals(rects.first.top));
          expect(rect.width, moreOrLessEquals(rects.first.width));
          // Nhãn tối đa 2 dòng nên chiều cao ô có thể khác; ô vuông màu thì
          // cùng đỉnh (kiểm ở trên).
        }
        final labels = [
          'Lịch họp',
          'Tệp chia sẻ',
          'Hẹn giờ & nhắc',
          'Ghi chú',
        ].map((label) => tester.getRect(find.text(label).first));
        for (final rect in labels) {
          expect(rect.top, moreOrLessEquals(labels.first.top));
        }
        // Lưới đã có ô Thêm: không còn câu báo thừa "Chưa có lối tắt".
        expect(find.text('Chưa có lối tắt'), findsNothing);
      },
    );

    testWidgets('trong thanh tab nổi: nhóm cuối cuộn lên trên thanh', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        workHubApp(
          repository: FakeWorkHubRepository(canManage: true),
          tasks: FakeTaskRepository([]),
          home: WebTuiMobileScaffold(
            title: 'Công việc',
            showAppBar: false,
            selectedTab: 2,
            onTabSelected: (_) {},
            body: const WorkspaceToolsScreen(workspaceId: 'ws'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('workspace_tools_list')),
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
      final pill = tester.getRect(find.byKey(const ValueKey('bottom-tab-bar')));
      expect(
        tester.getRect(find.text('Chưa có cuộc họp sắp tới')).bottom,
        lessThanOrEqualTo(pill.top),
      );
      expect(
        tester.getRect(find.byKey(const Key('app_add'))).bottom,
        lessThanOrEqualTo(pill.top),
      );
    });
  });
}

class _ManageOnly extends StatelessWidget {
  const _ManageOnly();

  @override
  Widget build(BuildContext context) =>
      const ShortcutsManageScreen(workspaceId: 'ws');
}

class _MyTasksOnly extends StatelessWidget {
  const _MyTasksOnly();

  @override
  Widget build(BuildContext context) =>
      MyTasksScreen(workspaceId: 'ws', now: DateTime.utc(2026, 11, 14, 12));
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
