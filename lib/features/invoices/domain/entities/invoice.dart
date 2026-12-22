/// Dữ liệu Sổ hoá đơn. Trạng thái và nhóm giữ dạng chuỗi: máy chủ mới hơn có
/// thể thêm mã mới, app vẫn hiện được bằng chữ máy chủ gửi.
library;

/// Quyền của người đang xem, theo `GET /invoices/options`.
final class InvoiceAccess {
  const InvoiceAccess({
    this.use = false,
    this.viewAll = false,
    this.manage = false,
  });

  final bool use;
  final bool viewAll;
  final bool manage;

  bool get any => use || viewAll || manage;
}

final class InvoiceCompany {
  const InvoiceCompany({
    required this.id,
    required this.name,
    this.shortName = '',
    this.taxId = '',
    this.address = '',
    this.phone = '',
    this.buyerName = '',
    this.active = true,
    this.isMain = false,
  });

  final String id;
  final String name;
  final String shortName;
  final String taxId;
  final String address;
  final String phone;
  final String buyerName;
  final bool active;

  /// Hệ thống kế toán giữ sổ cho công ty này.
  final bool isMain;

  String get label => shortName.trim().isEmpty ? name : shortName;
}

final class InvoicePerson {
  const InvoicePerson({required this.id, this.displayName = ''});

  final String id;
  final String displayName;
}

final class InvoiceOption {
  const InvoiceOption({required this.value, required this.label});

  final String value;
  final String label;
}

final class InvoiceOptions {
  const InvoiceOptions({
    this.access = const InvoiceAccess(),
    this.companies = const [],
    this.myCompanyId = '',
    this.senders = const [],
    this.digitalProviders = const [],
    this.currencies = const [],
    this.botEmail = '',
  });

  final InvoiceAccess access;
  final List<InvoiceCompany> companies;
  final String myCompanyId;
  final List<InvoicePerson> senders;
  final List<InvoiceOption> digitalProviders;
  final List<String> currencies;

  /// Địa chỉ nhận thư hoá đơn; rỗng khi máy chủ chưa khai.
  final String botEmail;
}

/// Một dòng trong sổ.
final class InvoiceItem {
  const InvoiceItem({
    required this.id,
    this.code = '',
    this.status = '',
    this.statusLabel = '',
    this.group = '',
    this.source = '',
    this.kind = '',
    this.title = '',
    this.serial = '',
    this.number = '',
    this.issueDate = '',
    this.total,
    this.currency = '',
    this.companyName = '',
    this.senderName = '',
    this.mailFrom = '',
    this.note = '',
    this.attention = '',
    this.message = '',
    this.portalMatched = false,
    this.createdAt,
  });

  final String id;
  final String code;
  final String status;
  final String statusLabel;
  final String group;
  final String source;
  final String kind;
  final String title;
  final String serial;
  final String number;

  /// `yyyy-mm-dd`.
  final String issueDate;
  final num? total;
  final String currency;
  final String companyName;
  final String senderName;

  /// Tên người gửi thư, chỉ có khi thư chưa thuộc về ai.
  final String mailFrom;
  final String note;

  /// Điều kế toán cần xem dù hoá đơn đã xong.
  final String attention;

  /// Đang vướng gì.
  final String message;
  final bool portalMatched;
  final DateTime? createdAt;

  bool get isWorking => group == 'working';

  /// Đang vướng, hoặc đã xong nhưng cần xem lại.
  bool get isStuck => group == 'person' || attention.isNotEmpty;
}

final class InvoicePage {
  const InvoicePage({required this.items, this.nextCursor});

  final List<InvoiceItem> items;
  final String? nextCursor;
}

final class InvoiceGroupCount {
  const InvoiceGroupCount(this.group, this.label, this.count);

  final String group;
  final String label;
  final int count;
}

final class InvoiceSummary {
  const InvoiceSummary({
    this.total = 0,
    this.attention = 0,
    this.needAccountant = 0,
    this.groups = const [],
  });

  final int total;
  final int attention;
  final int needAccountant;
  final List<InvoiceGroupCount> groups;

  /// Số trên ô Sổ hoá đơn của người quản lý.
  int get waitingForAccountant => needAccountant + attention;
}

final class InvoiceParty {
  const InvoiceParty({this.name = '', this.taxId = ''});

  final String name;
  final String taxId;

  bool get isEmpty => name.isEmpty && taxId.isEmpty;
}

final class InvoiceLine {
  const InvoiceLine({
    this.description = '',
    this.unit = '',
    this.quantity,
    this.unitPrice,
    this.amount,
    this.taxRate = '',
  });

