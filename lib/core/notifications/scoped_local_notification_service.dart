import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/notifications/domain/entities/mobile_notification.dart';
import '../../l10n/app_strings.dart';

const _messageChannelId = 'webtui_messages';
String get _messageChannelName => tr('Tin nhắn', 'Messages');
String get _messageChannelDescription => tr(
  'Tin nhắn mới và cập nhật cuộc trò chuyện',
  'New messages and conversation updates',
);
const _notificationIcon = 'ic_stat_webtui_chat';
const _quickReplyActionId = 'webtui_quick_reply';
const _approveActionId = 'webtui_approval_approve';
const _rejectActionId = 'webtui_approval_reject';
const _approvalRequestedType = 'approval_requested';
const _pendingApprovalActionsStorageKey = 'pending_approval_actions_v1';
const _approvalChannelId = 'webtui_approvals';
String get _approvalChannelName => tr('Phê duyệt', 'Approvals');
String get _approvalChannelDescription => tr(
  'Yêu cầu phê duyệt và kết quả duyệt nhanh',
  'Approval requests and quick approval results',
);
const _pendingQuickReplyStorageKey = 'pending_notification_quick_replies_v1';

@pragma('vm:entry-point')
void webTuiNotificationBackgroundResponse(NotificationResponse response) {
  unawaited(ScopedLocalNotificationService.handleBackgroundResponse(response));
}

/// A data-only push that is safe to render after the caller has validated the
/// persisted active instance binding.
final class ScopedLocalNotification {
  const ScopedLocalNotification._({
    required this.id,
    required this.tag,
    required this.title,
    required this.body,
    required this.encodedRoutingPayload,
    required this.canQuickReply,
    this.approvalId,
  });

  factory ScopedLocalNotification.fromData(Map<String, Object?> data) {
    final routingData = scopedNotificationRoutingData(data);
    if (routingData == null) {
      throw const FormatException('Notification routing payload is invalid.');
    }
    final instanceId = routingData['instance_id']!;
    final eventId = routingData['event_id']!;
    final digest = sha256.convert(utf8.encode('$instanceId|$eventId'));
    final rawId =
        (digest.bytes[0] << 24) |
        (digest.bytes[1] << 16) |
        (digest.bytes[2] << 8) |
        digest.bytes[3];
    final id = rawId & 0x7fffffff;
    final title = _cleanDisplayText(
      data['title'],
      maxLength: 160,
      fallback: 'WebTUI Chat',
    );
    final body = _cleanDisplayText(
      data['body'],
      maxLength: 512,
      fallback: tr('Bạn có thông báo mới', 'You have a new notification'),
    );
    return ScopedLocalNotification._(
      id: id == 0 ? 1 : id,
      tag: 'webtui-${digest.toString().substring(0, 32)}',
      title: title,
      body: body,
      encodedRoutingPayload: jsonEncode(<String, Object?>{
        'schema': 1,
        'data': routingData,
      }),
      // Thông báo họp mở chi tiết cuộc họp, không trả lời nhanh vào nhóm.
      canQuickReply:
          routingData['channel_id']?.trim().isNotEmpty == true &&
          routingData['meeting_id'] == null,
      approvalId: routingData['type'] == _approvalRequestedType
          ? routingData['approval_id']
          : null,
    );
  }

  final int id;
  final String tag;
  final String title;
  final String body;

  /// Contains only instance/workspace/navigation identifiers. Message previews
  /// are never duplicated into the notification tap payload.
  final String encodedRoutingPayload;
  final bool canQuickReply;

  /// Có giá trị khi là push `approval_requested`: thông báo kèm nút Duyệt /
  /// Từ chối.
  final String? approvalId;
}

/// Quyết định bấm từ nút trên thông báo (Duyệt / Từ chối).
final class ScopedNotificationApprovalAction {
  const ScopedNotificationApprovalAction({
    required this.workspaceId,
    required this.approvalId,
    required this.approve,
    this.instanceId,
    this.decidedAt,
  });

  /// Lúc bấm nút (UTC); dùng để không gửi quyết định đã quá cũ.
  final DateTime? decidedAt;

  /// Máy chủ (instance) phát thông báo; quyết định chỉ gửi khi app đang dùng
  /// đúng máy chủ này.
  final String? instanceId;
  final String workspaceId;
  final String approvalId;

