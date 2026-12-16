import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/conversations/domain/entities/call_device_routing.dart';
import '../../features/meetings/domain/meeting_models.dart'
    show groupCallRingTitle;
import '../../features/notifications/domain/entities/mobile_notification.dart';
import '../../l10n/app_strings.dart';
import '../diagnostics/client_error_background.dart';
import '../security/instance_scope.dart';
import '../security/scoped_device_id.dart';
import '../security/secure_key_value_store.dart';
import '../security/server_account_registry.dart';

enum NativeIncomingCallActionType { accept, decline, ended, timeout }

/// Người dùng bấm Tắt tiếng / Bật tiếng trên giao diện cuộc gọi gốc (CallKit
/// trên iPhone). [callId] là mã cuộc gọi gốc (thường trùng mã cuộc gọi máy
/// chủ, iOS có thể trả chữ hoa).
final class NativeCallMuteChange {
  const NativeCallMuteChange({required this.callId, required this.muted});

  final String callId;
  final bool muted;

  /// Sự kiện có thuộc cuộc gọi [callId] không (không phân biệt hoa thường).
  bool matches(String callId) =>
      this.callId.trim().toLowerCase() == callId.trim().toLowerCase();
}

final class NativeIncomingCallAction {
  const NativeIncomingCallAction({
    required this.actionId,
    required this.type,
    required this.target,
    this.serverBaseUrl,
  });

  static NativeIncomingCallAction? tryFromPendingPayload(
    Map<String, Object?> payload,
  ) {
    final event = payload['event']?.toString().trim();
    final type = switch (event) {
      CallEventConstants.actionCallAccept =>
        NativeIncomingCallActionType.accept,
      CallEventConstants.actionCallDecline =>
        NativeIncomingCallActionType.decline,
      CallEventConstants.actionCallEnded => NativeIncomingCallActionType.ended,
      CallEventConstants.actionCallTimeout =>
        NativeIncomingCallActionType.timeout,
      _ => null,
    };
    final callId = payload['call_id']?.toString().trim() ?? '';
    final workspaceId = payload['workspace_id']?.toString().trim() ?? '';
    final instanceId = _normalizedInstanceId(payload['instance_id']);
    final serverBaseUrl = _validatedCallServerBaseUrl(
      instanceId: instanceId,
      value: payload['server_base_url'],
    );
    if (type == null ||
        callId.isEmpty ||
        workspaceId.isEmpty ||
        instanceId == null ||
        serverBaseUrl == null) {
      return null;
    }
    final target = NotificationTarget.fromPayload(
      workspaceId: workspaceId,
      channelId: payload['channel_id']?.toString(),
      data: <String, Object?>{
        ...payload,
        'call_id': callId,
        'workspace_id': workspaceId,
        'instance_id': instanceId,
        'target_type': payload['target_type'] ?? 'call',
        'event_type': payload['event_type'] ?? 'call_invite',
        'status': payload['status'] ?? 'ringing',
        'app_name': payload['organization_name'],
      },
    );
    final expectedActionId = actionIdFor(type, callId, instanceId: instanceId);
    final persistedId = payload['action_id']?.toString().trim() ?? '';
    if (persistedId.isNotEmpty && persistedId != expectedActionId) {
      return null;
    }
    return NativeIncomingCallAction(
      actionId: expectedActionId,
      type: type,
      target: target,
      serverBaseUrl: serverBaseUrl,
    );
  }

  static String actionIdFor(
    NativeIncomingCallActionType type,
    String callId, {
    required String instanceId,
  }) {
    final normalizedCallId = callId.trim();
    final normalizedInstanceId = _normalizedInstanceId(instanceId);
    if (normalizedCallId.isEmpty) {
      throw ArgumentError.value(callId, 'callId', 'must not be empty');
    }
    if (normalizedInstanceId == null) {
      throw ArgumentError.value(instanceId, 'instanceId', 'must be a UUID');
    }
    final event = switch (type) {
      NativeIncomingCallActionType.accept =>
        CallEventConstants.actionCallAccept,
      NativeIncomingCallActionType.decline =>
        CallEventConstants.actionCallDecline,
      NativeIncomingCallActionType.ended => CallEventConstants.actionCallEnded,
      NativeIncomingCallActionType.timeout =>
        CallEventConstants.actionCallTimeout,
    };
    return '$event:$normalizedInstanceId:$normalizedCallId';
  }

  final String actionId;
  final NativeIncomingCallActionType type;
  final NotificationTarget target;
  final String? serverBaseUrl;
}

final class NativeIncomingCallService {
  NativeIncomingCallService._();

  static final _actions =
      StreamController<NativeIncomingCallAction>.broadcast();
  static final _voipTokens = StreamController<String>.broadcast();
  static final _ringing = StreamController<NotificationTarget>.broadcast();
  static final _muteChanges =
      StreamController<NativeCallMuteChange>.broadcast();
  static final _pendingActions = <String, NativeIncomingCallAction>{};
  static final _retryAttempts = <String, int>{};
  static final _retryTimers = <String, Timer>{};
  static final _targetsByCallId = <String, NotificationTarget>{};
  static final _invalidatedInstanceIds = <String>{};

  /// Cuộc gọi app tự tắt chuông vì máy chủ báo đã kết thúc / đã nhận ở máy
  /// khác. Hành động decline / ended / timeout mà plugin phát lại sau đó chỉ là
  /// tiếng vọng của lệnh tắt, không được gửi reject / hangup lên máy chủ.
  static final _remotelyEndedCallIds = <String>{};
  static const _remotelyEndedCallIdLimit = 64;
  static StreamSubscription<CallEvent?>? _subscription;
  static bool _permissionsRequested = false;
  static bool _pendingRestoreStarted = false;
  static bool _acceptedRestoreStarted = false;
  static bool _backgroundHandlerRegistered = false;

  static Stream<NativeIncomingCallAction> get actions {
    ensureStarted();
    return Stream.multi((controller) {
      for (final action in _pendingActions.values) {
        controller.add(action);
      }
      final subscription = _actions.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
  }

  static Stream<String> get voipTokens {
    ensureStarted();
    return _voipTokens.stream;
  }

  /// Giao diện gốc (CallKit / màn cuộc gọi đến của Android) vừa bắt đầu đổ
  /// chuông. Dùng để chuẩn bị TRONG LÚC đổ chuông (nối lại realtime) để bấm
  /// Nghe là vào cuộc gọi ngay. Chỉ là gợi ý, không phải hành động của người
  /// dùng: không gửi gì lên máy chủ thay họ.
  static Stream<NotificationTarget> get ringing {
    ensureStarted();
    return _ringing.stream;
  }

  /// Bấm Tắt tiếng / Bật tiếng trên giao diện cuộc gọi gốc (CallKit). Màn gọi
  /// nghe luồng này để bật / tắt track micro cho khớp.
  static Stream<NativeCallMuteChange> get muteChanges {
    ensureStarted();
    return _muteChanges.stream;
  }

  /// Sự kiện tắt tiếng của plugin (`ACTION_CALL_TOGGLE_MUTE`); `null` với sự
  /// kiện khác hoặc thiếu mã cuộc gọi.
  static NativeCallMuteChange? muteChangeFromCallkitEvent(CallEvent? event) {
    if (event is! CallEventActionCallToggleMute) return null;
    final callId = event.id.trim();
    if (callId.isEmpty) return null;
    return NativeCallMuteChange(callId: callId, muted: event.isMuted);
  }

  /// Đồng bộ nút Tắt tiếng của giao diện gốc với nút Mic trong app. Chỉ gọi
  /// khi cuộc gọi gốc [callId] đang có trên máy (plugin iOS tìm theo mã, mã
  /// lạ thì bỏ qua); lỗi plugin bỏ qua, track micro vẫn đã được tắt / bật.
  static Future<void> setNativeMuted(
    String callId, {
    required bool muted,
  }) async {
    final normalizedCallId = callId.trim();
    if (normalizedCallId.isEmpty || !Platform.isIOS) return;
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final call in calls) {
        if (nativeCallMatches(call.toJson(), normalizedCallId)) {
          await FlutterCallkitIncoming.muteCall(call.id, isMuted: muted);
          return;
        }
      }
    } on Object {
      // Không có cuộc gọi gốc / plugin không hỗ trợ: bỏ qua.
    }
  }

