import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:webtui_chat/core/result/result.dart';
import 'package:webtui_chat/features/conversations/data/repositories/image_picker_message_attachment_repository.dart';
import 'package:webtui_chat/features/conversations/domain/entities/chat_message.dart';

void main() {
  late Directory folder;
  setUp(() async => folder = await Directory.systemTemp.createTemp('anh'));
  tearDown(() => folder.delete(recursive: true));

  Future<(_Picker, PickedMessageAttachment)> pick(
    MessageAttachmentPickSource source,
  ) async {
    final file = File('${folder.path}/IMG_0001.jpg');
    await file.writeAsBytes([1, 2, 3]);
    final picker = _Picker(XFile(file.path));
    final result = await ImagePickerMessageAttachmentRepository(
      picker: picker,
    ).pick(source);
    return (picker, (result as Success<PickedMessageAttachment?>).value!);
  }

  test('ảnh thường gửi gọn: 1600 điểm ảnh', () async {
    for (final (source, from) in [
      (MessageAttachmentPickSource.camera, ImageSource.camera),
      (MessageAttachmentPickSource.gallery, ImageSource.gallery),
    ]) {
      final (picker, picked) = await pick(source);
      expect(picker.request, (from, 1600.0, 1600.0, 82));
      expect(picked.fileName, 'IMG_0001.jpg');
    }
  });

  test('ảnh giấy tờ gửi nét để đọc được chữ: 2400 điểm ảnh', () async {
    final (camera, scanned) = await pick(
      MessageAttachmentPickSource.camera.forDocument,
    );
    expect(camera.request, (ImageSource.camera, 2400.0, 2400.0, 92));
    expect(scanned.fileName, startsWith('scan_document_'));

    final (gallery, chosen) = await pick(
      MessageAttachmentPickSource.gallery.forDocument,
    );
    expect(gallery.request, (ImageSource.gallery, 2400.0, 2400.0, 92));
    expect(chosen.fileName, 'IMG_0001.jpg');
  });

  test('chỉ ảnh mới có bản nét, nguồn khác giữ nguyên', () {
    for (final source in MessageAttachmentPickSource.values) {
      expect(source.forDocument, switch (source) {
        MessageAttachmentPickSource.camera =>
          MessageAttachmentPickSource.documentScan,
        MessageAttachmentPickSource.gallery =>
          MessageAttachmentPickSource.documentGallery,
        _ => source,
      });
    }
  });
}

final class _Picker extends ImagePicker {
  _Picker(this.image);

  final XFile image;
  late (ImageSource, double?, double?, int?) request;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    request = (source, maxWidth, maxHeight, imageQuality);
    return image;
  }
}