  /// `true` = Duyệt, `false` = Từ chối.
  final bool approve;
}

final class ScopedNotificationQuickReply {
  const ScopedNotificationQuickReply({
    required this.workspaceId,
    required this.channelId,
    required this.body,
    this.messageId,
  });

  final String workspaceId;
  final String channelId;
  final String body;
  final String? messageId;
}

/// Liên kết `webtui://ide/...` của IDE native cũ (đã gỡ): không hiện, không mở.
bool _looksLikeIdeLink(String? value) {
  final uri = value == null ? null : Uri.tryParse(value.trim());
  return uri != null &&
      uri.scheme.toLowerCase() == 'webtui' &&
      uri.host == 'ide';
}

/// Returns a canonical, allowlisted routing payload, or null for calls and
/// malformed/non-navigable notifications.
Map<String, String>? scopedNotificationRoutingData(Map<String, Object?> data) {
  final instanceId = _normalizedUuid(data['instance_id']);
  final workspaceId = _boundedValue(data['workspace_id'], 128);
  final eventType = _boundedValue(data['event_type'], 64)?.toLowerCase();
  final targetType = _boundedValue(data['target_type'], 64)?.toLowerCase();
  final eventId = _firstBoundedValue(data, const [
    'event_id',
    'notification_id',
    'message_id',
    'approval_id',
    'announcement_id',
    'tag',
  ], 256);
  if (instanceId == null ||
      workspaceId == null ||
      eventId == null ||
      targetType == 'call' ||
      eventType?.startsWith('call_') == true) {
    return null;
  }

  final target = NotificationTarget.fromPayload(
    workspaceId: workspaceId,
    data: data,
  );
  final ideLink = _looksLikeIdeLink(target.deepLink);
  if (!target.isBoundToInstance(instanceId) ||
      ideLink ||
      (!target.canOpenConversation &&
          target.deepLink == null &&
          !target.isApprovalRequest &&
          !target.isAnnouncement &&
          !target.isInboxConversation)) {
    return null;
  }

  final meetingId = target.isMeeting
      ? _boundedValue(target.meetingId, 256)
      : null;
  return <String, String>{
    'instance_id': instanceId,
    'workspace_id': workspaceId,
    'event_id': eventId,
    'event_type': ?eventType,
    'target_type': ?targetType,
    'notification_id': ?_boundedValue(data['notification_id'], 256),
    'channel_id': ?_boundedValue(target.channelId, 256),
    'message_id': ?_boundedValue(target.messageId, 256),
    'deep_link': ?_boundedValue(target.deepLink, 1024),
    if (target.isInboxConversation) ...{
      'type': 'inbox_conversation',
      'conversation_id': target.inboxConversationId!.trim(),
    },
    if (target.isAnnouncement) ...{
      'type': announcementNotificationType,
      'announcement_id': target.announcementId!.trim(),
    },
    if (target.isApprovalRequest) ...{
      'type': _approvalRequestedType,
      'approval_id': target.approvalId!.trim(),
    },
    if (meetingId != null) ...{
      'type': target.notificationType!.trim().toLowerCase(),
      'meeting_id': meetingId,
    },
  };
}

Map<String, Object?>? decodeScopedNotificationRoutingPayload(String? encoded) {
  final value = encoded?.trim() ?? '';
  if (value.isEmpty || value.length > 4096) return null;
  try {
    final decoded = jsonDecode(value);
    if (decoded is! Map || decoded['schema'] != 1 || decoded['data'] is! Map) {
      return null;
    }
    final rawData = Map<String, Object?>.from(
      (decoded['data'] as Map).map(
        (key, value) => MapEntry(key.toString(), value),
      ),
    );
    final canonical = scopedNotificationRoutingData(rawData);
    if (canonical == null) return null;
    return canonical.cast<String, Object?>();
  } on Object {
    return null;
  }
}

final class ScopedLocalNotificationService {
  ScopedLocalNotificationService._();

  static final instance = ScopedLocalNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<Map<String, Object?>> _tapController =
      StreamController<Map<String, Object?>>.broadcast();
  final StreamController<ScopedNotificationQuickReply> _quickReplyController =
      StreamController<ScopedNotificationQuickReply>.broadcast();
  final StreamController<ScopedNotificationApprovalAction>
  _approvalActionController =
      StreamController<ScopedNotificationApprovalAction>.broadcast();
  final List<ScopedNotificationApprovalAction> _pendingApprovalActions = [];
  final List<Map<String, Object?>> _pendingTaps = [];
  final List<ScopedNotificationQuickReply> _pendingQuickReplies = [];
  Future<void>? _initialization;