  /// Cuộc gọi đang đổ chuông trong sự kiện `ACTION_CALL_INCOMING`; `null` với
  /// sự kiện khác hoặc thiếu mã cuộc gọi / workspace.
  static NotificationTarget? ringingTargetFromCallkitEvent(CallEvent? event) {
    if (event is! CallEventActionCallIncoming) return null;
    final target = _targetFromCallkitBody(event.callKitParams.toJson());
    if (target == null ||
        target.callId?.trim().isNotEmpty != true ||
        target.workspaceId.trim().isEmpty) {
      return null;
    }
    return target;
  }

  static Future<String?> readVoipPushToken() async {
    if (!Platform.isIOS) return null;
    ensureStarted();
    try {
      final token = (await FlutterCallkitIncoming.getDevicePushTokenVoIP())
          .toString()
          .trim();
      return token.isEmpty ? null : token;
    } on Object {
      return null;
    }
  }

  static void ensureStarted() {
    _subscription ??= FlutterCallkitIncoming.onEvent.listen(
      _handleCallkitEvent,
      onError: (_) {},
    );
    if (Platform.isAndroid && !_pendingRestoreStarted) {
      _pendingRestoreStarted = true;
      unawaited(_restorePendingActions());
    }
    if (Platform.isIOS && !_acceptedRestoreStarted) {
      _acceptedRestoreStarted = true;
      unawaited(_restoreAcceptedCalls());
    }
  }

