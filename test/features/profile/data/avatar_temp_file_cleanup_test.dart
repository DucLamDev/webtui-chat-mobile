import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:webtui_chat/core/network/api_transport.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/data/datasources/conversation_remote_data_source.dart';
import 'package:webtui_chat/features/conversations/data/repositories/channel_avatar_repository_impl.dart';
import 'package:webtui_chat/features/profile/data/datasources/avatar_remote_data_source.dart';
import 'package:webtui_chat/features/profile/data/repositories/avatar_upload_repository_impl.dart';
import 'package:webtui_chat/features/profile/domain/entities/avatar_upload.dart';

/// Ảnh đại diện đã cắt (bản rõ trong thư mục tạm) bị xoá sau khi tải lên,
/// thành công hay lỗi; tệp không do app tạo thì để nguyên.
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('avatar-temp-');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  File image(String name) =>
      File(p.join(temp.path, name))..writeAsBytesSync(const [137, 80, 78, 71]);

  PickedAvatar picked(File file) => PickedAvatar(
    path: file.path,
    fileName: p.basename(file.path),
    mimeType: 'image/png',
  );

  const userAvatarPayload = {
    'data': {
      'avatar': {'avatar_path': '/api/v1/users/avatars/u-1.png'},
    },
  };
  const channelPayload = {
    'data': {
      'channel': {
        'id': 'ch-1',
        'workspace_id': 'ws',
        'name': 'Nhóm A',
        'type': 'private',
        'membership_status': 'active',
        'updated_at': '2026-12-08T08:00:00Z',
      },
    },
  };

  group('ảnh đại diện của tôi (AvatarUploadRepositoryImpl)', () {
    AvatarUploadRepositoryImpl repository(_Transport transport) =>
        AvatarUploadRepositoryImpl(AvatarRemoteDataSource(transport));

    test('tải lên xong: xoá ảnh đã cắt', () async {
      final cropped = image('avatar_1733650000000000.png');
      final result = await repository(
        _Transport(payload: userAvatarPayload),
      ).upload(workspaceId: 'ws', avatar: picked(cropped));
      expect(result, isA<Success<UploadedAvatar>>());
      expect(cropped.existsSync(), isFalse);
    });

    test('tải lên lỗi: vẫn xoá ảnh đã cắt', () async {
      final cropped = image('avatar_42.png');
      final result = await repository(
        _Transport(error: StateError('offline')),
      ).upload(workspaceId: 'ws', avatar: picked(cropped));
      expect(result, isA<FailureResult<UploadedAvatar>>());
      expect(cropped.existsSync(), isFalse);
    });

    test('tệp không đúng mẫu ảnh đã cắt thì không xoá', () async {
      final userFile = image('photo.png');
      final lookalike = image('avatar_backup.png');
      for (final file in [userFile, lookalike]) {
        await repository(
          _Transport(payload: userAvatarPayload),
        ).upload(workspaceId: 'ws', avatar: picked(file));
        expect(file.existsSync(), isTrue, reason: file.path);
      }
    });
  });

  group('ảnh nhóm (ChannelAvatarRepositoryImpl)', () {
    ChannelAvatarRepositoryImpl repository(_Transport transport) =>
        ChannelAvatarRepositoryImpl(ConversationRemoteDataSource(transport));

    Future<Result<Object>> upload(_Transport transport, File file) =>
        repository(
          transport,
        ).upload(workspaceId: 'ws', channelId: 'ch-1', avatar: picked(file));

    test('tải lên xong: xoá ảnh đã cắt', () async {
      final cropped = image('avatar_1733650000000001.png');
      final result = await upload(_Transport(payload: channelPayload), cropped);
      expect(result, isA<Success<Object>>());
      expect(cropped.existsSync(), isFalse);
    });

    test('tải lên lỗi: vẫn xoá ảnh đã cắt', () async {
      final cropped = image('avatar_7.png');
      final result = await upload(
        _Transport(error: StateError('offline')),
        cropped,
      );
      expect(result, isA<FailureResult<Object>>());
      expect(cropped.existsSync(), isFalse);
    });

    test('tệp không đúng mẫu ảnh đã cắt thì không xoá', () async {
      final userFile = image('nhom.png');
      final lookalike = image('avatar_1.png.bak');
      for (final file in [userFile, lookalike]) {
        await upload(_Transport(payload: channelPayload), file);
        expect(file.existsSync(), isTrue, reason: file.path);
      }
    });
  });
}

final class _Transport implements ApiTransport {
  _Transport({this.payload, this.error});

  final Object? payload;
  final Object? error;

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final failure = error;
    if (failure != null) throw failure;
    return Response<T>(
      data: payload as T,
      requestOptions: RequestOptions(path: path),
    );
  }

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();

  @override
  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();

  @override
  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();

  @override
  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => throw UnimplementedError();
}