  Stream<Map<String, Object?>> get taps {
    return Stream.multi((controller) {
      for (final payload in _pendingTaps) {
        controller.add(payload);
      }
      _pendingTaps.clear();
      final subscription = _tapController.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
  }

  Stream<ScopedNotificationQuickReply> get quickReplies {
    return Stream.multi((controller) {
      for (final reply in _pendingQuickReplies) {
        controller.add(reply);
      }
      _pendingQuickReplies.clear();
      final subscription = _quickReplyController.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
  }

  /// Nút Duyệt / Từ chối bấm trên thông báo. Quyết định bấm lúc app đóng được
  /// lưu và phát lại khi có người nghe.
  Stream<ScopedNotificationApprovalAction> get approvalActions {
    return Stream.multi((controller) {
      for (final action in _pendingApprovalActions) {
        controller.add(action);
      }
      _pendingApprovalActions.clear();
      final subscription = _approvalActionController.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
  }

  Future<List<ScopedNotificationApprovalAction>>
  drainBackgroundApprovalActions() {
    if (!Platform.isAndroid) return Future.value(const []);
    return drainStoredApprovalActions();
  }

  /// Báo kết quả duyệt nhanh (thành công hoặc lỗi 403 / 409) bằng thông báo,
  /// vì lúc bấm nút app có thể không mở.
  Future<void> showApprovalResult({
    required String approvalId,
    required String title,
    required String body,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await initialize(inspectLaunchDetails: false);
      await _plugin.show(
        id: approvalResultNotificationId(approvalId),
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _approvalChannelId,
            _approvalChannelName,
            channelDescription: _approvalChannelDescription,
            icon: _notificationIcon,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            visibility: NotificationVisibility.private,
          ),
        ),
      );
    } on Object {
      // Không báo được thì thôi: màn chi tiết vẫn cho xem lại trạng thái.
    }
  }

  Future<List<ScopedNotificationQuickReply>> drainBackgroundQuickReplies() {
    if (!Platform.isAndroid) {
      return Future.value(const []);
    }
    return _drainStoredQuickReplies();
  }

  Future<void> initialize({bool inspectLaunchDetails = true}) {
    if (!Platform.isAndroid) return Future.value();
    return _initialization ??=
        _initialize(inspectLaunchDetails: inspectLaunchDetails).catchError((_) {
          _initialization = null;
        });
  }

  Future<void> _initialize({required bool inspectLaunchDetails}) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_notificationIcon),
      ),
      onDidReceiveNotificationResponse: _handleResponse,
      onDidReceiveBackgroundNotificationResponse:
          webTuiNotificationBackgroundResponse,
    );
    if (!inspectLaunchDetails) return;
    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true) {
      final response = launchDetails?.notificationResponse;
      if (response != null) {
        _handleResponse(response);
      }
    }
  }

  Future<bool> showData(
    Map<String, Object?> data, {
    required Future<bool> Function() isStillCurrent,
  }) async {
    if (!Platform.isAndroid) return false;
    final notification = ScopedLocalNotification.fromData(data);
    await initialize(inspectLaunchDetails: false);
    // Initialization and NotificationManager IPC can each cross a server
    // switch. Revalidate before display and cancel the exact notification if
    // the binding changes while Android is accepting it.
    return showScopedNotificationIfCurrent(
      isStillCurrent: isStillCurrent,
      show: () => _plugin.show(
        id: notification.id,
        title: notification.title,
        body: notification.body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _messageChannelId,
            _messageChannelName,
            channelDescription: _messageChannelDescription,
            icon: _notificationIcon,
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
            visibility: NotificationVisibility.private,
            fullScreenIntent: false,
            tag: notification.tag,
            actions: notification.approvalId != null
                ? [
                    AndroidNotificationAction(
                      _approveActionId,
                      tr('Duyệt', 'Approve'),
                      showsUserInterface: false,
                      cancelNotification: true,
                    ),
                    AndroidNotificationAction(
                      _rejectActionId,
                      tr('Từ chối', 'Reject'),
                      showsUserInterface: false,
                      cancelNotification: true,
                    ),
                  ]
                : notification.canQuickReply
                ? [
                    AndroidNotificationAction(
                      _quickReplyActionId,
                      tr('Trả lời', 'Reply'),
                      inputs: [
                        AndroidNotificationActionInput(
                          label: tr('Nhập trả lời...', 'Type a reply...'),
                        ),
                      ],
                      semanticAction: SemanticAction.reply,
                      showsUserInterface: false,
                      allowGeneratedReplies: true,
                      cancelNotification: true,
                    ),
                  ]
                : null,
          ),
        ),
        payload: notification.encodedRoutingPayload,
      ),
      cancel: () => _plugin.cancel(id: notification.id, tag: notification.tag),
    );
  }

  /// Removes only ordinary message notifications. CallKit uses separate
  /// native channels and must survive a chat-server switch/logout long enough
  /// to complete its own terminal lifecycle.
  Future<void> clearMessageNotifications({bool clearPendingTaps = true}) async {
    if (clearPendingTaps) {
      _pendingTaps.clear();
      _pendingQuickReplies.clear();
    }
    if (!Platform.isAndroid) return;
    try {
      await initialize(inspectLaunchDetails: false);
      final active = await _plugin.getActiveNotifications();
      for (final target in messageNotificationCancelTargets(active)) {
        await _plugin.cancel(id: target.id, tag: target.tag);
      }
    } on Object {
      // Session invalidation must still complete when an OEM notification
      // service is temporarily unavailable. Tap routing remains fail-closed.
    }
  }

  void _handleResponse(NotificationResponse response) {
    final approval = approvalActionFromResponse(
      response.actionId,
      response.payload,
    );
    if (approval != null) {
      _recordApprovalAction(approval);
      return;
    }
    if (response.actionId == _quickReplyActionId) {
      _recordQuickReply(response.payload, response.input);
      return;
    }
    _recordTap(response.payload);
  }

  static Future<void> handleBackgroundResponse(
    NotificationResponse response,
  ) async {
    final approval = approvalActionFromResponse(
      response.actionId,
      response.payload,
    );
    if (approval != null) {
      await storePendingApprovalAction(approval);
      return;
    }
    if (response.actionId != _quickReplyActionId) {
      return;
    }
    final reply = _quickReplyFromResponse(response.payload, response.input);
    if (reply == null) {
      return;
    }
    await _storeQuickReply(reply);
  }

  void _recordTap(String? encoded) {
    final data = decodeScopedNotificationRoutingPayload(encoded);
    if (data == null) return;
    if (_tapController.hasListener) {
      _tapController.add(data);
      return;
    }
    if (_pendingTaps.length >= 16) {
      _pendingTaps.removeAt(0);
    }
    _pendingTaps.add(data);
  }

  void _recordApprovalAction(ScopedNotificationApprovalAction action) {
    if (_approvalActionController.hasListener) {
      _approvalActionController.add(action);
      return;
    }
    if (_pendingApprovalActions.length >= 16) {
      _pendingApprovalActions.removeAt(0);
    }
    _pendingApprovalActions.add(action);
  }

  void _recordQuickReply(String? encoded, String? input) {
    final reply = _quickReplyFromResponse(encoded, input);
    if (reply == null) {
      return;
    }
    if (_quickReplyController.hasListener) {
      _quickReplyController.add(reply);
      return;
    }
    if (_pendingQuickReplies.length >= 16) {
      _pendingQuickReplies.removeAt(0);
    }
    _pendingQuickReplies.add(reply);
  }
}