  /// iPhone: plugin CallKit bỏ sự kiện khi Dart chưa nghe (không lưu lại như
  /// Android). App đã tắt, push VoIP mở app, người dùng bấm Nghe trước khi Dart
  /// kịp nghe thì sự kiện Nghe mất, nhưng cuộc gọi gốc vẫn còn với cờ
  /// `isAccepted`. Dựng lại hành động Nghe từ đó; trùng với sự kiện thật thì
  /// [_emit] bỏ qua vì cùng mã hành động. Gọi sau khi đã đăng ký nghe sự kiện
  /// nên lần bấm Nghe nào cũng tới app theo ít nhất một trong hai đường.
  static Future<void> _restoreAcceptedCalls() async {
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final call in calls) {
        final action = acceptedActionFromActiveCall(call.toJson());
        if (action != null) _emit(action);
      }
    } on Object {
      // Không đọc được cuộc gọi gốc: còn đường sự kiện bình thường.
    }
  }

  /// Hành động Nghe cho cuộc gọi ĐẾN (JSON từ `activeCalls`) mà người dùng đã
  /// bấm Nghe trên CallKit (`isAccepted`). Chỉ dùng lúc tiến trình vừa mở, khi
  /// app chưa thể tự xử lý lần Nghe nào. `null` với cuộc gọi đi / chưa nghe /
  /// thiếu dữ liệu.
  static NativeIncomingCallAction? acceptedActionFromActiveCall(
    Map<String, dynamic> body,
  ) {
    final raw = _stringObjectMap(body);
    if (raw['isAccepted'] != true) return null;
    final extra = _stringObjectMap(raw['extra']);
    final eventType = _firstStringValue(
      extra['event_type'],
      raw['event_type'],
    )?.toLowerCase();
    if (eventType != 'call_invite' && eventType != 'group_call_invite') {
      return null;
    }
    final callId = raw['id']?.toString().trim() ?? '';
    if (callId.isEmpty) return null;
    return _actionFromCallkitBody(
      NativeIncomingCallActionType.accept,
      body,
      callId,
    );
  }

  static Future<void> registerBackgroundActionHandler() async {
    if (!Platform.isAndroid || _backgroundHandlerRegistered) return;
    await FlutterCallkitIncoming.onBackgroundMessage(
      webTuiCallkitBackgroundHandler,
    );
    _backgroundHandlerRegistered = true;
  }

  /// Acknowledge only after the authenticated backend action has succeeded (or
  /// a fresh read proves the call is already terminal). Until then it remains
  /// replayable across widget, engine, and process restarts.
  static Future<void> acknowledge(NativeIncomingCallAction action) async {
    _pendingActions.remove(action.actionId);
    _retryAttempts.remove(action.actionId);
    _retryTimers.remove(action.actionId)?.cancel();
    if (!Platform.isAndroid) return;
    try {
      await FlutterCallkitIncoming.ackPendingCallAction(action.actionId);
    } on Object {
      // Native persistence intentionally remains; the next process start will
      // replay it if the acknowledgement could not cross the platform channel.
    }
  }

  /// Ends only native calls that carry the invalidated instance identity and
  /// retires that instance's durable actions. Binding is cleared before this
  /// runs, so terminal callbacks cannot be routed into a new server session.
  static Future<void> terminateCallsForSessionInvalidation(
    InstanceScope? instanceScope,
  ) async {
    final instanceId = instanceScope?.instanceId;
    if (instanceId == null) return;
    _invalidatedInstanceIds.add(instanceId);

    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final call in calls) {
        final target = _targetFromCallkitBody(call.toJson());
        if (target?.isBoundToInstance(instanceId) == true) {
          await FlutterCallkitIncoming.endCall(call.id);
        }
      }
    } on Object {
      // Continue with durable action cleanup if native UI was already gone.
    }

    final retiredActions = <NativeIncomingCallAction>[];
    try {
      final payloads = await FlutterCallkitIncoming.getPendingCallActions();
      for (final payload in payloads) {
        final action = NativeIncomingCallAction.tryFromPendingPayload(payload);
        if (action?.target.isBoundToInstance(instanceId) == true) {
          retiredActions.add(action!);
        }
      }
    } on Object {
      // In-memory actions are still retired below. Native entries remain
      // fail-closed because the active binding was invalidated first.
    }

    retiredActions.addAll(
      _pendingActions.values.where(
        (action) => action.target.isBoundToInstance(instanceId),
      ),
    );
    for (final action in {
      for (final action in retiredActions) action.actionId: action,
    }.values) {
      await acknowledge(action);
    }
    _targetsByCallId.removeWhere(
      (_, target) => target.isBoundToInstance(instanceId),
    );
  }

  /// Giao diện gốc đã bấm nghe [callId] nhưng app chưa xử lý xong (hành động
  /// còn chờ / đang thử lại): app không được hiện thêm hộp "Cuộc gọi đến".
  static bool hasPendingAccept(String callId) {
    final id = callId.trim();
    if (id.isEmpty) return false;
    return _pendingActions.values.any(
      (action) =>
          action.type == NativeIncomingCallActionType.accept &&
          action.target.callId?.trim() == id,
    );
  }

  static void retryLater(NativeIncomingCallAction action) {
    if (!_pendingActions.containsKey(action.actionId) ||
        _retryTimers.containsKey(action.actionId)) {
      return;
    }
    const delays = <Duration>[
      Duration(seconds: 2),
      Duration(seconds: 8),
      Duration(seconds: 20),
      Duration(seconds: 45),
    ];
    final attempt = _retryAttempts[action.actionId] ?? 0;
    if (attempt >= delays.length) return;
    _retryAttempts[action.actionId] = attempt + 1;
    _retryTimers[action.actionId] = Timer(delays[attempt], () {
      _retryTimers.remove(action.actionId);
      final pending = _pendingActions[action.actionId];
      if (pending != null && _actions.hasListener) {
        _actions.add(pending);
      }
    });
  }

  static Future<void> _restorePendingActions() async {
    try {
      final payloads = await FlutterCallkitIncoming.getPendingCallActions();
      for (final payload in payloads) {
        final action = NativeIncomingCallAction.tryFromPendingPayload(payload);
        if (action == null) continue;
        final callId = action.target.callId?.trim();
        if (callId != null && callId.isNotEmpty) {
          _targetsByCallId[callId] = action.target;
        }
        _emit(action);
      }
    } on Object {
      // The queue remains native and will be retried on the next process start.
    }
  }

  static Future<void> prepareDevicePermissions() async {
    if (_permissionsRequested || !Platform.isAndroid) {
      return;
    }
    _permissionsRequested = true;
    try {
      await FlutterCallkitIncoming.requestNotificationPermission({
        'title': tr('Cho phép thông báo cuộc gọi', 'Allow call notifications'),
        'rationaleMessagePermission': tr(
          'Ứng dụng cần quyền thông báo để hiển thị cuộc gọi đến.',
          'The app needs notification permission to show incoming calls.',
        ),
        'postNotificationMessageRequired': tr(
          'Hãy bật thông báo để nhận cuộc gọi đến khi ứng dụng ở nền.',
          'Turn on notifications to receive incoming calls while the app is in the background.',
        ),
      });
      final canUseFullScreenIntent =
          await FlutterCallkitIncoming.canUseFullScreenIntent();
      if (canUseFullScreenIntent != true) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } on Object {
      // Permission helpers are best-effort because older Android versions may
      // not expose the full-screen intent settings activity.
    }
  }

  static Future<void> syncRemoteMessagePayload({
    required String fallbackWorkspaceId,
    required Map<String, Object?> data,
  }) async {
    final target = NotificationTarget.fromPayload(
      workspaceId: fallbackWorkspaceId,
      data: data,
    );
    if (await targetMatchesPersistedActiveInstance(target) != true) {
      return;
    }
    if (target.isIncomingCall || target.isGroupCallInvite) {
      await showIncomingCall(target);
      return;
    }
    if (target.isGroupCallCancel) {
      // Chỉ tắt chuông còn đang đổ: không đụng cuộc gọi nhóm máy này đã nhận.
      await endCallIfActive(
        target.callId!,
        remoteEnded: true,
        incomingOnly: true,
      );
      return;
    }
    if (target.isCallAnsweredElsewhere) {
      final localDeviceId = await readLocalCallDeviceId();
      if (isTerminalCallTarget(target, localDeviceId: localDeviceId)) {
        await endCallIfActive(
          target.callId!,
          remoteEnded: true,
          incomingOnly: true,
        );
      }
      return;
    }
    if (isTerminalCallTarget(target)) {
      await endCall(target.callId!, remoteEnded: true);
    }
  }

  /// Chỉ tắt khi [callId] đang thật sự có trên giao diện gốc. Plugin tắt theo
  /// cuộc gọi đang lưu (iOS PushKit) và dừng dịch vụ cuộc gọi Android dù mã
  /// không khớp, nên không được gọi `endCall` cho cuộc gọi không có ở máy này.
  ///
  /// [incomingOnly]: chỉ tắt cuộc gọi ĐẾN còn đang đổ chuông (không đụng cuộc
  /// gọi đi hoặc cuộc gọi máy này đã nhận).
  static Future<bool> endCallIfActive(
    String callId, {
    bool remoteEnded = false,
    bool incomingOnly = false,
  }) async {
    final normalizedCallId = callId.trim();
    if (normalizedCallId.isEmpty) return false;
    // Chỉ ghi nhớ "đã tắt theo máy chủ" khi thật sự tắt (trong endCall): cuộc
    // gọi đi / đã nhận không bị bỏ qua hành động kết thúc sau này.
    final List<CallKitParams> calls;
    try {
      calls = await FlutterCallkitIncoming.activeCalls();
    } on Object {
      if (incomingOnly) return false;
      await endCall(normalizedCallId, remoteEnded: remoteEnded);
      return true;
    }
    final matching = calls.where(
      (call) => nativeCallMatches(
        call.toJson(),
        normalizedCallId,
        incomingOnly: incomingOnly,
      ),
    );
    if (matching.isEmpty) return false;
    await endCall(normalizedCallId, remoteEnded: remoteEnded);
    return true;
  }

  /// Cuộc gọi gốc (JSON từ `activeCalls`) có phải [callId] không; với
  /// [incomingOnly] chỉ nhận cuộc gọi đến chưa được nhận trên máy này.
  static bool nativeCallMatches(
    Map<String, dynamic> body,
    String callId, {
    bool incomingOnly = false,
  }) {
    final expected = callId.trim().toLowerCase();
    if (expected.isEmpty) return false;
    final raw = _stringObjectMap(body);
    final extra = _stringObjectMap(raw['extra']);
    final ids = {
      raw['id']?.toString().trim().toLowerCase(),
      extra['call_id']?.toString().trim().toLowerCase(),
    };
    if (!ids.contains(expected)) return false;
    if (!incomingOnly) return true;
    final eventType = _firstStringValue(
      extra['event_type'],
      raw['event_type'],
    )?.toLowerCase();
    final accepted =
        raw['isAccepted'] == true ||
        raw['accepted'] == true ||
        extra['status']?.toString().trim().toLowerCase() == 'accepted';
    return (eventType == 'call_invite' || eventType == 'group_call_invite') &&
        !accepted;
  }

  /// Mã thiết bị của instance đang hoạt động, đọc thẳng từ secure storage để
  /// dùng được cả trong isolate nền (push khi app đã tắt).
  static Future<String?> readLocalCallDeviceId() async {
    try {
      const storage = FlutterSecureKeyValueStore(FlutterSecureStorage());
      final scopeId = await storage.read(SecureStoreKey.activeInstanceScopeId);
      if (scopeId == null || scopeId.trim().isEmpty) return null;
      return readScopedDeviceId(storage, instanceStorageId: scopeId.trim());
    } on Object {
      return null;
    }
  }

  static Future<void> showIncomingCall(NotificationTarget target) async {
    final callId = target.callId?.trim();
    if (callId == null ||
        callId.isEmpty ||
        !(target.isIncomingCall || target.isGroupCallInvite) ||
        await targetMatchesPersistedActiveInstance(target) != true) {
      return;
    }

    final normalizedMode = _normalizedCallMode(target.callMode);
    final instanceId = _normalizedInstanceId(target.instanceId);
    if (instanceId == null) return;
    _invalidatedInstanceIds.remove(instanceId);
    final isVideo = normalizedMode == 'video';
    final isGroup = target.isGroupCallInvite;
    final callerName = _callerName(target);
    final activeServerBaseUrl = await _readActiveServerBaseUrl();
    final extra = <String, dynamic>{
      'call_id': callId,
      'workspace_id': target.workspaceId,
      'channel_id': target.channelId ?? '',
      'mode': normalizedMode,
      'status': 'ringing',
      'target_type': 'call',
      'event_type': isGroup ? 'group_call_invite' : 'call_invite',
      // Tên người gọi gốc; dòng "đang gọi nhóm" chỉ ghép khi hiển thị.
      'caller_name': target.callerName?.trim() ?? callerName,
      if (isGroup) ...{
        'group_call_id': callId,
        'meeting_id': target.meetingId ?? '',
        'channel_name': target.channelName ?? '',
      },
      'instance_id': target.instanceId,
      'server_base_url': ?activeServerBaseUrl,
      if (target.organizationName != null) 'app_name': target.organizationName,
      if (target.organizationLogoUrl != null)
        'logo_url': target.organizationLogoUrl,
      if (target.deepLink != null) 'deep_link': target.deepLink,
    };
    _targetsByCallId[callId] = target;

    final params = _callKitParams(
      callId: callId,
      callerName: callerName,
      appName: target.organizationName,
      isVideo: isVideo,
      extra: extra,
      includeMissedCallNotification: true,
    );
    await FlutterCallkitIncoming.showCallkitIncoming(params);
  }

  /// Starts the native outgoing-call lifecycle only after WebRTC's visible
  /// runtime permission flow has returned a usable media stream.
  ///
  /// The vendored Android plugin verifies visibility and permissions again,
  /// starts a phoneCall-only FGS, then promotes that same service to the
  /// microphone/camera type(s). iOS records the outgoing call through CallKit.
  static Future<void> startOutgoingCall({
    required InstanceScope instanceScope,
    required String callId,
    required String workspaceId,
    required String channelId,
    required String title,
    required bool isVideo,
  }) async {
    final normalizedCallId = callId.trim();
    final normalizedWorkspaceId = workspaceId.trim();
    final normalizedChannelId = channelId.trim();
    if (normalizedCallId.isEmpty) {
      throw ArgumentError.value(callId, 'callId', 'must not be empty');
    }
    if (normalizedWorkspaceId.isEmpty) {
      throw ArgumentError.value(
        workspaceId,
        'workspaceId',
        'must not be empty',
      );
    }
    final binding = await _readValidatedActiveCallBinding(
      expectedInstanceScope: instanceScope,
      expectedWorkspaceId: normalizedWorkspaceId,
    );
    if (binding == null) {
      throw StateError('Active call instance binding is unavailable.');
    }
    _invalidatedInstanceIds.remove(binding.instanceId);
    final callerName = title.trim().isEmpty
        ? tr('Cuộc gọi WebTUI Chat', 'WebTUI Chat call')
        : title.trim();
    final target = NotificationTarget(
      workspaceId: normalizedWorkspaceId,
      instanceId: binding.instanceId,
      channelId: normalizedChannelId,
      targetType: 'call',
      eventType: 'call_started',
      callId: normalizedCallId,
      callMode: isVideo ? 'video' : 'audio',
      callStatus: 'connecting',
      callerName: callerName,
    );
    _targetsByCallId[normalizedCallId] = target;
    try {
      await FlutterCallkitIncoming.startCall(
        _callKitParams(
          callId: normalizedCallId,
          callerName: callerName,
          isVideo: isVideo,
          extra: <String, dynamic>{
            'call_id': normalizedCallId,
            'workspace_id': normalizedWorkspaceId,
            'channel_id': normalizedChannelId,
            'mode': isVideo ? 'video' : 'audio',
            'status': 'connecting',
            'target_type': 'call',
            'event_type': 'call_started',
            'caller_name': callerName,
            'instance_id': binding.instanceId,
            'server_base_url': binding.serverBaseUrl,
          },
          includeMissedCallNotification: false,
        ),
      );
    } on Object {
      if (identical(_targetsByCallId[normalizedCallId], target)) {
        _targetsByCallId.remove(normalizedCallId);
      }
      rethrow;
    }
  }

  /// Promotes an accepted Android incoming call after getUserMedia succeeds.
  /// On iOS the CallKit audio-session lifecycle remains authoritative.
  static Future<void> activateMediaCapture({
    required InstanceScope instanceScope,
    required String callId,
    required String workspaceId,
    required String channelId,
    required String title,
    required bool isVideo,
  }) async {
    if (!Platform.isAndroid) return;
    final normalizedCallId = callId.trim();
    final normalizedWorkspaceId = workspaceId.trim();
    if (normalizedCallId.isEmpty) {
      throw ArgumentError.value(callId, 'callId', 'must not be empty');
    }
    final binding = await _readValidatedActiveCallBinding(
      expectedInstanceScope: instanceScope,
      expectedWorkspaceId: normalizedWorkspaceId,
    );
    if (binding == null) {
      throw StateError('Active call instance binding is unavailable.');
    }
    final target = _targetsByCallId[normalizedCallId];
    if (target != null && !target.isBoundToInstance(binding.instanceId)) {
      throw StateError('Call target no longer matches the active instance.');
    }
    final callerName = target == null ? title.trim() : _callerName(target);
    await FlutterCallkitIncoming.activateCallMedia(
      _callKitParams(
        callId: normalizedCallId,
        callerName: callerName.isEmpty
            ? tr('Cuộc gọi WebTUI Chat', 'WebTUI Chat call')
            : callerName,
        appName: target?.organizationName,
        isVideo: isVideo,
        extra: <String, dynamic>{
          'call_id': normalizedCallId,
          'workspace_id': normalizedWorkspaceId,
          'channel_id': channelId.trim(),
          'mode': isVideo ? 'video' : 'audio',
          'status': 'accepted',
          'target_type': 'call',
          'event_type': 'call_accepted',
          'caller_name': callerName,
          'instance_id': binding.instanceId,
          'server_base_url': binding.serverBaseUrl,
        },
        includeMissedCallNotification: false,
      ),
    );
  }

  /// Tắt giao diện cuộc gọi gốc của [callId].
  ///
  /// [remoteEnded] = máy chủ đã quyết định cuộc gọi kết thúc với máy này (đã
  /// nhận ở máy khác, người gọi huỷ, ...): hành động mà plugin phát lại do lệnh
  /// tắt này được xác nhận ngay, không gửi reject / hangup.
  static Future<void> endCall(String callId, {bool remoteEnded = false}) async {
    final normalizedCallId = callId.trim();
    if (normalizedCallId.isEmpty) {
      return;
    }
    if (remoteEnded) {
      _rememberRemotelyEnded(normalizedCallId);
    }
    try {
      await FlutterCallkitIncoming.endCall(normalizedCallId);
    } on Object {
      // The call may already be gone from native UI.
    }
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final call in calls) {
        if (call.id == normalizedCallId) {
          await FlutterCallkitIncoming.endCall(call.id);
          continue;
        }
        final target = _targetFromCallkitBody(call.toJson());
        if (target?.callId?.trim() == normalizedCallId) {
          await FlutterCallkitIncoming.endCall(call.id);
        }
      }
    } on Object {
      // Some platform/plugin versions do not expose active call metadata
      // consistently. The direct endCall above is still the primary path.
    } finally {
      _targetsByCallId.remove(normalizedCallId);
    }
  }

  static Future<void> markConnected(String callId) async {
    final normalizedCallId = callId.trim();
    if (normalizedCallId.isEmpty) {
      return;
    }
    try {
      await FlutterCallkitIncoming.setCallConnected(normalizedCallId);
    } on Object {
      // Android does not need a connected marker; iOS uses it for CallKit.
    }
  }

  static void _handleCallkitEvent(CallEvent? event) {
    final muteChange = muteChangeFromCallkitEvent(event);
    if (muteChange != null) {
      _muteChanges.add(muteChange);
      return;
    }
    final ringingTarget = ringingTargetFromCallkitEvent(event);
    if (ringingTarget != null) {
      _ringing.add(ringingTarget);
      return;
    }
    final action = actionFromCallkitEvent(event);
    if (action == null) return;
    final callId = action.target.callId?.trim();
    if (action.type != NativeIncomingCallActionType.accept &&
        callId != null &&
        callId.isNotEmpty) {
      _targetsByCallId.remove(callId);
    }
    if (isEchoOfRemoteEnd(action)) {
      unawaited(acknowledge(action));
      return;
    }
    _emit(action);
  }

  /// Hành động decline / ended / timeout sinh ra do app vừa tự tắt chuông theo
  /// lệnh của máy chủ (xem [endCall] với `remoteEnded`).
  static bool isEchoOfRemoteEnd(NativeIncomingCallAction action) {
    final callId = action.target.callId?.trim();
    return action.type != NativeIncomingCallActionType.accept &&
        callId != null &&
        _remotelyEndedCallIds.contains(callId);
  }

  static void _rememberRemotelyEnded(String callId) {
    _remotelyEndedCallIds
      ..remove(callId)
      ..add(callId);
    while (_remotelyEndedCallIds.length > _remotelyEndedCallIdLimit) {
      _remotelyEndedCallIds.remove(_remotelyEndedCallIds.first);
    }
  }

  static NativeIncomingCallAction? actionFromCallkitEvent(CallEvent? event) {
    if (event == null) {
      return null;
    }
    if (event is CallEventActionDidUpdateDevicePushTokenVoip) {
      unawaited(_publishCurrentVoipToken());
      return null;
    }

    final (actionType, body, fallbackCallId) = switch (event) {
      CallEventActionCallAccept(callKitParams: final params) => (
        NativeIncomingCallActionType.accept,
        params.toJson(),
        params.id,
      ),
      CallEventActionCallDecline(callKitParams: final params) => (
        NativeIncomingCallActionType.decline,
        params.toJson(),
        params.id,
      ),
      CallEventActionCallEnded(callKitParams: final params) => (
        NativeIncomingCallActionType.ended,
        params.toJson(),
        params.id,
      ),
      CallEventActionCallTimeout(callKitParams: final params) => (
        NativeIncomingCallActionType.timeout,
        params.toJson(),
        params.id,
      ),
      _ => (null, null, null),
    };
    if (actionType == null || fallbackCallId == null) {
      return null;
    }
    return _actionFromCallkitBody(actionType, body, fallbackCallId);
  }

  /// Dựng hành động từ dữ liệu cuộc gọi của plugin (sự kiện hoặc `activeCalls`);
  /// thiếu workspace / instance / máy chủ hợp lệ thì `null` (đóng an toàn).
  static NativeIncomingCallAction? _actionFromCallkitBody(
    NativeIncomingCallActionType actionType,
    Map<String, dynamic>? body,
    String fallbackCallId,
  ) {
    final target = _targetFromCallkitBody(body);
    final instanceId = _normalizedInstanceId(target?.instanceId);
    final raw = _stringObjectMap(body);
    final extra = _stringObjectMap(raw['extra']);
    final serverBaseUrl = _validatedCallServerBaseUrl(
      instanceId: instanceId,
      value: _firstStringValue(
        extra['server_base_url'],
        raw['server_base_url'],
      ),
    );
    if (target == null ||
        target.callId?.trim().isNotEmpty != true ||
        instanceId == null ||
        serverBaseUrl == null) {
      return null;
    }
    return NativeIncomingCallAction(
      actionId: NativeIncomingCallAction.actionIdFor(
        actionType,
        fallbackCallId,
        instanceId: instanceId,
      ),
      type: actionType,
      target: target,
      serverBaseUrl: serverBaseUrl,
    );
  }

  static Future<void> _publishCurrentVoipToken() async {
    final token = await readVoipPushToken();
    _voipTokens.add(token ?? '');
  }

  static void _emit(NativeIncomingCallAction action) {
    final instanceId = _normalizedInstanceId(action.target.instanceId);
    if (instanceId == null || _invalidatedInstanceIds.contains(instanceId)) {
      unawaited(acknowledge(action));
      return;
    }
    if (_pendingActions.containsKey(action.actionId)) return;
    _pendingActions[action.actionId] = action;
    if (_actions.hasListener) _actions.add(action);
  }

  static NotificationTarget? _targetFromCallkitBody(Object? body) {
    final raw = _stringObjectMap(body);
    if (raw.isEmpty) {
      return null;
    }
    final extra = _stringObjectMap(raw['extra']);
    final data = <String, Object?>{
      ...raw,
      ...extra,
      'call_id':
          _firstStringValue(extra['call_id'], raw['call_id'], raw['id']) ?? '',
      'workspace_id':
          _firstStringValue(extra['workspace_id'], raw['workspace_id']) ?? '',
      'channel_id':
          _firstStringValue(extra['channel_id'], raw['channel_id']) ?? '',
      'mode': _firstStringValue(extra['mode'], raw['mode']) ?? 'audio',
      'status': _firstStringValue(extra['status'], raw['status']) ?? 'ringing',
      'target_type':
          _firstStringValue(extra['target_type'], raw['target_type']) ?? 'call',
      'event_type':
          _firstStringValue(extra['event_type'], raw['event_type']) ??
          'call_invite',
      'caller_name':
          _firstStringValue(
            extra['caller_name'],
            raw['caller_name'],
            raw['nameCaller'],
          ) ??
          tr('Cuộc gọi đến', 'Incoming call'),
    };
    return NotificationTarget.fromPayload(
      workspaceId: data['workspace_id']?.toString() ?? '',
      data: data,
    );
  }

  static Map<String, Object?> _stringObjectMap(Object? value) {
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    return const {};
  }

  /// Push báo cuộc gọi đã xong với máy này: kết thúc / huỷ / từ chối, hoặc
  /// `call_answered_elsewhere` (trạng thái `accepted`) khi máy đã nhận KHÔNG
  /// phải máy này.
  static bool isTerminalCallTarget(
    NotificationTarget target, {
    String? localDeviceId,
  }) {
    final callId = target.callId?.trim();
    if (callId == null || callId.isEmpty) {
      return false;
    }
    if (target.isCallAnsweredElsewhere) {
      return !callAnsweredOnThisDevice(
        answeredDeviceId: target.answeredDeviceId,
        localDeviceId: localDeviceId,
      );
    }
    if (target.targetType != 'call') {
      return false;
    }
    final status = target.callStatus?.trim().toLowerCase();
    return target.eventType == 'call_ended' ||
        target.isGroupCallCancel ||
        status == 'rejected' ||
        status == 'cancelled' ||
        status == 'canceled' ||
        status == 'ended' ||
        status == 'missed';
  }

  static String _callerName(NotificationTarget target) {
    final callerName = target.callerName?.trim();
    if (target.isGroupCallInvite) {
      return groupCallRingTitle(callerName ?? '', target.channelName ?? '');
    }
    if (callerName != null && callerName.isNotEmpty) {
      return callerName;
    }
    return tr('Cuộc gọi đến', 'Incoming call');
  }

  static String _normalizedCallMode(String? value) {
    return value?.trim().toLowerCase() == 'video' ? 'video' : 'audio';
  }

  static CallKitParams _callKitParams({
    required String callId,
    required String callerName,
    required bool isVideo,
    required Map<String, dynamic> extra,
    required bool includeMissedCallNotification,
    String? appName,
  }) {
    final normalizedAppName = appName?.trim();
    return CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: normalizedAppName?.isNotEmpty == true
          ? normalizedAppName
          : 'WebTUI Chat',
      handle: isVideo
          ? tr('Cuộc gọi video', 'Video call')
          : tr('Cuộc gọi thoại', 'Voice call'),
      type: isVideo ? 1 : 0,
      duration: 30000,
      missedCallNotification: includeMissedCallNotification
          ? NotificationParams(
              showNotification: true,
              isShowCallback: false,
              subtitle: tr('Cuộc gọi nhỡ', 'Missed call'),
            )
          : const NotificationParams(showNotification: false),
      callingNotification: NotificationParams(
        showNotification: true,
        isShowCallback: false,
        subtitle: tr('Đang gọi...', 'Calling...'),
      ),
      extra: extra,
      android: AndroidParams(
        isCustomNotification: true,
        isCustomSmallExNotification: true,
        isShowCallID: false,
        isShowFullLockedScreen: true,
        isShowLogo: true,
        isImportant: true,
        // Chuông gốc Android (app chạy nền / màn khoá): cùng nhạc chuông trong
        // app, tệp android/app/src/main/res/raw/nhac_chuong_cuoc_goi_den.mp3.
        ringtonePath: 'nhac_chuong_cuoc_goi_den',
        backgroundColor: '#0EA5E9',
        actionColor: '#0068FF',
        textColor: '#FFFFFF',
        incomingCallNotificationChannelName: tr(
          'Cuộc gọi đến',
          'Incoming calls',
        ),
        missedCallNotificationChannelName: tr('Cuộc gọi nhỡ', 'Missed calls'),
        textAccept: tr('Chấp nhận', 'Accept'),
        textDecline: tr('Từ chối', 'Decline'),
      ),
      ios: IOSParams(
        handleType: 'generic',
        supportsVideo: isVideo,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        // voiceChat: bật khử vọng / tự cân âm cho cuộc gọi; để CallKit tự kích hoạt session rồi báo WebRTC
        // (AppDelegate.didActivateAudioSession), không kích hoạt sớm làm WebRTC mất tiếng.
        audioSessionMode: isVideo ? 'videoChat' : 'voiceChat',
        audioSessionActive: false,
        configureAudioSession: true,
        supportsDTMF: false,
        supportsHolding: false,
        supportsGrouping: false,
        supportsUngrouping: false,
        ringtonePath: 'system_ringtone_default',
      ),
    );
  }

  static String? _firstStringValue(
    Object? first,
    Object? second, [
    Object? third,
  ]) {
    for (final value in [first, second, third]) {
      final string = value?.toString().trim();
      if (string != null && string.isNotEmpty) {
        return string;
      }
    }
    return null;
  }

  static Future<String?> _readActiveServerBaseUrl() async {
    try {
      const storage = FlutterSecureStorage();
      final raw = await storage.read(key: SecureStoreKey.instanceBaseUrl.value);
      return validatedBackgroundCallHttpsOrigin(raw)?.toString();
    } on Object {
      return null;
    }
  }

  static Future<_ActiveCallInstanceBinding?> _readValidatedActiveCallBinding({
    required InstanceScope expectedInstanceScope,
    required String expectedWorkspaceId,
  }) async {
    final workspaceId = expectedWorkspaceId.trim();
    if (workspaceId.isEmpty) return null;
    try {
      const storage = FlutterSecureStorage();
      final values = await Future.wait<String?>([
        storage.read(key: SecureStoreKey.instanceBaseUrl.value),
        storage.read(key: SecureStoreKey.instanceId.value),
        storage.read(key: SecureStoreKey.activeInstanceScopeId.value),
        storage.read(key: SecureStoreKey.liveDiscoveryValidatedScopeId.value),
        storage.read(key: SecureStoreKey.sessionInstanceScopeId.value),
        storage.read(key: SecureStoreKey.activeWorkspaceId.value),
        storage.read(key: SecureStoreKey.activeWorkspaceInstanceScopeId.value),
        storage.read(key: SecureStoreKey.activeInstanceGeneration.value),
      ]);
      final origin = Uri.tryParse(values[0]?.trim() ?? '');
      if (origin == null) return null;
      final activeScope = InstanceScope(
        instanceId: values[1] ?? '',
        serverOrigin: origin,
      );
      final scopeId = activeScope.storageId;
      if (activeScope != expectedInstanceScope ||
          scopeId != values[2]?.trim() ||
          scopeId != values[3]?.trim() ||
          scopeId != values[4]?.trim() ||
          workspaceId != values[5]?.trim() ||
          scopeId != values[6]?.trim() ||
          values[7]?.trim().isEmpty != false) {
        return null;
      }
      return _ActiveCallInstanceBinding(
        instanceId: activeScope.instanceId,
        serverBaseUrl: activeScope.origin.toString(),
      );
    } on Object {
      return null;
    }
  }

  static Future<bool?> targetMatchesPersistedActiveInstance(
    NotificationTarget target,
  ) async {
    try {
      const storage = FlutterSecureStorage();
      final values = await Future.wait<String?>([
        storage.read(key: SecureStoreKey.instanceId.value),
        storage.read(key: SecureStoreKey.activeInstanceScopeId.value),
        storage.read(key: SecureStoreKey.liveDiscoveryValidatedScopeId.value),
        storage.read(key: SecureStoreKey.sessionInstanceScopeId.value),
        storage.read(key: SecureStoreKey.activeInstanceGeneration.value),
      ]);
      final activeInstanceId = values[0]?.trim().toLowerCase() ?? '';
      final activeScopeId = values[1]?.trim() ?? '';
      if (activeInstanceId.isEmpty ||
          activeScopeId.isEmpty ||
          values[2] != activeScopeId ||
          values[3] != activeScopeId ||
          values[4]?.trim().isEmpty != false) {
        return null;
      }
      return target.isBoundToInstance(activeInstanceId);
    } on Object {
      return null;
    }
  }
}

