import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ide_web_view.dart';

/// Giới hạn hợp lý của số đo: ngoài khoảng này coi là "không đo được".
const ideWebLoadMaxFiles = 10000;
const ideWebLoadMaxBytes = 1 << 40;
const ideWebLoadMaxMs = 10 * 60 * 1000;

/// Đoạn JS đo lần tải trang: chỉ trả về SỐ (không URL, tên tệp, nội dung).
/// Lỗi thì trả `null`.
const ideWebLoadStatsScript = '''
(function(){try{
var nav=(performance.getEntriesByType('navigation')||[])[0];
var res=performance.getEntriesByType('resource')||[];
var n=res.length,cached=0,transfer=0,decoded=0,i,r;
for(i=0;i<res.length;i++){r=res[i];
if(r.transferSize===0&&r.decodedBodySize>0)cached++;
transfer+=r.transferSize||0;decoded+=r.decodedBodySize||0;}
var pageMs=0;
if(nav){transfer+=nav.transferSize||0;decoded+=nav.decodedBodySize||0;
pageMs=nav.duration>0?nav.duration:(nav.loadEventEnd-nav.startTime);}
return JSON.stringify({n:n,cached:cached,transfer:Math.round(transfer),
decoded:Math.round(decoded),pageMs:Math.round(pageMs>0?pageMs:0)});
}catch(e){return null;}})()
''';

/// Số đo thô của một lần tải trang IDE.
final class IdeWebLoadReading {
  const IdeWebLoadReading({
    required this.files,
    required this.cached,
    required this.transferBytes,
    required this.decodedBytes,
    required this.pageMs,
  });

  /// Số tệp.
  final int files;

  /// Số tệp lấy từ bộ nhớ đệm.
  final int cached;
  final int transferBytes;
  final int decodedBytes;
  final int pageMs;

  int get network => files - cached;

  /// Máy không cho đo dung lượng (có tệp mà cả hai tổng đều 0).
  bool get sizeKnown => !(files > 0 && transferBytes == 0 && decodedBytes == 0);
}

/// Đọc kết quả JS ở cả hai nền tảng: iOS có thể trả chuỗi JSON bọc thêm dấu
/// nháy, Android trả chuỗi đã escape. Sai dạng / ngoài giới hạn → `null`.
IdeWebLoadReading? parseIdeWebLoadReading(Object? raw) {
  Object? value = raw;
  // Bóc từng lớp chuỗi (tối đa 3 lớp) tới khi ra đối tượng JSON.
  for (var i = 0; i < 3 && value is String; i++) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return null;
    }
  }
  if (value is! Map) return null;
  int? field(String key, int max) {
    final v = value is Map ? value[key] : null;
    final n = v is int
        ? v
        : (v is double && v.isFinite && v == v.truncateToDouble()
              ? v.toInt()
              : null);
    return n == null || n < 0 || n > max ? null : n;
  }

  final files = field('n', ideWebLoadMaxFiles);
  final cached = field('cached', ideWebLoadMaxFiles);
  final transfer = field('transfer', ideWebLoadMaxBytes);
  final decoded = field('decoded', ideWebLoadMaxBytes);
  final pageMs = field('pageMs', ideWebLoadMaxMs);
  if (files == null ||
      cached == null ||
      transfer == null ||
      decoded == null ||
      pageMs == null ||
      cached > files) {
    return null;
  }
  return IdeWebLoadReading(
    files: files,
    cached: cached,
    transferBytes: transfer,
    decodedBytes: decoded,
    pageMs: pageMs,
  );
}

/// Số liệu đầy đủ của một lượt mở.
final class IdeWebLoadStats {
  const IdeWebLoadStats({required this.reading, required this.totalMs});

  final IdeWebLoadReading reading;

  /// Từ lúc bắt đầu mở trang (có thể trước khi bấm, khi tải sẵn) tới lúc IDE
  /// hiện (đồng hồ của app).
  final int totalMs;
}

sealed class IdeWebLoadStatsState {
  const IdeWebLoadStatsState();
}

/// Chưa có lượt nào.
final class IdeWebLoadNone extends IdeWebLoadStatsState {
  const IdeWebLoadNone();
}

/// Đang tải / chờ đo.
final class IdeWebLoadMeasuring extends IdeWebLoadStatsState {
  const IdeWebLoadMeasuring();
}

final class IdeWebLoadReady extends IdeWebLoadStatsState {
  const IdeWebLoadReady(this.stats);

  final IdeWebLoadStats stats;
}

/// Không đo được dung lượng; còn số tệp / thời gian thì giữ lại để hiện.
final class IdeWebLoadUnavailable extends IdeWebLoadStatsState {
  const IdeWebLoadUnavailable({this.files, this.pageMs, this.totalMs});

  final int? files;
  final int? pageMs;
  final int? totalMs;
}

/// Số liệu lần tải IDE gần nhất. Chỉ trong bộ nhớ, không lưu, không gửi đi.
class IdeWebLoadStatsNotifier extends Notifier<IdeWebLoadStatsState> {
  @override
  IdeWebLoadStatsState build() => const IdeWebLoadNone();

  /// Lượt mở mới bắt đầu.
  void begin() => state = const IdeWebLoadMeasuring();

  /// Lượt mở hỏng / bị bỏ trước khi đo: không để treo "đang đo".
  void abandon() {
    if (state is IdeWebLoadMeasuring) state = const IdeWebLoadNone();
  }

  /// Đăng xuất / đổi tài khoản: người sau không thấy số liệu của người trước.
  void clear() => state = const IdeWebLoadNone();

  void finish(IdeWebLoadReading? reading, {required int totalMs}) {
    if (reading == null) {
      state = IdeWebLoadUnavailable(totalMs: totalMs);
    } else if (!reading.sizeKnown) {
      state = IdeWebLoadUnavailable(
        files: reading.files,
        pageMs: reading.pageMs,
        totalMs: totalMs,
      );
    } else {
      state = IdeWebLoadReady(
        IdeWebLoadStats(reading: reading, totalMs: totalMs),
      );
    }
  }
}

final ideWebLoadStatsProvider =
    NotifierProvider<IdeWebLoadStatsNotifier, IdeWebLoadStatsState>(
      IdeWebLoadStatsNotifier.new,
    );

/// Đợi trang `complete` (tối đa ~10 giây), thêm [settle], rồi chạy đoạn đo một
/// lần. Trả `null` khi hỏng hoặc [cancelled]; không ném lỗi.
Future<({IdeWebLoadReading? reading, bool aborted})> measureIdeWebLoad(
  IdeWebView view, {
  required bool Function() cancelled,
  Duration settle = const Duration(milliseconds: 1500),
  Duration poll = const Duration(milliseconds: 500),
  Future<void> Function(Duration)? wait,
}) async {
  final pause = wait ?? Future<void>.delayed;
  const aborted = (reading: null, aborted: true);
  try {
    var complete = false;
    for (var i = 0; i < 20 && !complete; i++) {
      if (cancelled()) return aborted;
      final state = await view.runJavaScriptReturningResult(
        'document.readyState',
      );
      complete = state.toString().contains('complete');
      if (!complete) await pause(poll);
    }
    await pause(settle);
    if (cancelled()) return aborted;
    final raw = await view.runJavaScriptReturningResult(ideWebLoadStatsScript);
    if (cancelled()) return aborted;
    return (reading: parseIdeWebLoadReading(raw), aborted: false);
  } on Object {
    return (reading: null, aborted: cancelled());
  }
}