  final String description;
  final String unit;
  final num? quantity;
  final num? unitPrice;
  final num? amount;
  final String taxRate;
}

/// Số liệu đọc được trên hoá đơn (đã gồm ô người sửa).
final class InvoiceFigures {
  const InvoiceFigures({
    this.source = '',
    this.number = '',
    this.serial = '',
    this.issueDate = '',
    this.seller = const InvoiceParty(),
    this.buyer = const InvoiceParty(),
    this.currency = '',
    this.subtotal,
    this.tax,
    this.fees,
    this.total,
    this.items = const [],
  });

  /// `xml` là bản gốc, không sửa được; `ocr` máy đọc.
  final String source;
  final String number;
  final String serial;
  final String issueDate;
  final InvoiceParty seller;
  final InvoiceParty buyer;
  final String currency;
  final num? subtotal;
  final num? tax;
  final num? fees;
  final num? total;
  final List<InvoiceLine> items;

  bool get fromXml => source == 'xml';
}

/// Số liệu biên lai phần mềm nước ngoài.
final class InvoiceDigital {
  const InvoiceDigital({
    this.provider = '',
    this.folderMonth = '',
    this.invoiceDate = '',
    this.amount = '',
    this.currency = '',
    this.invoiceNumber = '',
    this.billingPeriod = '',
  });

  final String provider;
  final String folderMonth;
  final String invoiceDate;
  final String amount;
  final String currency;
  final String invoiceNumber;
  final String billingPeriod;
}

final class InvoiceProblem {
  const InvoiceProblem({
    required this.code,
    this.fields = const [],
    this.message = '',
    this.confirmable = false,
  });

  final String code;
  final List<String> fields;
  final String message;
  final bool confirmable;

  /// Nội dung chỗ lệch đổi thì ô đã tích không còn giá trị.
  String get identity => '$code|$message';
}

final class InvoiceStep {
  const InvoiceStep({
    this.attempt = 1,
    this.state = '',
    this.message = '',
    this.url = '',
    this.fileId = '',
    this.actor = '',
    this.createdAt,
  });

  final int attempt;
  final String state;
  final String message;
  final String url;
  final String fileId;
  final String actor;
  final DateTime? createdAt;
}

final class InvoiceFile {
  const InvoiceFile({
    required this.id,
    this.kind = '',
    this.name = '',
    this.mimeType = '',
    this.size = 0,
    this.available = false,
  });

  final String id;
  final String kind;
  final String name;
  final String mimeType;
  final int size;
  final bool available;

  /// Ảnh chụp trang bot đang mở (không phải tệp hoá đơn).
  bool get isPageShot => kind == 'screenshot' || kind == 'captcha';

  bool get isImage => mimeType.startsWith('image/');
}

/// Câu bot đang chờ trả lời trong phòng chat của người gửi. Người khác không
/// nhận được [channelId] / [messageId].
final class InvoiceQuestion {
  const InvoiceQuestion({this.channelId = '', this.messageId = ''});

  final String channelId;
  final String messageId;
}

final class InvoiceRef {
  const InvoiceRef(this.id, this.code);

  final String id;
  final String code;
}

/// Thư mang hoá đơn tới.
final class InvoiceMail {
  const InvoiceMail({
    this.from = '',
    this.fromName = '',
    this.subject = '',
    this.receivedAt,
    this.verified = false,
    this.sibling,
  });

  final String from;
  final String fromName;
  final String subject;
  final DateTime? receivedAt;

  /// Máy chủ thư đã xác nhận đúng địa chỉ gửi.
  final bool verified;

  /// Yêu cầu đã nhận một hoá đơn khác trong cùng thư.
  final InvoiceRef? sibling;
}

/// Yêu cầu đang chờ hoá đơn mà thư này ghép vào được.
final class InvoiceWaiting {
  const InvoiceWaiting({
    required this.id,
    this.code = '',
    this.title = '',
    this.note = '',
    this.senderName = '',
    this.createdAt,
    this.suggested = false,
  });

  final String id;
  final String code;
  final String title;
  final String note;
  final String senderName;
  final DateTime? createdAt;

  /// Bot thấy hợp.
  final bool suggested;
}

final class InvoiceDetail {
  const InvoiceDetail({
    required this.item,
    this.version = 0,
    this.invoice,
    this.corrected = const [],
    this.portalStatusLabel = '',
    this.digital,
    this.problems = const [],
    this.duplicateOf,
    this.parent,
    this.steps = const [],
    this.files = const [],
    this.question,
    this.mail,
    this.waiting = const [],
    this.actions = const {},
    this.companyId = '',
    this.channelId = '',
    this.cardMessageId = '',
  });