final class _ActiveCallInstanceBinding {
  const _ActiveCallInstanceBinding({
    required this.instanceId,
    required this.serverBaseUrl,
  });

  final String instanceId;
  final String serverBaseUrl;
}

String? _normalizedInstanceId(Object? value) {
  final normalized = value?.toString().trim().toLowerCase() ?? '';
  return _instanceUuidPattern.hasMatch(normalized) ? normalized : null;
}

final _instanceUuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

String? _validatedCallServerBaseUrl({
  required String? instanceId,
  required Object? value,
}) {
  if (instanceId == null) return null;
  final uri = Uri.tryParse(value?.toString().trim() ?? '');
  if (uri == null) return null;
  try {
    return InstanceScope(
      instanceId: instanceId,
      serverOrigin: uri,
    ).origin.toString();
  } on FormatException {
    return null;
  }
}

@pragma('vm:entry-point')
Future<void> webTuiCallkitBackgroundHandler(CallEvent event) async {
  DartPluginRegistrant.ensureInitialized();
  // Isolate nền không có bộ bắt lỗi của app: lỗi được ghi vào hộp thư báo lỗi
  // rồi ném lại như cũ.
  await runReportingBackgroundErrors(
    'background:call',
    () => _handleCallkitBackgroundEvent(event),
  );
}