/// Đọc nút Duyệt / Từ chối từ phản hồi thông báo; `null` nếu không phải nút
/// phê duyệt hoặc payload không hợp lệ.
@visibleForTesting
ScopedNotificationApprovalAction? approvalActionFromResponse(
  String? actionId,
  String? encodedPayload,
) {
  if (actionId != _approveActionId && actionId != _rejectActionId) return null;
  final data = decodeScopedNotificationRoutingPayload(encodedPayload);
  if (data == null || data['type'] != _approvalRequestedType) return null;
  final workspaceId = data['workspace_id']?.toString().trim() ?? '';
  final approvalId = data['approval_id']?.toString().trim() ?? '';
  if (workspaceId.isEmpty || approvalId.isEmpty) return null;
  return ScopedNotificationApprovalAction(
    instanceId: data['instance_id']?.toString().trim(),
    workspaceId: workspaceId,
    approvalId: approvalId,
    approve: actionId == _approveActionId,
    decidedAt: DateTime.now().toUtc(),
  );
}

/// Mã thông báo kết quả duyệt nhanh: ổn định theo yêu cầu để lần sau thay
/// thông báo cũ.
@visibleForTesting
int approvalResultNotificationId(String approvalId) {
  final digest = sha256.convert(utf8.encode('approval-result|$approvalId'));
  final id =
      ((digest.bytes[0] << 24) |
          (digest.bytes[1] << 16) |
          (digest.bytes[2] << 8) |
          digest.bytes[3]) &
      0x7fffffff;
  return id == 0 ? 1 : id;
}

