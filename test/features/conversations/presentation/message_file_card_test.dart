import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/providers/foundation_providers.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';
import 'package:webtui_chat/design_system/tokens/webtui_colors.dart';
import 'package:webtui_chat/features/auth/domain/repositories/auth_token_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';
import 'package:webtui_chat/features/conversations/presentation/controllers/message_file_saver.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/message_file_card.dart';
import 'package:webtui_chat/features/conversations/presentation/widgets/message_media_widgets.dart';
import 'package:webtui_chat/l10n/app_strings.dart';

import '../../../support/system_font.dart';
import 'chat_room_body_harness.dart';

/// Nút vuông lưu tệp về máy ở góc thẻ.
final _save = find.descendant(
  of: find.byType(MessageFileCard),
  matching: find.byType(InkResponse),
);

/// Thẻ tệp trong tin nhắn: dáng thẻ, trạng thái gửi / tải, mở và lưu về máy.
void main() {
  setUpAll(loadSystemRobotoForTests);

  ChatMessage pdf(
    String id, {
    required bool mine,
    String name = 'Hợp đồng.pdf',
    String? body,
    String? downloadPath,
    Map<String, Object?> metadata = const {},
    List<MessageReactionSummary> reactions = const [],
  }) => harnessMedia(
    id,
    mine: mine,
    at: harnessTime(9, 0),
    mime: 'application/pdf',
    name: name,
    byteSize: 466033,
    body: body ?? 'Đã gửi file $name',
    downloadPath: downloadPath,
    metadata: metadata,
    reactions: reactions,
  );

  test('dung lượng theo kiểu Việt; tiếng Anh dùng dấu chấm', () {
    addTearDown(() => AppStrings.current = const AppStringsVi());
    expect(messageFileSizeText(0), '');
    expect(messageFileSizeText(512), '512 B');
    expect(messageFileSizeText(466033), '455,1 KB');
    expect(messageFileSizeText(1258291), '1,2 MB');
    expect(messageFileSizeText(2 * 1024 * 1024 * 1024), '2,0 GB');
    AppStrings.current = const AppStringsEn();
    expect(messageFileSizeText(466033), '455.1 KB');
  });

  test('trang giấy: đuôi ngắn in chữ, mỗi loại một màu', () {
    expect(fileTypeLabel('Hợp đồng.PDF'), 'PDF');
    expect(fileTypeLabel('a.docx'), 'DOCX');
    for (final name in ['LICENSE', '.env', 'ghi-chu.markdown', 'a.']) {
      expect(fileTypeLabel(name), '', reason: name);
    }
    final colors = {
      for (final name in ['a.pdf', 'a.docx', 'a.xlsx', 'a.pptx', 'a.zip', 'a'])
        fileTypeColor(name),
    };
    expect(colors, hasLength(6));
    expect(
      fileTypeColor('hop-dong', mimeType: 'application/pdf'),
      fileTypeColor('a.pdf'),
    );
  });

  test('màu trang giấy: chữ trắng đủ rõ, nền tối không chìm vào thẻ', () {
    addTearDown(() => WebTuiColors.apply(Brightness.light));
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
      return x > y ? x / y : y / x;
    }

    for (final brightness in Brightness.values) {
      WebTuiColors.apply(brightness);
      for (final (name, mime) in const [
        ('a.pdf', ''),
        ('a.docx', ''),
        ('a.xlsx', ''),
        ('a.csv', ''),
        ('a.pptx', ''),
        ('a.zip', ''),
        ('a.json', ''),
        ('a.md', ''),
        ('a.txt', ''),
        ('a', 'image/heic'),
        ('a', 'video/mp4'),
        ('a', 'audio/mpeg'),
      ]) {
        final page = fileTypeColor(name, mimeType: mime);
        final reason = '$name $mime $brightness';
        expect(
          contrast(page, Colors.white),
          greaterThanOrEqualTo(4.5),
          reason: reason,
        );
        expect(
          contrast(page, WebTuiColors.surface),
          greaterThanOrEqualTo(3),
          reason: reason,
        );
      }
    }
  });

  testWidgets('tin mình và tin người khác cùng một kiểu thẻ, vừa bề ngang', (
    tester,
  ) async {
    await pumpChatRoom(
      tester,
      messages: [pdf('a', mine: false), pdf('b', mine: true)],
    );
    final cards = find.byType(MessageFileCard);
    expect(cards, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final material = find.descendant(
        of: cards.at(i),
        matching: find.byType(Material),
      );
      expect(
        tester.widget<Material>(material.first).color,
        WebTuiColors.surface,
      );
      expect(tester.getSize(cards.at(i)).width, MessageFileCard.maxWidth);
    }
    expect(find.text('PDF'), findsNWidgets(2));
    expect(find.text('Hợp đồng.pdf'), findsNWidgets(2));
    expect(find.text('455,1 KB'), findsNWidgets(2));
    expect(find.text('Nhấn để mở'), findsNWidgets(2));
    // Câu máy tự ghi "Đã gửi file ..." không hiện lại bên dưới thẻ.
    expect(find.textContaining('Đã gửi file'), findsNothing);
  });

  testWidgets('màn hẹp, chữ to, tên dài: không tràn', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpChatRoom(
      tester,
      size: const Size(320, 640),
      messages: [
        pdf('a', mine: false, name: '${'Bảng tổng hợp công nợ ' * 6}.pdf'),
        pdf(
          'b',
          mine: true,
          metadata: const {
            'delivery_status': 'uploading',
            'upload_progress': 1.0,
          },
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    for (final card in find.byType(MessageFileCard).evaluate()) {
      final box = card.renderObject! as RenderBox;
      final left = box.localToGlobal(Offset.zero).dx;
      expect(left, greaterThanOrEqualTo(0));
      expect(left + box.size.width, lessThanOrEqualTo(320));
    }
  });

  testWidgets('đang gửi: hiện phần trăm, chưa mở / lưu được; gửi lỗi: ẩn nút', (
    tester,
  ) async {
    await pumpChatRoom(
      tester,
      messages: [
        pdf(
          'a',
          mine: true,
          downloadPath: '',
          metadata: const {
            'delivery_status': 'uploading',
            'upload_progress': 0.42,
          },
        ),
      ],
    );
    expect(find.text('Đang tải lên 42%'), findsOneWidget);
    expect(find.text('Nhấn để mở'), findsNothing);
    final card = tester.widget<MessageFileCard>(find.byType(MessageFileCard));
    expect(card.onOpen, isNull);
    expect(card.onSave, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await pumpChatRoom(
      tester,
      messages: [
        pdf(
          'a',
          mine: true,
          downloadPath: '',
          metadata: const {'delivery_status': 'failed'},
        ),
      ],
    );
    expect(find.text('Nhấn để mở'), findsNothing);
    expect(_save, findsNothing);
  });

  testWidgets('cảm xúc hiện dưới tin chỉ có tệp, tin có chữ thì không lặp', (
    tester,
  ) async {
    const heart = [
      MessageReactionSummary(emoji: '❤️', count: 2, reactedByMe: true),
    ];
    await pumpChatRoom(
      tester,
      messages: [pdf('a', mine: true, reactions: heart)],
    );
    expect(find.text('❤️ 2'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(WebTuiReactionChips)).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.byType(MessageFileCard)).dy,
      ),
    );
    await pumpChatRoom(
      tester,
      messages: [pdf('a', mine: true, body: 'Anh xem nhé', reactions: heart)],
    );
    expect(find.text('❤️ 2'), findsOneWidget);
  });

  testWidgets('bấm thẻ để mở, bấm nút vuông 44px chỉ để lưu', (tester) async {
    var opened = 0;
    var saved = 0;
    Widget host({String? status}) => MaterialApp(
      home: Center(
        child: MessageFileCard(
          name: 'a.pdf',
          byteSize: 10,
          status: status,
          onOpen: () => opened++,
          onSave: () => saved++,
        ),
      ),
    );
    await tester.pumpWidget(host());
    await tester.tap(find.text('a.pdf'));
    expect((opened, saved), (1, 0));
    expect(tester.getSize(_save), const Size.square(44));
    expect(find.bySemanticsLabel('Lưu a.pdf về máy'), findsOneWidget);
    await tester.tap(_save);
    expect((opened, saved), (1, 1));

    await tester.pumpWidget(host(status: 'Đang tải về…'));
    await tester.tap(find.text('a.pdf'));
    await tester.tap(_save);
    expect((opened, saved), (1, 1));
  });

  for (final (place, target) in [
    ('thẻ', find.text('Hợp đồng.pdf')),
    ('nút lưu', _save),
  ]) {
    testWidgets('nhấn giữ trên $place mở bảng thao tác của tin', (
      tester,
    ) async {
      await pumpChatRoom(tester, messages: [pdf('a', mine: true)]);
      await tester.longPress(target);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Trả lời'), findsOneWidget);
    });
  }

  testWidgets('ô tệp chờ gửi dùng cùng trang giấy', (tester) async {
    await pumpChatRoom(
      tester,
      messages: const [],
      pendingAttachments: const [
        MessageAttachmentUploadItem(
          clientAttachmentId: 'c1',
          status: MessageAttachmentUploadStatus.queued,
          picked: PickedMessageAttachment(
            path: '',
            fileName: 'Lương.xlsx',
            mimeType: 'application/octet-stream',
            byteSize: 466033,
            kind: MessageAttachmentKind.file,
          ),
        ),
      ],
    );
    expect(find.widgetWithText(FileTypePage, 'XLSX'), findsOneWidget);
    expect(find.textContaining('455,1 KB'), findsOneWidget);
  });

  group('lưu về máy', () {
    late HttpServer server;
    late Directory temp;
    late Completer<void> release;
    final requests = <String?>[];
    const content = 'nội dung hợp đồng';
    final contentBytes = utf8.encode(content);

    /// Máy chủ thử trên máy: giữ tệp lại tới khi [release] xong.
    Future<void> start(WidgetTester tester) async {
      requests.clear();
      release = Completer<void>();
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp('message-file-card-');
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          requests.add(request.headers.value('authorization'));
          await release.future;
          request.response
            ..contentLength = contentBytes.length
            ..add(contentBytes);
          await request.response.close();
        });
      });
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => temp.path);
      addTearDown(() async {
        HttpOverrides.global = overrides;
        messenger.setMockMethodCallHandler(channel, null);
        await server.close(force: true);
        await temp.delete(recursive: true);
      });
    }

    Widget host(_Saver saver, {bool leftRoom = false}) {
      final origin = Uri.parse('http://127.0.0.1:${server.port}');
      final discovery = _discovery(origin);
      return ProviderScope(
        overrides: [
          activeServerDiscoveryProvider.overrideWithValue(discovery),
          authTokenRepositoryProvider.overrideWithValue(
            _Tokens(discovery.instanceScope.storageId),
          ),
          messageFileSaverProvider.overrideWithValue(saver),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: leftRoom
                ? const Text('Danh sách chat')
                : MessageFileAttachmentView(
                    apiBaseUri: origin,
                    attachment: MessageAttachment(
                      id: 'att',
                      workspaceId: 'ws',
                      messageId: 'm',
                      fileId: 'f',
                      createdAt: DateTime(2026),
                      file: UploadedMessageFile(
                        id: 'f',
                        name: 'Hợp đồng.pdf',
                        mimeType: 'application/pdf',
                        byteSize: contentBytes.length,
                        downloadPath: '/api/v1/workspaces/ws/files/f/download',
                        createdAt: DateTime(2026),
                      ),
                    ),
                  ),
          ),
        ),
      );
    }

    Future<void> waitFor(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    testWidgets('tải bằng phiên đăng nhập, lưu đúng tên, báo đã lưu', (
      tester,
    ) async {
      await start(tester);
      final saver = _Saver(MessageFileSaveResult.saved);
      await tester.pumpWidget(host(saver));
      await tester.tap(_save);
      await waitFor(tester, () => requests.isNotEmpty);
      expect(find.text('Đang tải về…'), findsOneWidget);
      // Đang tải: bấm nữa không tải thêm lần hai.
      await tester.tap(_save);
      release.complete();
      await waitFor(tester, () => saver.saved.isNotEmpty);
      await tester.pump();
      expect(requests, ['Bearer phien-thu']);
      expect(saver.saved, [('Hợp đồng.pdf', content)]);
      expect(find.text('Đã lưu vào thư mục Tải về của máy.'), findsOneWidget);
      expect(find.text('Nhấn để mở'), findsOneWidget);
    });

    testWidgets('rời phòng chat giữa chừng vẫn lưu xong', (tester) async {
      await start(tester);
      final saver = _Saver(MessageFileSaveResult.saved);
      await tester.pumpWidget(host(saver));
      await tester.tap(_save);
      await waitFor(tester, () => requests.isNotEmpty);
      await tester.pumpWidget(host(saver, leftRoom: true));
      expect(find.byType(MessageFileCard), findsNothing);
      release.complete();
      await waitFor(tester, () => saver.saved.isNotEmpty);
      await tester.pump();
      expect(find.text('Đã lưu vào thư mục Tải về của máy.'), findsOneWidget);
    });

    testWidgets('lưu lỗi thì báo và bấm lại được', (tester) async {
      await start(tester);
      release.complete();
      final saver = _Saver(MessageFileSaveResult.failed);
      await tester.pumpWidget(host(saver));
      await tester.tap(_save);
      await waitFor(tester, () => saver.saved.isNotEmpty);
      await tester.pump();
      expect(
        find.text('Không lưu được tệp. Kiểm tra mạng rồi thử lại.'),
        findsOneWidget,
      );
      await tester.tap(_save);
      await waitFor(tester, () => saver.saved.length == 2);
    });
  });
}