Future<void> _handleCallkitBackgroundEvent(CallEvent event) async {
  final action = NativeIncomingCallService.actionFromCallkitEvent(event);
  if (action == null) return;
  // Accept is a visible media/signaling transition. Never complete or ack it
  // headlessly: native accept foregrounds the app, then the WebRTC screen asks
  // for media permission before accepting the server call.
  if (action.type == NativeIncomingCallActionType.accept) return;
  final instanceMatches =
      await NativeIncomingCallService.targetMatchesPersistedActiveInstance(
        action.target,
      );
  if (instanceMatches == false) {
    await NativeIncomingCallService.acknowledge(action);
    return;
  }
  if (instanceMatches != true) return;
  if (await const _BackgroundCallActionClient().apply(action)) {
    await NativeIncomingCallService.acknowledge(action);
  }
}

/// Minimal authenticated client used only by the cold CallKit isolate.
///
/// It deliberately does not accept an arbitrary origin from notification
/// payloads. The persisted origin is only a selector and must exact-match the
/// secure active server plus the secure active workspace before a bearer token
/// is attached. Redirects are disabled to prevent cross-origin credential
/// forwarding.
final class _BackgroundCallActionClient {
  const _BackgroundCallActionClient();

  static const _storage = FlutterSecureStorage();