  final InvoiceItem item;
  final int version;
  final InvoiceFigures? invoice;
  final List<String> corrected;
  final String portalStatusLabel;
  final InvoiceDigital? digital;
  final List<InvoiceProblem> problems;
  final InvoiceRef? duplicateOf;
  final InvoiceRef? parent;
  final List<InvoiceStep> steps;
  final List<InvoiceFile> files;
  final InvoiceQuestion? question;
  final InvoiceMail? mail;

  /// Các yêu cầu ghép được, cái bot thấy hợp đứng trước; rỗng khi không được
  /// ghép.
  final List<InvoiceWaiting> waiting;

  /// Việc người này được làm lúc này; chỉ hiện nút có trong đây.
  final Set<String> actions;
  final String companyId;
  final String channelId;
  final String cardMessageId;

  /// Kế toán có việc làm được ngay trên hoá đơn này.
  bool get canResolve =>
      waiting.isNotEmpty ||
      const ['accept', 'digital', 'keep', 'seen'].any(actions.contains);
}

/// Bộ lọc đang chọn trên danh sách.
final class InvoiceFilter {
  const InvoiceFilter({
    this.search = '',
    this.group = '',
    this.month = '',
    this.companyId = '',
    this.senderId = '',
    this.mine = false,
    this.attention = false,
  });

  final String search;
  final String group;

  /// `yyyy-mm`.
  final String month;
  final String companyId;
  final String senderId;
  final bool mine;
  final bool attention;

  /// Số bộ lọc phụ đang bật (trong tấm "Bộ lọc").
  int get extraCount => [
    month.isNotEmpty,
    companyId.isNotEmpty,
    senderId.isNotEmpty,
    mine,
  ].where((on) => on).length;

  bool get isActive =>
      search.trim().isNotEmpty ||
      group.isNotEmpty ||
      attention ||
      extraCount > 0;

  /// Tham số chung của danh sách, số đếm và tải gộp.
  Map<String, Object> toQuery({bool forSummary = false}) => {
    if (search.trim().isNotEmpty) 'q': search.trim(),
    if (!forSummary && group.isNotEmpty) 'group': group,
    if (!forSummary && attention) 'attention': '1',
    if (month.isNotEmpty) 'month': month,
    if (companyId.isNotEmpty) 'company_id': companyId,
    if (senderId.isNotEmpty) 'user_id': senderId,
    if (mine) 'scope': 'mine',
  };

  InvoiceFilter copyWith({
    String? search,
    String? group,
    String? month,
    String? companyId,
    String? senderId,
    bool? mine,
    bool? attention,
  }) => InvoiceFilter(
    search: search ?? this.search,
    group: group ?? this.group,
    month: month ?? this.month,
    companyId: companyId ?? this.companyId,
    senderId: senderId ?? this.senderId,
    mine: mine ?? this.mine,
    attention: attention ?? this.attention,
  );

  @override
  bool operator ==(Object other) =>
      other is InvoiceFilter &&
      other.search == search &&
      other.group == group &&
      other.month == month &&
      other.companyId == companyId &&
      other.senderId == senderId &&
      other.mine == mine &&
      other.attention == attention;

  @override
  int get hashCode =>
      Object.hash(search, group, month, companyId, senderId, mine, attention);
}

/// Quyết định của kế toán, luôn kèm bản đang thấy.
final class InvoiceDecision {
  const InvoiceDecision({
    required this.action,
    required this.version,
    this.corrections = const {},
    this.confirm = const [],
    this.digital,
    this.companyId = '',
    this.targetId = '',
  });

  final String action;
  final int version;
  final Map<String, String> corrections;
  final List<String> confirm;
  final InvoiceDigital? digital;
  final String companyId;

  /// Yêu cầu nhận hoá đơn trong thư (`attach`).
  final String targetId;
}

final class InvoiceSite {
  const InvoiceSite({
    required this.id,
    this.host = '',
    this.title = '',
    this.confirmedBy = '',
    this.uses = 0,
    this.lastUsedAt,
  });

  final String id;
  final String host;
  final String title;
  final String confirmedBy;
  final int uses;
  final DateTime? lastUsedAt;
}

/// Tệp ZIP tải gộp.
final class InvoiceDownload {
  const InvoiceDownload(this.name, this.bytes);

  final String name;
  final List<int> bytes;
}