/// Lưu quyết định bấm lúc app không chạy (isolate nền) để lần mở / quay lại
/// app gửi lên máy chủ. Giữ tối đa 16 quyết định mới nhất.
@visibleForTesting
Future<void> storePendingApprovalAction(
  ScopedNotificationApprovalAction action,
) async {
  try {
    const storage = FlutterSecureStorage();
    final records = await _readStoredApprovalRecords(storage);
    records.add(_approvalActionToJson(action));
    while (records.length > 16) {
      records.removeAt(0);
    }
    await storage.write(
      key: _pendingApprovalActionsStorageKey,
      value: jsonEncode(records),
    );
  } on Object {
    // Callback nền không được làm sập isolate.
  }
}

/// Lấy rồi xoá các quyết định đã lưu; dữ liệu hỏng trả danh sách rỗng.
@visibleForTesting
Future<List<ScopedNotificationApprovalAction>>
drainStoredApprovalActions() async {
  try {
    const storage = FlutterSecureStorage();
    final records = await _readStoredApprovalRecords(storage);
    await storage.delete(key: _pendingApprovalActionsStorageKey);
    return records
        .map(_approvalActionFromJson)
        .whereType<ScopedNotificationApprovalAction>()
        .toList(growable: false);
  } on Object {
    return const [];
  }
}

Future<List<Map<String, Object?>>> _readStoredApprovalRecords(
  FlutterSecureStorage storage,
) async {
  final raw = await storage.read(key: _pendingApprovalActionsStorageKey);
  if (raw == null || raw.trim().isEmpty) return [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map(
          (item) => <String, Object?>{
            for (final entry in item.entries) entry.key.toString(): entry.value,
          },
        )
        .toList();
  } on FormatException {
    return [];
  }
}

Map<String, Object?> _approvalActionToJson(
  ScopedNotificationApprovalAction action,
) => <String, Object?>{
  'instance_id': ?action.instanceId,
  'workspace_id': action.workspaceId,
  'approval_id': action.approvalId,
  'approve': action.approve,
  'decided_at': ?action.decidedAt?.toUtc().toIso8601String(),
};

ScopedNotificationApprovalAction? _approvalActionFromJson(
  Map<String, Object?> json,
) {
  final workspaceId = json['workspace_id']?.toString().trim() ?? '';
  final approvalId = json['approval_id']?.toString().trim() ?? '';
  if (workspaceId.isEmpty || approvalId.isEmpty || json['approve'] is! bool) {
    return null;
  }
  final instanceId = json['instance_id']?.toString().trim();
  return ScopedNotificationApprovalAction(
    instanceId: instanceId == null || instanceId.isEmpty ? null : instanceId,
    workspaceId: workspaceId,
    approvalId: approvalId,
    approve: json['approve'] as bool,
    decidedAt: DateTime.tryParse(json['decided_at']?.toString() ?? '')?.toUtc(),
  );
}

ScopedNotificationQuickReply? _quickReplyFromResponse(
  String? encoded,
  String? input,
) {
  final data = decodeScopedNotificationRoutingPayload(encoded);
  final body = input?.trim();
  final workspaceId = data?['workspace_id']?.toString().trim();
  final channelId = data?['channel_id']?.toString().trim();
  if (body == null ||
      body.isEmpty ||
      data == null ||
      workspaceId == null ||
      workspaceId.isEmpty ||
      channelId == null ||
      channelId.isEmpty) {
    return null;
  }
  final messageId = data['message_id']?.toString().trim();
  return ScopedNotificationQuickReply(
    workspaceId: workspaceId,
    channelId: channelId,
    body: body,
    messageId: messageId?.isEmpty == true ? null : messageId,
  );
}