  Future<bool> apply(NativeIncomingCallAction action) async {
    final binding = await _bindingFor(action);
    if (binding == null) return false;
    final callId = action.target.callId?.trim() ?? '';
    if (callId.isEmpty) return false;
    if (action.target.isGroupCall) {
      return _applyGroupCall(binding, action, callId);
    }

    var lookup = await _lookup(binding, callId);
    if (lookup.state == _CallLookup.notFound || lookup.state.isTerminal) {
      return true;
    }
    if (lookup.state == _CallLookup.failed) return false;

    final localDeviceId = await readScopedDeviceId(
      FlutterSecureKeyValueStore(_storage),
      instanceStorageId: binding.instanceScopeId,
    );
    // Đã nhận ở máy khác của chính người dùng: decline / ended / timeout trên
    // máy này (kể cả do app tự tắt chuông) không được gác máy hộ máy kia.
    if (action.type != NativeIncomingCallActionType.accept &&
        lookup.state.isActive &&
        callAnsweredOnAnotherDevice(
          answeredDeviceId: lookup.answeredDeviceId,
          localDeviceId: localDeviceId,
        )) {
      return true;
    }

    final (endpoint, reason) = switch (action.type) {
      NativeIncomingCallActionType.accept => ('accept', null),
      NativeIncomingCallActionType.timeout when lookup.state.isActive => (
        null,
        null,
      ),
      NativeIncomingCallActionType.decline when lookup.state.isActive => (
        null,
        null,
      ),
      NativeIncomingCallActionType.decline => ('reject', 'declined'),
      NativeIncomingCallActionType.timeout => ('reject', 'timeout'),
      NativeIncomingCallActionType.ended when lookup.state.isRinging => (
        'reject',
        'ended',
      ),
      NativeIncomingCallActionType.ended => ('hangup', 'ended'),
    };
    // A timeout racing an already accepted call is stale; never hang up an
    // active call on behalf of a notification timer.
    if (endpoint == null) return true;

    final response = await _authorizedRequest(
      binding,
      method: 'POST',
      path:
          '/api/v1/workspaces/${Uri.encodeComponent(binding.workspaceId)}/'
          'calls/${Uri.encodeComponent(callId)}/$endpoint',
      data: <String, Object?>{
        'reason': ?reason,
        if ((endpoint == 'reject' || endpoint == 'accept') &&
            localDeviceId != null)
          'device_id': localDeviceId,
      },
    );
    if (response?.isSuccess == true || response?.statusCode == 404) {
      return true;
    }

    // Invalid-transition conflicts are common when another device or the
    // server timeout won the race. Ack only after a fresh read proves the
    // requested action is no longer applicable.
    lookup = await _lookup(binding, callId);
    return lookup.state == _CallLookup.notFound ||
        lookup.state.isTerminal ||
        (action.type == NativeIncomingCallActionType.accept &&
            lookup.state.isActive);
  }

