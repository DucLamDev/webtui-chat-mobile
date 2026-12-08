part of 'e2ee_crypto.dart';

/// Một trường TLV: thẻ 1 byte, độ dài 4 byte big-endian, rồi giá trị.
final class TlvField {
  TlvField(this.tag, List<int> value) : value = Uint8List.fromList(value);

  final int tag;
  final Uint8List value;
}

/// Ghép các trường thành bản ghi. Thẻ từ 1 và tăng dần chặt nên mỗi bộ giá trị
/// chỉ có một cách mã hoá: byte của bản ghi vừa là AAD vừa là phần được ký.
Uint8List encodeTlv(List<TlvField> fields) {
  var last = 0;
  for (final f in fields) {
    if (f.tag == 0 || f.tag > 255 || f.tag <= last) {
      throw _malformed('thẻ ${f.tag} sai thứ tự');
    }
    if (f.value.length > 0xffffffff) {
      throw _malformed('trường ${f.tag} quá dài');
    }
    last = f.tag;
  }
  final out = BytesBuilder(copy: false);
  for (final f in fields) {
    out
      ..addByte(f.tag)
      ..add(_u32be(f.value.length))
      ..add(f.value);
  }
  return out.toBytes();
}

/// Một thẻ được phép trong một loại bản ghi. size > 0: độ dài cố định; size = 0:
/// độ dài thay đổi, tối đa [max].
final class _FieldSpec {
  const _FieldSpec(
    this.tag, {
    this.required = false,
    this.size = 0,
    this.max = 0,
  });

  final int tag;
  final bool required;
  final int size;
  final int max;
}

const _tagVersion = 0x01;
const _tagSuite = 0x02;

const List<_FieldSpec> _versionSpecs = [
  _FieldSpec(_tagVersion, required: true, size: 1),
  _FieldSpec(_tagSuite, required: true, size: 1),
];

List<TlvField> _versionFields() => [
  _u8Field(_tagVersion, e2eeVersion),
  _u8Field(_tagSuite, e2eeSuite),
];

/// Bản ghi đã tách, tra theo thẻ.
final class _TlvRecord {
  _TlvRecord(this._fields);

  final Map<int, Uint8List> _fields;

  bool has(int tag) => _fields.containsKey(tag);
  Uint8List raw(int tag) => _fields[tag]!;
  int u8(int tag) => _fields[tag]![0];
  int u32(int tag) => _readU32(_fields[tag]!, 0);
  int u64(int tag) => _readU64(_fields[tag]!, 0);
  E2eeId id(int tag) => E2eeId(_fields[tag]!);
  Uint8List bytes(int tag) => Uint8List.fromList(_fields[tag]!);
}

bool _hasVersionSpecs(List<_FieldSpec> specs) =>
    specs.length >= 2 &&
    specs[0].tag == _tagVersion &&
    specs[0].size == 1 &&
    specs[1].tag == _tagSuite &&
    specs[1].size == 1;

/// Đọc hai trường đầu (phiên bản, bộ thuật toán) nếu bản ghi bắt đầu đúng như
/// vậy; null thì để bộ đọc chặt báo lỗi định dạng.
(int, int)? _peekVersion(List<int> data) {
  if (data.length < 12 ||
      data[0] != _tagVersion ||
      _readU32(data, 1) != 1 ||
      data[6] != _tagSuite ||
      _readU32(data, 7) != 1) {
    return null;
  }
  return (data[5], data[11]);
}

/// Bộ đọc chặt (đặc tả E2EE v1, mục 3): thẻ lạ, trùng, sai thứ tự, sai độ dài,
/// vượt độ dài tối đa, thiếu trường bắt buộc, thừa byte đều là `malformed`.
/// Bản ghi có phiên bản: xem phiên bản và bộ thuật toán TRƯỚC mọi luật khác,
/// nên bản ghi của phiên bản sau báo `unsupported` chứ không `malformed`.
_TlvRecord _decodeTlv(List<int> data, int maxTotal, List<_FieldSpec> specs) {
  if (_hasVersionSpecs(specs)) {
    final v = _peekVersion(data);
    if (v != null && (v.$1 != e2eeVersion || v.$2 != e2eeSuite)) {
      throw _unsupported('phiên bản ${v.$1}, bộ thuật toán ${v.$2}');
    }
  }
  if (data.length > maxTotal) {
    throw _malformed('bản ghi dài ${data.length} byte, tối đa $maxTotal');
  }
  final byTag = {for (final s in specs) s.tag: s};
  final fields = <int, Uint8List>{};
  var last = 0;
  var pos = 0;
  while (pos < data.length) {
    if (data.length - pos < 5) {
      throw _malformed('thiếu phần đầu trường');
    }
    final tag = data[pos];
    final length = _readU32(data, pos + 1);
    pos += 5;
    if (tag <= last) {
      throw _malformed('thẻ $tag trùng hoặc sai thứ tự');
    }
    last = tag;
    final spec = byTag[tag];
    if (spec == null) {
      throw _malformed('thẻ lạ $tag');
    }
    if (length > data.length - pos) {
      throw _malformed('trường $tag vượt quá bản ghi');
    }
    if (spec.size > 0 && length != spec.size) {
      throw _malformed('trường $tag dài $length byte, phải ${spec.size}');
    }
    if (spec.size == 0 && length > spec.max) {
      throw _malformed('trường $tag dài $length byte, tối đa ${spec.max}');
    }
    fields[tag] = Uint8List.fromList(data.sublist(pos, pos + length));
    pos += length;
  }
  for (final s in specs) {
    if (s.required && !fields.containsKey(s.tag)) {
      throw _malformed('thiếu trường ${s.tag}');
    }
  }
  return _TlvRecord(fields);
}

void _checkVersion(_TlvRecord r) {
  if (r.u8(_tagVersion) != e2eeVersion || r.u8(_tagSuite) != e2eeSuite) {
    throw _unsupported(
      'phiên bản ${r.u8(_tagVersion)}, bộ thuật toán ${r.u8(_tagSuite)}',
    );
  }
}

TlvField _u8Field(int tag, int v) => TlvField(tag, [v]);

TlvField _u32Field(int tag, int v) => TlvField(tag, _u32be(v));

TlvField _u64Field(int tag, int v) => TlvField(tag, _u64be(v));

TlvField _idField(int tag, E2eeId v) => TlvField(tag, v.bytes);

TlvField _bytesField(int tag, List<int> v) => TlvField(tag, v);
