import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ide_web/domain/ide_web_file.dart';

/// Kết quả lưu tệp của tin nhắn về máy.
enum MessageFileSaveResult {
  /// Đã nằm trong thư mục Tải về của máy (Android 10 trở lên).
  saved,

  /// Đã mở bảng chia sẻ để người dùng chọn nơi lưu (iPhone).
  shared,

  /// Máy không cho lưu thẳng (Android dưới 10).
  unsupported,
  failed,
}

/// Lưu tệp đã tải (bản rõ trong thư mục tạm của app) về máy, mang tên gốc.
abstract interface class MessageFileSaver {
  Future<MessageFileSaveResult> save(File file, {required String name});
}

/// Qua kênh `webtui/downloads` sẵn có: Android chép vào thư mục Tải về, iPhone
/// mở bảng chia sẻ (có "Lưu vào Tệp").
final class PlatformMessageFileSaver implements MessageFileSaver {
  const PlatformMessageFileSaver({
    MethodChannel channel = const MethodChannel('webtui/downloads'),
    TargetPlatform? platform,
  }) : _channel = channel,
       _platform = platform;

  final MethodChannel _channel;
  final TargetPlatform? _platform;

  @override
  Future<MessageFileSaveResult> save(File file, {required String name}) async {
    final safeName = ideWebSafeFileName(name);
    try {
      if ((_platform ?? defaultTargetPlatform) == TargetPlatform.iOS) {
        // Bảng chia sẻ lấy tên từ đường dẫn mà tệp tải về mang tên băm: chép
        // sang thư mục con cạnh nó, được dọn cùng lúc với bản gốc.
        final directory = Directory('${file.path}-luu');
        await directory.create(recursive: true);
        final copy = await file.copy('${directory.path}/$safeName');
        await _channel.invokeMethod<void>('shareFile', {
          'path': copy.path,
          'name': safeName,
        });
        return MessageFileSaveResult.shared;
      }
      final saved = await _channel.invokeMethod<bool>('saveToDownloads', {
        'path': file.path,
        'name': safeName,
        'mime': ideWebMimeTypeFor(safeName),
      });
      return saved == true
          ? MessageFileSaveResult.saved
          : MessageFileSaveResult.unsupported;
    } on Object {
      return MessageFileSaveResult.failed;
    }
  }
}

final messageFileSaverProvider = Provider<MessageFileSaver>(
  (ref) => const PlatformMessageFileSaver(),
);