Future<void> _storeQuickReply(ScopedNotificationQuickReply reply) async {
  try {
    const storage = FlutterSecureStorage();
    final records = await _readStoredQuickReplyRecords(storage);
    records.add(_quickReplyToJson(reply));
    while (records.length > 16) {
      records.removeAt(0);
    }
    await storage.write(
      key: _pendingQuickReplyStorageKey,
      value: jsonEncode(records),
    );
  } on Object {
    // Notification callbacks must not crash the background isolate.
  }
}

Future<List<ScopedNotificationQuickReply>> _drainStoredQuickReplies() async {
  try {
    const storage = FlutterSecureStorage();
    final records = await _readStoredQuickReplyRecords(storage);
    await storage.delete(key: _pendingQuickReplyStorageKey);
    return records
        .map(_quickReplyFromJson)
        .whereType<ScopedNotificationQuickReply>()
        .toList(growable: false);
  } on Object {
    return const [];
  }
}

Future<List<Map<String, Object?>>> _readStoredQuickReplyRecords(
  FlutterSecureStorage storage,
) async {
  final raw = await storage.read(key: _pendingQuickReplyStorageKey);
  if (raw == null || raw.trim().isEmpty) {
    return [];
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      return [];
    }
    return decoded
        .whereType<Map>()
        .map(
          (item) => <String, Object?>{
            for (final entry in item.entries) entry.key.toString(): entry.value,
          },
        )
        .toList();
  } on FormatException {
    return [];
  }
}

Map<String, Object?> _quickReplyToJson(ScopedNotificationQuickReply reply) {
  return <String, Object?>{
    'workspace_id': reply.workspaceId,
    'channel_id': reply.channelId,
    'body': reply.body,
    if (reply.messageId != null) 'message_id': reply.messageId,
  };
}

ScopedNotificationQuickReply? _quickReplyFromJson(Map<String, Object?> json) {
  final workspaceId = json['workspace_id']?.toString().trim();
  final channelId = json['channel_id']?.toString().trim();
  final body = json['body']?.toString().trim();
  if (workspaceId == null ||
      workspaceId.isEmpty ||
      channelId == null ||
      channelId.isEmpty ||
      body == null ||
      body.isEmpty) {
    return null;
  }
  final messageId = json['message_id']?.toString().trim();
  return ScopedNotificationQuickReply(
    workspaceId: workspaceId,
    channelId: channelId,
    body: body,
    messageId: messageId?.isEmpty == true ? null : messageId,
  );
}

/// Performs the last display boundary as a small transaction. The post-show
/// check closes the final TOCTOU window where a switch invalidates the session
/// after the precheck but before Android records the notification.
Future<bool> showScopedNotificationIfCurrent({
  required Future<bool> Function() isStillCurrent,
  required Future<void> Function() show,
  required Future<void> Function() cancel,
}) async {
  if (!await isStillCurrent()) return false;
  await show();
  if (await isStillCurrent()) return true;
  await cancel();
  return false;
}

List<({int id, String? tag})> messageNotificationCancelTargets(
  Iterable<ActiveNotification> active,
) {
  return active
      .where(
        (notification) =>
            notification.channelId == _messageChannelId &&
            notification.id != null,
      )
      .map((notification) => (id: notification.id!, tag: notification.tag))
      .toList(growable: false);
}

String _cleanDisplayText(
  Object? value, {
  required int maxLength,
  required String fallback,
}) {
  final normalized = value
      ?.toString()
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final selected = normalized?.isNotEmpty == true ? normalized! : fallback;
  return selected.length <= maxLength
      ? selected
      : selected.substring(0, maxLength);
}

String? _boundedValue(Object? value, int maxLength) {
  final normalized = value?.toString().trim();
  if (normalized == null ||
      normalized.isEmpty ||
      normalized.length > maxLength ||
      normalized.contains(RegExp(r'[\u0000-\u001f\u007f]'))) {
    return null;
  }
  return normalized;
}

String? _firstBoundedValue(
  Map<String, Object?> data,
  List<String> keys,
  int maxLength,
) {
  for (final key in keys) {
    final value = _boundedValue(data[key], maxLength);
    if (value != null) return value;
  }
  return null;
}

String? _normalizedUuid(Object? value) {
  final normalized = value?.toString().trim().toLowerCase() ?? '';
  return _uuidPattern.hasMatch(normalized) ? normalized : null;
}

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