  /// Cuộc gọi nhóm: chỉ "từ chối" cần báo máy chủ (ngừng đổ chuông mọi máy của
  /// người này). Hết giờ / kết thúc không cần gọi gì: máy chủ tự hết đổ chuông.
  Future<bool> _applyGroupCall(
    _BackgroundServerBinding binding,
    NativeIncomingCallAction action,
    String groupCallId,
  ) async {
    if (action.type != NativeIncomingCallActionType.decline) return true;
    final channelId = action.target.channelId?.trim() ?? '';
    if (channelId.isEmpty) return true;
    final response = await _authorizedRequest(
      binding,
      method: 'POST',
      path:
          '/api/v1/workspaces/${Uri.encodeComponent(binding.workspaceId)}/'
          'channels/${Uri.encodeComponent(channelId)}/group-calls/'
          '${Uri.encodeComponent(groupCallId)}/decline',
      data: const <String, Object?>{},
    );
    final status = response?.statusCode ?? 0;
    // 404 / 403 / 409 / 422: cuộc gọi đã hết hoặc không còn áp dụng, bỏ hành động.
    return response?.isSuccess == true ||
        status == 404 ||
        status == 403 ||
        status == 409 ||
        status == 422;
  }

  Future<_BackgroundServerBinding?> _bindingFor(
    NativeIncomingCallAction action,
  ) async {
    try {
      final values = await Future.wait<String?>([
        _storage.read(key: SecureStoreKey.instanceBaseUrl.value),
        _storage.read(key: SecureStoreKey.activeWorkspaceId.value),
        _storage.read(key: SecureStoreKey.accessToken.value),
        _storage.read(key: SecureStoreKey.instanceId.value),
        _storage.read(key: SecureStoreKey.activeInstanceScopeId.value),
        _storage.read(key: SecureStoreKey.liveDiscoveryValidatedScopeId.value),
        _storage.read(key: SecureStoreKey.sessionInstanceScopeId.value),
        _storage.read(key: SecureStoreKey.activeWorkspaceInstanceScopeId.value),
        _storage.read(key: SecureStoreKey.activeInstanceGeneration.value),
        _storage.read(key: SecureStoreKey.sessionPersistence.value),
      ]);
      final activeOrigin = validatedBackgroundCallHttpsOrigin(values[0]);
      final actionOrigin = validatedBackgroundCallHttpsOrigin(
        action.serverBaseUrl,
      );
      final activeWorkspace = values[1]?.trim() ?? '';
      final actionWorkspace = action.target.workspaceId.trim();
      final activeScopeId = values[4]?.trim() ?? '';
      final generation = values[8]?.trim() ?? '';
      final durableAccountRecord = await SecureServerAccountRegistry(
        FlutterSecureKeyValueStore(_storage),
      ).hasDurableSessionForScopeId(activeScopeId);
      if (activeOrigin == null ||
          actionOrigin == null ||
          !action.target.isBoundToInstance(values[3] ?? '') ||
          activeScopeId.isEmpty ||
          generation.isEmpty ||
          activeScopeId != values[5] ||
          activeScopeId != values[6] ||
          activeScopeId != values[7] ||
          values[9] != durableSessionPersistenceValue ||
          !durableAccountRecord ||
          !backgroundCallBindingMatches(
            activeOrigin: activeOrigin,
            actionOrigin: actionOrigin,
            activeWorkspaceId: activeWorkspace,
            actionWorkspaceId: actionWorkspace,
          )) {
        return null;
      }
      final binding = _BackgroundServerBinding(
        origin: activeOrigin,
        workspaceId: activeWorkspace,
        instanceId: values[3]!.trim().toLowerCase(),
        instanceScopeId: activeScopeId,
        generation: generation,
        accessToken: values[2]?.trim() ?? '',
      );
      if (binding.accessToken.isEmpty ||
          !await _bindingIsStillCurrent(binding)) {
        return null;
      }
      return binding;
    } on Object {
      return null;
    }
  }

