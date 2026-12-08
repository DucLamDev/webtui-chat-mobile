import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lần vào IDE dùng trang nào.
enum IdeWebEntryKind {
  /// Trang đang giữ từ lần trước: hiện ngay, không đăng nhập lại.
  reused,

  /// Mở trang mới khi người dùng vào IDE.
  fresh,

  /// Trang mở sẵn trước khi người dùng vào (lúc quét Face ID / trên Wi-Fi).
  prewarmed,
}

/// Vì sao trang IDE trước bị đóng, khiến lần vào sau phải mở trang mới.
enum IdeWebCloseReason {
  /// Chưa có trang nào kể từ lúc mở app.
  firstInApp,

  /// Đã ghi cho một lần mở trước; không có lần đóng nào mới.
  unknown,

  /// Hệ điều hành tắt tiến trình trang hoặc WebView hỏng.
  pageGone,

  /// Cổng của máy chủ chat báo phiên vào IDE đã hết.
  gateExpired,

  /// Máy chủ / cấu hình tắt IDE hoặc rút quyền.
  accessLost,

  /// Phiên chat hết / mất token đăng nhập.
  signedOut,

  /// Đăng xuất, đổi tài khoản, đăng nhập lại IDE.
  cleanup,

  /// Người dùng đóng màn khi trang chưa sẵn sàng.
  userClosed,

  /// Lỗi khác (mạng, máy chủ, WebView).
  failed,

  /// Màn bị huỷ mà không giữ trang.
  disposed,

  /// Trang tải sẵn mà không ai vào nên tự đóng.
  prewarmIdle,

  /// Trang tải sẵn lúc bấm vào IDE, rồi người dùng huỷ Face ID / không vào.
  entryCancelled,

  /// Mở lượt mới đè lên trang cũ (bấm Thử lại, nâng quyền).
  reopened,
}

/// Một lần vào IDE. Chỉ số và loại, không đường dẫn hay nội dung trang.
final class IdeWebEntryRecord {
  const IdeWebEntryRecord({
    required this.id,
    required this.at,
    required this.kind,
    required this.previousClose,
    this.launchMs,
    this.viewMs,
    this.shownMs,
    this.waitMs,
    this.network,
    this.cached,
  });

  final int id;
  final DateTime at;
  final IdeWebEntryKind kind;
  final IdeWebCloseReason previousClose;

  /// Tính từ lúc bắt đầu mở trang: API mở IDE trả về.
  final int? launchMs;

  /// Tính từ lúc bắt đầu mở trang: WebView đã nhận địa chỉ và bắt đầu tải.
  final int? viewMs;

  /// Tính từ lúc bắt đầu mở trang: trang IDE hiện ra.
  final int? shownMs;

  /// Từ lúc màn IDE hiện ra (đã qua Face ID) tới lúc trang hiện: phần người
  /// dùng thật sự phải chờ. 0 = trang đã sẵn.
  final int? waitMs;

  /// Số tệp tải qua mạng / lấy từ bộ nhớ đệm.
  final int? network;
  final int? cached;

  IdeWebEntryRecord copyWith({
    int? launchMs,
    int? viewMs,
    int? shownMs,
    int? waitMs,
    int? network,
    int? cached,
  }) => IdeWebEntryRecord(
    id: id,
    at: at,
    kind: kind,
    previousClose: previousClose,
    launchMs: launchMs ?? this.launchMs,
    viewMs: viewMs ?? this.viewMs,
    shownMs: shownMs ?? this.shownMs,
    waitMs: waitMs ?? this.waitMs,
    network: network ?? this.network,
    cached: cached ?? this.cached,
  );
}

/// Các lần vào IDE gần nhất (mới nhất trước), để tìm vì sao vào chậm. Chỉ giữ
/// trong bộ nhớ: tắt app là mất; đăng xuất / đổi tài khoản thì xoá.
class IdeWebEntryLogNotifier extends Notifier<List<IdeWebEntryRecord>> {
  static const maxRecords = 20;

  IdeWebCloseReason _lastClose = IdeWebCloseReason.firstInApp;
  int _nextId = 0;

  @override
  List<IdeWebEntryRecord> build() => const [];

  /// Trang đang mở vừa bị đóng vì [reason].
  void noteClosed(IdeWebCloseReason reason) {
    _lastClose = reason;
    if (reason == IdeWebCloseReason.cleanup && state.isNotEmpty) {
      state = const [];
    }
  }

  /// Số cho một lần vào sắp ghi. Không đổi state: gọi được ở bất cứ đâu.
  int newId() => _nextId++;

  /// Ghi lần vào [id] ([newId]); các mốc sau cập nhật bằng [update].
  void add(int id, IdeWebEntryKind kind, {DateTime? at, int? waitMs}) {
    final record = IdeWebEntryRecord(
      id: id,
      at: at ?? DateTime.now(),
      kind: kind,
      previousClose: kind == IdeWebEntryKind.reused
          ? IdeWebCloseReason.unknown
          : _lastClose,
      waitMs: waitMs,
    );
    if (kind != IdeWebEntryKind.reused) _lastClose = IdeWebCloseReason.unknown;
    state = [record, ...state.take(maxRecords - 1)];
  }

  /// Đăng xuất / đổi tài khoản: xoá hết, lần sau ghi "đăng xuất / đổi tài
  /// khoản" làm lý do.
  void clear() {
    _lastClose = IdeWebCloseReason.cleanup;
    if (state.isNotEmpty) state = const [];
  }

  /// Bỏ lần [id] khỏi nhật ký: trang tải sẵn mà người dùng không vào thì
  /// không phải một lần vào.
  void remove(int id) {
    if (state.any((r) => r.id == id)) {
      state = [...state.where((r) => r.id != id)];
    }
  }

  void update(int id, IdeWebEntryRecord Function(IdeWebEntryRecord) change) {
    final i = state.indexWhere((r) => r.id == id);
    if (i < 0) return;
    state = [...state]..[i] = change(state[i]);
  }
}

final ideWebEntryLogProvider =
    NotifierProvider<IdeWebEntryLogNotifier, List<IdeWebEntryRecord>>(
      IdeWebEntryLogNotifier.new,
    );

/// Bật đo lần tải / ghi các lần vào IDE. Test màn IDE tắt để không có hẹn giờ
/// đo treo lại sau khi test xong.
final ideWebLoadStatsEnabledProvider = Provider<bool>((_) => true);