final class _Saver implements MessageFileSaver {
  _Saver(this.result);

  final MessageFileSaveResult result;
  final saved = <(String, String)>[];

  @override
  Future<MessageFileSaveResult> save(File file, {required String name}) async {
    saved.add((name, file.readAsStringSync()));
    return result;
  }
}

final class _Tokens implements AuthTokenRepository {
  _Tokens(String scopeId)
    : _guard = AuthTokenMutationGuard(
        instanceScopeId: scopeId,
        generation: 'g1',
      );

  final AuthTokenMutationGuard _guard;

  @override
  Future<AuthTokenMutationGuard?> captureMutationGuard() async => _guard;

  @override
  Future<bool> isMutationGuardCurrent(AuthTokenMutationGuard guard) async =>
      guard == _guard;

  @override
  Future<String?> readAccessTokenIfCurrent(
    AuthTokenMutationGuard guard,
  ) async => 'phien-thu';

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

SelfHostedServerDiscovery _discovery(Uri origin) => SelfHostedServerDiscovery(
  instanceId: '11111111-1111-4111-8111-111111111111',
  discoveryVersion: '1',
  domain: origin.host,
  name: 'Máy chủ thử',
  apiBaseUri: origin,
  wsBaseUri: origin.replace(scheme: 'ws', path: '/ws'),
  registrationMode: 'open',
  appVersion: 'test',
  apiContractVersion: 1,
  serverVersion: 'test',
  minimumSupportedMobileVersion: '1.0.0',
  capabilities: const SelfHostedCapabilities(
    moderation: true,
    reporting: true,
    blocking: true,
    accountDeletion: true,
    legalAcceptance: true,
  ),
);
