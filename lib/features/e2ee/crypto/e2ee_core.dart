/// Ruột lõi mã hoá đầu cuối v1 (đặc tả E2EE v1) bằng Dart thuần, không phụ
/// thuộc nền tảng (chỉ dùng chú thích `visibleForTesting`): định dạng byte, mã
/// hoá / giải mã, ký / kiểm chữ ký của mọi loại bản ghi. Không gọi mạng, không
/// lưu gì: bên gọi giữ khoá và trạng thái (danh sách máy đã kiểm, nhật ký thành
/// viên đã ghim).
///
/// KHÔNG nhập thẳng tệp này. Mã chạy thật nhập `e2ee_crypto.dart` (chỉ có hàm
/// tự sinh nonce / salt / khoá tạm / khoá tệp ngẫu nhiên); test nhập thêm
/// `testing.dart` (các hàm nhận những giá trị đó từ bên gọi, chỉ để dựng lại
/// đúng từng byte của dữ liệu thử).
///
/// Kết quả phải khớp từng byte với bộ dữ liệu thử chung
/// (test/fixtures/e2ee-v1-vectors.json). Mỗi phần nằm một tệp `part` để các
/// hàm nội bộ (bộ đọc TLV, nhãn tách miền) dùng chung mà không lộ ra ngoài.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

part 'backup.dart';
part 'device_list.dart';
part 'edwards.dart';
part 'envelope.dart';
part 'epoch.dart';
part 'errors.dart';
part 'file.dart';
part 'fingerprint.dart';
part 'freshness.dart';
part 'history.dart';
part 'hpke.dart';
part 'link.dart';
part 'membership.dart';
part 'message.dart';
part 'primitives.dart';
part 'recovery.dart';
part 'tlv.dart';