  Future<({_CallLookup state, String? answeredDeviceId})> _lookup(
    _BackgroundServerBinding binding,
    String callId,
  ) async {
    const failed = (state: _CallLookup.failed, answeredDeviceId: null);
    if (!await _bindingIsStillCurrent(binding)) {
      return failed;
    }
    final response = await _authorizedRequest(
      binding,
      method: 'GET',
      path:
          '/api/v1/workspaces/${Uri.encodeComponent(binding.workspaceId)}/'
          'calls/${Uri.encodeComponent(callId)}',
    );
    if (!await _bindingIsStillCurrent(binding)) {
      return failed;
    }
    if (response == null) return failed;
    if (response.statusCode == 404) {
      return (state: _CallLookup.notFound, answeredDeviceId: null);
    }
    if (!response.isSuccess) return failed;
    final status = _findStringField(response.jsonBody, 'status')?.toLowerCase();
    final state = switch (status) {
      'ringing' => _CallLookup.ringing,
      'accepted' || 'connecting' || 'active' => _CallLookup.active,
      'rejected' ||
      'cancelled' ||
      'canceled' ||
      'ended' ||
      'missed' => _CallLookup.terminal,
      _ => _CallLookup.failed,
    };
    return (
      state: state,
      answeredDeviceId: _findStringField(
        response.jsonBody,
        'answered_device_id',
      ),
    );
  }

  Future<_BackgroundHttpResponse?> _authorizedRequest(
    _BackgroundServerBinding binding, {
    required String method,
    required String path,
    Object? data,
  }) async {
    if (!await _bindingIsStillCurrent(binding)) return null;
    final response = await _request(
      binding.origin,
      method: method,
      path: path,
      bearerToken: binding.accessToken,
      data: data,
    );
    if (!await _bindingIsStillCurrent(binding)) return null;
    // Refresh tokens rotate on the backend. A headless isolate cannot safely
    // persist that rotation atomically with the foreground isolate, so a 401
    // remains durable for foreground handling instead of refreshing here.
    return response;
  }

  Future<bool> _bindingIsStillCurrent(_BackgroundServerBinding binding) async {
    try {
      final values = await Future.wait<String?>([
        _storage.read(key: SecureStoreKey.instanceBaseUrl.value),
        _storage.read(key: SecureStoreKey.activeWorkspaceId.value),
        _storage.read(key: SecureStoreKey.instanceId.value),
        _storage.read(key: SecureStoreKey.activeInstanceScopeId.value),
        _storage.read(key: SecureStoreKey.liveDiscoveryValidatedScopeId.value),
        _storage.read(key: SecureStoreKey.sessionInstanceScopeId.value),
        _storage.read(key: SecureStoreKey.activeWorkspaceInstanceScopeId.value),
        _storage.read(key: SecureStoreKey.activeInstanceGeneration.value),
        _storage.read(key: SecureStoreKey.sessionPersistence.value),
      ]);
      final origin = validatedBackgroundCallHttpsOrigin(values[0]);
      final durableAccountRecord = await SecureServerAccountRegistry(
        FlutterSecureKeyValueStore(_storage),
      ).hasDurableSessionForScopeId(values[3] ?? '');
      return origin != null &&
          backgroundCallCredentialBindingMatches(
            expectedOrigin: binding.origin,
            currentOrigin: origin,
            expectedWorkspaceId: binding.workspaceId,
            currentWorkspaceId: values[1] ?? '',
            expectedInstanceId: binding.instanceId,
            currentInstanceId: values[2] ?? '',
            expectedInstanceScopeId: binding.instanceScopeId,
            activeInstanceScopeId: values[3] ?? '',
            liveInstanceScopeId: values[4] ?? '',
            sessionInstanceScopeId: values[5] ?? '',
            workspaceInstanceScopeId: values[6] ?? '',
            expectedGeneration: binding.generation,
            currentGeneration: values[7] ?? '',
            sessionPersistence: values[8] ?? '',
            durableAccountRecord: durableAccountRecord,
          );
    } on Object {
      return false;
    }
  }

  Future<_BackgroundHttpResponse?> _request(
    Uri origin, {
    required String method,
    required String path,
    String? bearerToken,
    Object? data,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .openUrl(method, origin.resolve(path))
          .timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      request.maxRedirects = 0;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      final token = bearerToken?.trim();
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (data != null) request.write(jsonEncode(data));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > 1024 * 1024) {
          return _BackgroundHttpResponse(response.statusCode, null);
        }
        bytes.addAll(chunk);
      }
      Object? decoded;
      if (bytes.isNotEmpty) {
        try {
          decoded = jsonDecode(utf8.decode(bytes));
        } on FormatException {
          decoded = null;
        }
      }
      return _BackgroundHttpResponse(response.statusCode, decoded);
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

final class _BackgroundServerBinding {
  _BackgroundServerBinding({
    required this.origin,
    required this.workspaceId,
    required this.instanceId,
    required this.instanceScopeId,
    required this.generation,
    required this.accessToken,
  });

  final Uri origin;
  final String workspaceId;
  final String instanceId;
  final String instanceScopeId;
  final String generation;
  final String accessToken;
}

final class _BackgroundHttpResponse {
  const _BackgroundHttpResponse(this.statusCode, this.jsonBody);

  final int statusCode;
  final Object? jsonBody;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

enum _CallLookup { failed, notFound, ringing, active, terminal }

extension on _CallLookup {
  bool get isRinging => this == _CallLookup.ringing;
  bool get isActive => this == _CallLookup.active;
  bool get isTerminal => this == _CallLookup.terminal;
}

Uri? validatedBackgroundCallHttpsOrigin(String? raw) {
  final uri = Uri.tryParse(raw?.trim() ?? '');
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  return Uri(
    scheme: 'https',
    host: uri.host.toLowerCase(),
    port: uri.hasPort ? uri.port : null,
  );
}

String _originKey(Uri uri) => uri.toString().replaceFirst(RegExp(r'/$'), '');

bool backgroundCallBindingMatches({
  required Uri activeOrigin,
  required Uri actionOrigin,
  required String activeWorkspaceId,
  required String actionWorkspaceId,
}) {
  final activeWorkspace = activeWorkspaceId.trim();
  return activeWorkspace.isNotEmpty &&
      activeWorkspace == actionWorkspaceId.trim() &&
      _originKey(activeOrigin) == _originKey(actionOrigin);
}

bool backgroundCallCredentialBindingMatches({
  required Uri expectedOrigin,
  required Uri currentOrigin,
  required String expectedWorkspaceId,
  required String currentWorkspaceId,
  required String expectedInstanceId,
  required String currentInstanceId,
  required String expectedInstanceScopeId,
  required String activeInstanceScopeId,
  required String liveInstanceScopeId,
  required String sessionInstanceScopeId,
  required String workspaceInstanceScopeId,
  required String expectedGeneration,
  required String currentGeneration,
  required String sessionPersistence,
  bool durableAccountRecord = false,
}) {
  final scopeId = expectedInstanceScopeId.trim();
  final generation = expectedGeneration.trim();
  return scopeId.isNotEmpty &&
      generation.isNotEmpty &&
      sessionPersistence.trim() == durableSessionPersistenceValue &&
      durableAccountRecord &&
      _originKey(expectedOrigin) == _originKey(currentOrigin) &&
      expectedWorkspaceId.trim() == currentWorkspaceId.trim() &&
      expectedWorkspaceId.trim().isNotEmpty &&
      expectedInstanceId.trim().toLowerCase() ==
          currentInstanceId.trim().toLowerCase() &&
      scopeId == activeInstanceScopeId.trim() &&
      scopeId == liveInstanceScopeId.trim() &&
      scopeId == sessionInstanceScopeId.trim() &&
      scopeId == workspaceInstanceScopeId.trim() &&
      generation == currentGeneration.trim();
}

String? _findStringField(Object? value, String key) {
  if (value is Map) {
    final direct = value[key]?.toString().trim();
    if (direct != null && direct.isNotEmpty) return direct;
    for (final nested in value.values) {
      final found = _findStringField(nested, key);
      if (found != null) return found;
    }
  } else if (value is List) {
    for (final nested in value) {
      final found = _findStringField(nested, key);
      if (found != null) return found;
    }
  }
  return null;
}
