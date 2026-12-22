import 'dart:convert';

import '../../l10n/app_strings.dart';
import '../security/instance_scope.dart';
import 'self_hosted_server_uri.dart';

final class SelfHostedServerDiscovery {
  const SelfHostedServerDiscovery({
    required this.instanceId,
    required this.discoveryVersion,
    required this.domain,
    required this.name,
    required this.apiBaseUri,
    required this.wsBaseUri,
    required this.registrationMode,
    required this.appVersion,
    required this.apiContractVersion,
    required this.serverVersion,
    required this.minimumSupportedMobileVersion,
    required this.capabilities,
    this.logoUrl,
    this.adminBaseUri,
    this.ideWebBaseUri,
    this.ideWebAuthBaseUri,
    this.autosocialWebUri,
    this.zoneKind = '',
    this.privacyPolicy = const SelfHostedPrivacyPolicy(),
    this.sessionPolicy = const SessionPolicy(),
  });

  /// Host duy nhất được bật chức năng nội bộ VPSTTT (Automation, kênh bot / lệnh
  /// "/", trợ lý AI soạn lệnh). Instance khác (khách tự host) không bao giờ bật.
  static const vpstttInternalHost = 'chat.vpsttt.com';
  static const vpstttInternalZoneKind = 'vpsttt_internal';

  factory SelfHostedServerDiscovery.fromApiResponse({
    required Object? payload,
    required Uri requestedServer,
    required String mobileVersion,
  }) {
    final root = _jsonMap(payload);
    final data = _jsonMap(root['data']);
    final nestedDataDiscovery = _jsonMap(data['discovery']);
    final rootDiscovery = _jsonMap(root['discovery']);
    final discovery = nestedDataDiscovery.isNotEmpty
        ? nestedDataDiscovery
        : data.isNotEmpty
        ? data
        : rootDiscovery.isNotEmpty
        ? rootDiscovery
        : root;
    if (discovery.isEmpty) {
      throw StateError(
        tr(
          'Server không trả thông tin discovery hợp lệ.',
          'The server did not return valid discovery info.',
        ),
      );
    }

    final discoveryVersion = _text(discovery['version']);
    final instanceId = _text(discovery['instance_id']).toLowerCase();
    final domain = _text(discovery['domain']).toLowerCase();
    final zone = _jsonMap(discovery['zone']);
    final runtime = _jsonMap(discovery['runtime']);
    final capabilities = _jsonMap(discovery['capabilities']);
    final deployment = _jsonMap(discovery['deployment']);
    final branding = _jsonMap(discovery['branding']);
    final privacyPolicy = _jsonMap(discovery['privacy_policy']);

    if (discoveryVersion != '1') {
      throw StateError('Unsupported discovery version.');
    }
    try {
      InstanceScope(instanceId: instanceId, serverOrigin: requestedServer);
    } on FormatException {
      throw StateError('Server did not provide a valid instance_id UUID.');
    }

    if (domain != requestedServer.host.toLowerCase()) {
      throw StateError(
        tr(
          'Domain discovery không khớp với server đã nhập.',
          'The discovery domain does not match the server you entered.',
        ),
      );
    }
    if (_text(zone['status']).toLowerCase() != 'active') {
      throw StateError(
        tr(
          'Instance chưa ở trạng thái hoạt động.',
          'The instance is not active.',
        ),
      );
    }
    if (_text(deployment['status']).toLowerCase() != 'ready') {
      throw StateError(
        tr(
          'Instance đang cài đặt hoặc chưa sẵn sàng.',
          'The instance is being set up or is not ready.',
        ),
      );
    }
    if (capabilities['self_hosted'] != true) {
      throw StateError(
        tr(
          'Domain này không phải một server chat self-hosted tương thích.',
          'This domain is not a compatible self-hosted chat server.',
        ),
      );
    }
    if (capabilities['chat'] != true) {
      throw StateError(
        tr(
          'Server này không bật tính năng WebTUI Chat.',
          'This server does not have WebTUI Chat enabled.',
        ),
      );
    }
    const requiredSafetyCapabilities = <String>[
      'moderation',
      'reporting',
      'blocking',
      'account_deletion',
      'legal_acceptance',
    ];
    for (final capability in requiredSafetyCapabilities) {
      if (capabilities[capability] != true) {
        throw StateError('Missing required safety capability: $capability.');
      }
    }

    final apiContractVersion = runtime['api_contract_version'];
    if (apiContractVersion is! int || apiContractVersion != 1) {
      throw StateError('Unsupported API contract version.');
    }
    final serverVersion = _text(runtime['server_version']);
    final legacyAppVersion = _text(runtime['app_version']);
    final minimumSupportedMobileVersion = _text(
      runtime['minimum_supported_mobile_version'],
    );
    final parsedMinimumMobileVersion = _SemanticVersion.tryParse(
      minimumSupportedMobileVersion,
    );
    final parsedMobileVersion = _SemanticVersion.tryParse(mobileVersion);
    if (serverVersion.isEmpty ||
        legacyAppVersion.isEmpty ||
        serverVersion != legacyAppVersion ||
        parsedMinimumMobileVersion == null ||
        parsedMobileVersion == null) {
      throw StateError('Server version metadata is invalid.');
    }
    if (parsedMobileVersion.compareTo(parsedMinimumMobileVersion) < 0) {
      throw StateError('This mobile app version is no longer supported.');
    }

    final isLocal = _isLocalHost(requestedServer.host);
    final apiBaseUri = isLocal
        ? requestedServer
        : _httpRuntimeUri(
            _text(runtime['api_base_url']),
            requestedServer,
            'API',
          );
    final wsBaseUri = isLocal
        ? _defaultWsUri(requestedServer)
        : _wsRuntimeUri(_text(runtime['ws_base_url']), requestedServer);

    final name = _text(zone['name']).isNotEmpty
        ? _text(zone['name'])
        : _text(runtime['app_name']);
    final logoUrl = _resolveLogoUrl(
      _text(runtime['logo_url']).isNotEmpty
          ? _text(runtime['logo_url'])
          : _text(zone['logo_url']).isNotEmpty
          ? _text(zone['logo_url'])
          : _text(branding['logo_url']),
      requestedServer,
    );

    return SelfHostedServerDiscovery(
      instanceId: instanceId,
      discoveryVersion: discoveryVersion,
      domain: domain,
      name: name.isEmpty ? domain : name,
      apiBaseUri: apiBaseUri,
      wsBaseUri: wsBaseUri,
      registrationMode:
          _text(zone['registration_mode']).toLowerCase().isNotEmpty
          ? _text(zone['registration_mode']).toLowerCase()
          : 'closed',
      appVersion: legacyAppVersion,
      apiContractVersion: apiContractVersion,
      serverVersion: serverVersion,
      minimumSupportedMobileVersion: minimumSupportedMobileVersion,
      capabilities: SelfHostedCapabilities(
        chat: capabilities['chat'] == true,
        files: capabilities['files'] == true,
        calls: capabilities['calls'] == true,
        bots: capabilities['bots'] == true,
        automation: capabilities['automation'] == true,
        webhooks: capabilities['webhooks'] == true,
        federation: capabilities['federation'] == true,
        sso: capabilities['sso'] == true,
        moderation: capabilities['moderation'] == true,
        reporting: capabilities['reporting'] == true,
        blocking: capabilities['blocking'] == true,
        accountDeletion: capabilities['account_deletion'] == true,
        legalAcceptance: capabilities['legal_acceptance'] == true,
        richCardsV2: capabilities['rich_cards_v2'] == true,
        aiStreaming: capabilities['ai_streaming'] == true,
        transcription: capabilities['transcription'] == true,
        myNotes: capabilities['my_notes'] == true,
        // IDE trên điện thoại (cổng IDE đã cấu hình); thiếu trường = tắt.
        // VPSTTT IDE nhúng bằng WebView; thiếu trường = tắt.
        ideWeb: capabilities['ide_web'] == true,
        // Ô AutoSocial ở tab Công việc; thiếu trường = tắt.
        autosocialWeb: capabilities['autosocial_web'] == true,
        secretMessages: capabilities['secret_messages'] == true,
        mfa: capabilities['mfa'] == true,
        // Lõi 5: phê duyệt chung; máy chủ cũ không trả → tắt.
        approvals: capabilities['approvals'] == true,
        // Lõi 6: hộp thư khách đa kênh; máy chủ cũ không trả → tắt.
        omnichannelInbox: capabilities['omnichannel_inbox'] == true,
        // Lõi 7: họp LiveKit và gọi nhóm; thiếu trường = tắt.
        livekit: capabilities['livekit'] == true,
        groupCalls: capabilities['group_calls'] == true,
        // Lõi 2: máy chủ cũ không trả các trường này → coi như tắt.
        qrLogin: capabilities['qr_login'] == true,
        deviceApproval: capabilities['device_approval'] == true,
        emailVerification: capabilities['email_verification'] == true,
        // Bot thông báo thay nút chuông; máy chủ cũ không trả → giữ chuông.
        noticeBot: capabilities['notice_bot'] == true,
        // Tab Công việc (lối tắt, đếm việc, lịch họp chung) và "Đã xem".
        workHub: capabilities['work_hub'] == true,
        readReceipts: capabilities['read_receipts'] == true,
        // Nhãn dán, vị trí, trạng thái Bận; máy chủ cũ không trả → ẩn.
        stickers: capabilities['stickers'] == true,
        locations: capabilities['locations'] == true,
        userStatus: capabilities['user_status'] == true,
        // Báo lỗi app tự động và thông báo công ty; thiếu cờ = tắt / ẩn.
        clientErrors: capabilities['client_errors'] == true,
        announcements: capabilities['announcements'] == true,
        invoices: capabilities['invoices'] == true,
        // Quản lý nhóm (vai trò, chế độ nhắn) và danh sách cuộc gọi; thiếu = tắt.
        groupManagement: capabilities['group_management'] == true,
        callHistory: capabilities['call_history'] == true,
      ),
      logoUrl: logoUrl,
      adminBaseUri: _sameOriginPageUriOrNull(
        _text(runtime['admin_base_url']),
        requestedServer,
      ),
      ideWebBaseUri: _ideWebBaseUriOrNull(runtime['ide_web_base_url'], domain),
      ideWebAuthBaseUri: _ideWebAuthBaseUriOrNull(
        runtime['ide_web_auth_base_url'],
        domain,
      ),
      autosocialWebUri: _workAppWebUriOrNull(
        runtime['autosocial_web_url'],
        domain,
        // Host của API / trang quản trị (cùng origin, nơi trang quản trị cất
        // token) và trang đăng nhập IDE không được dùng làm tiện ích ngoài.
        reservedHosts: {
          apiBaseUri.host.toLowerCase(),
          ?_ideWebAuthBaseUriOrNull(
            runtime['ide_web_auth_base_url'],
            domain,
          )?.host,
        },
      ),
      zoneKind: _text(zone['kind']).toLowerCase(),
      privacyPolicy: SelfHostedPrivacyPolicy.fromJson(privacyPolicy),
      sessionPolicy: SessionPolicy.fromJson(
        _jsonMap(discovery['session_policy']),
      ),
    );
  }

  factory SelfHostedServerDiscovery.fromStorageSnapshot({
    required String encodedSnapshot,
    required String mobileVersion,
  }) {
    final decoded = jsonDecode(encodedSnapshot);
    final snapshot = _jsonMap(decoded);
    if (snapshot['schema'] != 1) {
      throw const FormatException('Discovery snapshot schema is invalid.');
    }
    final requestedServer = parseSelfHostedServerUri(
      _text(snapshot['requested_server']),
    );
    return SelfHostedServerDiscovery.fromApiResponse(
      payload: snapshot['discovery'],
      requestedServer: requestedServer,
      mobileVersion: mobileVersion,
    );
  }

  final String instanceId;
  final String discoveryVersion;
  final String domain;
  final String name;
  final Uri apiBaseUri;
  final Uri wsBaseUri;
  final String registrationMode;
  final String appVersion;
  final int apiContractVersion;
  final String serverVersion;
  final String minimumSupportedMobileVersion;
  final SelfHostedCapabilities capabilities;
  final String? logoUrl;

  /// Trang quản trị (`runtime.admin_base_url`). Chỉ nhận http / https cùng origin
  /// với instance, không có query / fragment; khác thì null và app tự dùng
  /// `<origin>/admin/` (xem admin_panel_access.dart).
  final Uri? adminBaseUri;

  /// Địa chỉ nhúng VPSTTT IDE (`runtime.ide_web_base_url`): đúng
  /// `https://ide.<domain>`, cổng 443, không đường dẫn / query / fragment / tài
  /// khoản. Sai dạng thì null và coi như tắt.
  final Uri? ideWebBaseUri;

  /// Địa chỉ đăng nhập VPSTTT IDE (`runtime.ide_web_auth_base_url`): tên miền
  /// riêng của IDE (mật khẩu, 2FA, PIN nhập ở đó, mở bằng trình duyệt hệ thống).
  /// Đúng `https://<host>`, cổng 443, không đường dẫn / query / fragment / tài
  /// khoản, host khác host nhúng và khác tên miền chat. Sai dạng thì null.
  final Uri? ideWebAuthBaseUri;

  /// Web AutoSocial (`runtime.autosocial_web_url`) mở trong WebView từ tab Công
  /// việc: `https://<host>[:cổng][/đường dẫn]`, không tài khoản / query /
  /// fragment, host khác tên miền chat và host nhúng IDE. Sai dạng thì null.
  final Uri? autosocialWebUri;

  /// Chính sách riêng tư (khoá máy, tin bí mật); máy chủ cũ không trả thì dùng mặc định.
  final SelfHostedPrivacyPolicy privacyPolicy;

  /// `zone.kind` của /discovery (vd. `vpsttt_internal`, `dedicated`); rỗng khi server cũ không trả.
  final String zoneKind;

  /// `session_policy` của /discovery; máy chủ cũ không trả → mọi giá trị tắt.
  final SessionPolicy sessionPolicy;

  /// Chức năng nội bộ VPSTTT chỉ bật khi đúng host chat.vpsttt.com VÀ server báo
  /// zone nội bộ; mặc định (mọi server khác, hoặc thiếu thông tin) là tắt.
  bool get vpstttInternalModules =>
      domain == vpstttInternalHost && zoneKind == vpstttInternalZoneKind;

  /// VPSTTT IDE nhúng: zone nội bộ, máy chủ bật `ide_web`, có cả địa chỉ nhúng
  /// (địa chỉ đăng nhập riêng là tuỳ chọn: chế độ đăng nhập trong WebView không
  /// có). Thiếu một điều kiện là tắt; máy chủ vẫn kiểm ở mọi API.
  bool get ideWebEnabled =>
      vpstttInternalModules && capabilities.ideWeb && ideWebBaseUri != null;

  /// Ô AutoSocial (WebView): như IDE, chỉ máy chủ nội bộ VPSTTT có bật và địa
  /// chỉ hợp lệ. Đăng nhập bằng tài khoản AutoSocial ngay trong trang.
  bool get autosocialWebEnabled =>
      vpstttInternalModules &&
      capabilities.autosocialWeb &&
      autosocialWebUri != null;

  /// Tab / kênh Automation (kênh bot nội bộ) chỉ có trên server nội bộ VPSTTT.
  bool get automationEnabled =>
      vpstttInternalModules && capabilities.automation;

  bool get canRegister => registrationMode == 'open';

  InstanceScope get instanceScope =>
      InstanceScope(instanceId: instanceId, serverOrigin: apiBaseUri);

  String toStorageSnapshot() {
    return jsonEncode({
      'schema': 1,
      'requested_server': apiBaseUri.toString(),
      'discovery': {
        'version': discoveryVersion,
        'instance_id': instanceId,
        'domain': domain,
        'zone': {
          'status': 'active',
          'name': name,
          'registration_mode': registrationMode,
          'logo_url': logoUrl,
          'kind': zoneKind,
        },
        'runtime': {
          'api_base_url': apiBaseUri.toString(),
          'ws_base_url': wsBaseUri.toString(),
          if (adminBaseUri != null) 'admin_base_url': adminBaseUri.toString(),
          if (ideWebBaseUri != null)
            'ide_web_base_url': ideWebBaseUri.toString(),
          if (ideWebAuthBaseUri != null)
            'ide_web_auth_base_url': ideWebAuthBaseUri.toString(),
          if (autosocialWebUri != null)
            'autosocial_web_url': autosocialWebUri.toString(),
          'app_name': name,
          'logo_url': logoUrl,
          'api_contract_version': apiContractVersion,
          'server_version': serverVersion,
          'app_version': appVersion,
          'minimum_supported_mobile_version': minimumSupportedMobileVersion,
        },
        'deployment': {'status': 'ready'},
        'capabilities': capabilities.toJson(),
        'privacy_policy': privacyPolicy.toJson(),
        'session_policy': sessionPolicy.toJson(),
      },
    });
  }
}

/// Chính sách phiên của zone (`session_policy` trong /discovery). Giá trị 0
/// nghĩa là tắt; `device_approval_mode` lạ hoặc thiếu coi như `off`.
final class SessionPolicy {
  const SessionPolicy({
    this.maxSessionAgeHours = 0,
    this.reloginAfterHours = 0,
    this.deviceApprovalMode = deviceApprovalOff,
  });

  factory SessionPolicy.fromJson(Map<String, Object?> json) {
    final mode = json['device_approval_mode'];
    final normalizedMode = mode is String ? mode.trim().toLowerCase() : '';
    return SessionPolicy(
      maxSessionAgeHours: _nonNegativeInt(json['max_session_age_hours']),
      reloginAfterHours: _nonNegativeInt(json['relogin_after_hours']),
      deviceApprovalMode: _deviceApprovalModes.contains(normalizedMode)
          ? normalizedMode
          : deviceApprovalOff,
    );
  }

  static const deviceApprovalOff = 'off';
  static const deviceApprovalSelf = 'self';
  static const deviceApprovalTwoPerson = 'two_person';
  static const _deviceApprovalModes = {
    deviceApprovalOff,
    deviceApprovalSelf,
    deviceApprovalTwoPerson,
  };

  final int maxSessionAgeHours;
  final int reloginAfterHours;
  final String deviceApprovalMode;

  bool get deviceApprovalEnabled => deviceApprovalMode != deviceApprovalOff;

  Map<String, Object?> toJson() {
    return {
      'max_session_age_hours': maxSessionAgeHours,
      'relogin_after_hours': reloginAfterHours,
      'device_approval_mode': deviceApprovalMode,
    };
  }
}

int _nonNegativeInt(Object? value) {
  final parsed = value is int
      ? value
      : value is num
      ? value.toInt()
      : 0;
  return parsed < 0 ? 0 : parsed;
}

final class SelfHostedCapabilities {
  const SelfHostedCapabilities({
    this.chat = true,
    this.files = true,
    this.calls = true,
    this.bots = true,
    this.automation = true,
    this.webhooks = true,
    this.federation = false,
    this.sso = false,
    this.moderation = false,
    this.reporting = false,
    this.blocking = false,
    this.accountDeletion = false,
    this.legalAcceptance = false,
    this.richCardsV2 = false,
    this.aiStreaming = false,
    this.transcription = false,
    this.myNotes = false,
    this.ideWeb = false,
    this.autosocialWeb = false,
    this.secretMessages = false,
    this.mfa = false,
    this.approvals = false,
    this.omnichannelInbox = false,
    this.livekit = false,
    this.groupCalls = false,
    this.qrLogin = false,
    this.deviceApproval = false,
    this.emailVerification = false,
    this.noticeBot = false,
    this.workHub = false,
    this.readReceipts = false,
    this.stickers = false,
    this.locations = false,
    this.userStatus = false,
    this.clientErrors = false,
    this.announcements = false,
    this.invoices = false,
    this.groupManagement = false,
    this.callHistory = false,
  });

  final bool chat;
  final bool files;
  final bool calls;
  final bool bots;
  final bool automation;
  final bool webhooks;
  final bool federation;
  final bool sso;
  final bool moderation;
  final bool reporting;
  final bool blocking;
  final bool accountDeletion;
  final bool legalAcceptance;

  /// Máy chủ hiểu thẻ bản 2, nút `callback` và biểu mẫu (thiếu cờ = `false`;
  /// thẻ bản 2 đã có trong tin thì vẫn vẽ).
  final bool richCardsV2;

  /// Máy chủ phát `MessageDelta` cho tin trả lời dần.
  final bool aiStreaming;

  /// Máy chủ đã cấu hình dịch vụ chép lời tin thoại.
  final bool transcription;

  /// Sổ ghi chú cá nhân My Note.
  final bool myNotes;

  /// VPSTTT IDE nhúng bằng WebView (`ide_web`).
  final bool ideWeb;

  /// Ô AutoSocial (web AutoSocial trong WebView) ở tab Công việc (`autosocial_web`).
  final bool autosocialWeb;

  /// Tin nhắn bí mật tự xoá.
  final bool secretMessages;

  /// Xác thực hai lớp (TOTP) và xác thực lại.
  final bool mfa;

  /// Phê duyệt chung (Lõi 5): danh sách, duyệt / từ chối, duyệt nhanh từ thông báo.
  final bool approvals;

  /// Hộp thư khách đa kênh (Lõi 6).
  final bool omnichannelInbox;

  /// Máy chủ đã cấu hình LiveKit: họp ngay trong app (Lõi 7).
  final bool livekit;

  /// Gọi cả nhóm có đổ chuông (Lõi 7).
  final bool groupCalls;

  /// Đăng nhập máy tính bằng QR (Lõi 2.2).
  final bool qrLogin;

  /// Zone bật duyệt thiết bị mới (Lõi 2.3).
  final bool deviceApproval;

  /// Zone bắt xác minh email và máy chủ đã cấu hình SMTP (Lõi 2.6).
  final bool emailVerification;

  /// Thông báo đi qua chat bot của tổ chức thay cho nút chuông.
  final bool noticeBot;

  /// Máy chủ có API lối tắt ứng dụng, đếm việc của tôi và lịch họp chung.
  final bool workHub;

  /// Máy chủ phát sự kiện đã đọc cho chat 1-1 ("Đã xem").
  final bool readReceipts;

  /// Máy chủ nhận tin nhãn dán (`metadata.sticker`).
  final bool stickers;

  /// Máy chủ nhận tin vị trí (`metadata.location`).
  final bool locations;

  /// Máy chủ có trạng thái Bận (`/users/me/status`, trường `busy` ở hiện diện).
  final bool userStatus;

  /// Máy chủ nhận báo lỗi tự gửi của app (`client-errors`).
  final bool clientErrors;

  /// Máy chủ có Thông báo công ty (danh sách, xác nhận đã đọc).
  final bool announcements;

  /// Máy chủ có Sổ hoá đơn của Bot Kế toán.
  final bool invoices;

  /// Máy chủ có vai trò trong nhóm (trưởng / phó nhóm) và chế độ chỉ quản trị được nhắn.
  final bool groupManagement;

  /// Máy chủ có API danh sách cuộc gọi.
  final bool callHistory;

  Map<String, bool> toJson() {
    return {
      'self_hosted': true,
      'chat': chat,
      'files': files,
      'calls': calls,
      'bots': bots,
      'automation': automation,
      'webhooks': webhooks,
      'federation': federation,
      'sso': sso,
      'moderation': moderation,
      'reporting': reporting,
      'blocking': blocking,
      'account_deletion': accountDeletion,
      'legal_acceptance': legalAcceptance,
      'rich_cards_v2': richCardsV2,
      'ai_streaming': aiStreaming,
      'transcription': transcription,
      'my_notes': myNotes,
      'ide_web': ideWeb,
      'autosocial_web': autosocialWeb,
      'secret_messages': secretMessages,
      'mfa': mfa,
      'approvals': approvals,
      'omnichannel_inbox': omnichannelInbox,
      'livekit': livekit,
      'group_calls': groupCalls,
      'qr_login': qrLogin,
      'device_approval': deviceApproval,
      'email_verification': emailVerification,
      'notice_bot': noticeBot,
      'work_hub': workHub,
      'read_receipts': readReceipts,
      'stickers': stickers,
      'locations': locations,
      'user_status': userStatus,
      'client_errors': clientErrors,
      'announcements': announcements,
      'invoices': invoices,
      'group_management': groupManagement,
      'call_history': callHistory,
    };
  }
}

/// `privacy_policy` trong discovery.
final class SelfHostedPrivacyPolicy {
  const SelfHostedPrivacyPolicy({
    this.idleLockMinutes = 0,
    this.secretMessageTtlHours = 24,
    this.revealRequiresReauth = true,
  });

  factory SelfHostedPrivacyPolicy.fromJson(Map<String, Object?> json) {
    final idle = json['idle_lock_minutes'];
    final ttl = json['secret_message_ttl_hours'];
    final reveal = json['reveal_requires_reauth'];
    return SelfHostedPrivacyPolicy(
      idleLockMinutes: idle is int && idle > 0 ? idle : 0,
      secretMessageTtlHours: ttl is int && ttl > 0 ? ttl : 24,
      revealRequiresReauth: reveal is bool ? reveal : true,
    );
  }

  /// Số phút tối đa app được mở mà không dùng trước khi tự khoá; 0 = máy chủ không ép.
  final int idleLockMinutes;
  final int secretMessageTtlHours;
  final bool revealRequiresReauth;

  Map<String, Object> toJson() {
    return {
      'idle_lock_minutes': idleLockMinutes,
      'secret_message_ttl_hours': secretMessageTtlHours,
      'reveal_requires_reauth': revealRequiresReauth,
    };
  }
}

final class _SemanticVersion implements Comparable<_SemanticVersion> {
  const _SemanticVersion(this.major, this.minor, this.patch, this.preRelease);

  static final RegExp _pattern = RegExp(
    r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
    r'(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?'
    r'(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$',
  );

  static _SemanticVersion? tryParse(String value) {
    final match = _pattern.firstMatch(value.trim());
    if (match == null) {
      return null;
    }
    return _SemanticVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      match.group(4),
    );
  }

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;

  @override
  int compareTo(_SemanticVersion other) {
    for (final comparison in <int>[
      major.compareTo(other.major),
      minor.compareTo(other.minor),
      patch.compareTo(other.patch),
    ]) {
      if (comparison != 0) {
        return comparison;
      }
    }
    if (preRelease == null) {
      return other.preRelease == null ? 0 : 1;
    }
    if (other.preRelease == null) {
      return -1;
    }
    final left = preRelease!.split('.');
    final right = other.preRelease!.split('.');
    final count = left.length < right.length ? left.length : right.length;
    for (var index = 0; index < count; index += 1) {
      final leftNumber = int.tryParse(left[index]);
      final rightNumber = int.tryParse(right[index]);
      final comparison = leftNumber != null && rightNumber != null
          ? leftNumber.compareTo(rightNumber)
          : leftNumber != null
          ? -1
          : rightNumber != null
          ? 1
          : left[index].compareTo(right[index]);
      if (comparison != 0) {
        return comparison;
      }
    }
    return left.length.compareTo(right.length);
  }
}

String? _resolveLogoUrl(String value, Uri requestedServer) {
  if (value.isEmpty) {
    return null;
  }
  final parsed = Uri.tryParse(value);
  if (parsed == null || parsed.userInfo.isNotEmpty) {
    return null;
  }
  final resolved = parsed.hasScheme
      ? parsed
      : requestedServer.resolveUri(parsed);
  final isLocal = _isLocalHost(resolved.host);
  if (resolved.scheme != 'https' && !(isLocal && resolved.scheme == 'http')) {
    return null;
  }
  return resolved.toString();
}

Uri parseSelfHostedWebSocketUri(String value) {
  final parsed = Uri.tryParse(value.trim());
  if (parsed == null ||
      parsed.host.isEmpty ||
      parsed.userInfo.isNotEmpty ||
      parsed.query.isNotEmpty ||
      parsed.fragment.isNotEmpty) {
    throw FormatException(
      tr('Địa chỉ WebSocket không hợp lệ.', 'Invalid WebSocket address.'),
    );
  }
  final isLocal = _isLocalHost(parsed.host);
  if (parsed.scheme != 'wss' && !(isLocal && parsed.scheme == 'ws')) {
    throw FormatException(
      tr(
        'WebSocket public phải sử dụng WSS.',
        'A public WebSocket must use WSS.',
      ),
    );
  }
  return parsed;
}

Uri _httpRuntimeUri(String value, Uri requestedServer, String label) {
  final parsed = parseSelfHostedServerUri(value);
  if (!serverOriginsMatch(parsed, requestedServer)) {
    throw StateError(
      tr(
        '$label URL không cùng origin với instance.',
        '$label URL is not on the same origin as the instance.',
      ),
    );
  }
  return parsed;
}

/// Địa chỉ trang web của instance (vd. trang quản trị): http / https, cùng origin
/// với instance, không có tài khoản / query / fragment. Sai thì null (trường tuỳ
/// chọn, không làm hỏng discovery).
Uri? _sameOriginPageUriOrNull(String value, Uri requestedServer) {
  if (value.isEmpty) return null;
  final parsed = Uri.tryParse(value);
  if (parsed == null ||
      (parsed.scheme != 'https' && parsed.scheme != 'http') ||
      parsed.userInfo.isNotEmpty ||
      parsed.hasQuery ||
      parsed.hasFragment ||
      !serverOriginsMatch(parsed, requestedServer)) {
    return null;
  }
  return parsed;
}

/// Địa chỉ nhúng IDE suy từ [domain], không tin hoàn toàn giá trị máy chủ.
Uri? _ideWebBaseUriOrNull(Object? value, String domain) {
  if (value is! String || domain.isEmpty) return null;
  final parsed = Uri.tryParse(value);
  if (parsed == null ||
      parsed.scheme != 'https' ||
      parsed.host != 'ide.$domain' ||
      parsed.port != 443 ||
      parsed.userInfo.isNotEmpty ||
      parsed.path.isNotEmpty ||
      parsed.hasQuery ||
      parsed.hasFragment) {
    return null;
  }
  return Uri(scheme: 'https', host: parsed.host);
}

/// Địa chỉ đăng nhập IDE: tên miền riêng do IDE cấp, không được trùng host
/// nhúng (`ide.<domain>`) hay tên miền chat.
Uri? _ideWebAuthBaseUriOrNull(Object? value, String domain) {
  if (value is! String || domain.isEmpty) return null;
  final parsed = Uri.tryParse(value);
  if (parsed == null ||
      parsed.scheme != 'https' ||
      parsed.host.isEmpty ||
      parsed.port != 443 ||
      parsed.userInfo.isNotEmpty ||
      (parsed.path.isNotEmpty && parsed.path != '/') ||
      parsed.hasQuery ||
      parsed.hasFragment) {
    return null;
  }
  final host = parsed.host.toLowerCase();
  // Chỉ tên miền ASCII thường, không dấu chấm cuối (`x.` cùng host với `x`).
  if (!_plainHostPattern.hasMatch(host) ||
      host == domain ||
      host == 'ide.$domain') {
    return null;
  }
  return Uri(scheme: 'https', host: host);
}

/// Địa chỉ web của tiện ích ngoài (AutoSocial) mở trong WebView: chỉ https, tên
/// miền ASCII thường, không tài khoản / query / fragment / đoạn `..`, không trùng
/// tên miền chat, host nhúng IDE hay [reservedHosts] (khác origin với trang của
/// chat). Trả về dạng chuẩn không có "/" cuối; sai thì null (trường tuỳ chọn).
Uri? _workAppWebUriOrNull(
  Object? value,
  String domain, {
  Set<String> reservedHosts = const {},
}) {
  if (value is! String || domain.isEmpty) return null;
  // `Uri.parse` tự gộp `..` / `.`: kiểm trên chuỗi gốc (cả dạng mã hoá `%2e`)
  // để địa chỉ lạ bị bỏ hẳn như phía máy chủ, không lặng lẽ thành địa chỉ khác.
  if (_dotSegmentPattern.hasMatch(value)) return null;
  final parsed = Uri.tryParse(value.trim());
  if (parsed == null ||
      parsed.scheme != 'https' ||
      parsed.host.isEmpty ||
      parsed.userInfo.isNotEmpty ||
      parsed.hasQuery ||
      parsed.hasFragment) {
    return null;
  }
  final host = parsed.host.toLowerCase();
  if (!_plainHostPattern.hasMatch(host) ||
      host == domain ||
      host == 'ide.$domain' ||
      reservedHosts.contains(host)) {
    return null;
  }
  final segments = parsed.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.any((s) => s == '.' || s == '..')) return null;
  return Uri(
    scheme: 'https',
    host: host,
    port: parsed.port == 443 ? null : parsed.port,
    pathSegments: segments.isEmpty ? null : segments,
  );
}

final _dotSegmentPattern = RegExp(
  r'/\.{1,2}(?:[/?#]|$)|%2e',
  caseSensitive: false,
);

final _plainHostPattern = RegExp(
  r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
);

Uri _wsRuntimeUri(String value, Uri requestedServer) {
  final parsed = parseSelfHostedWebSocketUri(value);
  final expectedScheme = requestedServer.scheme == 'https' ? 'wss' : 'ws';
  final expectedPort = requestedServer.hasPort
      ? requestedServer.port
      : requestedServer.scheme == 'https'
      ? 443
      : 80;
  final actualPort = parsed.hasPort
      ? parsed.port
      : parsed.scheme == 'wss'
      ? 443
      : 80;
  if (parsed.scheme != expectedScheme ||
      parsed.host.toLowerCase() != requestedServer.host.toLowerCase() ||
      actualPort != expectedPort) {
    throw StateError(
      tr(
        'WebSocket URL không cùng origin với instance.',
        'The WebSocket URL is not on the same origin as the instance.',
      ),
    );
  }
  return parsed;
}

Uri _defaultWsUri(Uri server) {
  return Uri(
    scheme: server.scheme == 'https' ? 'wss' : 'ws',
    host: server.host,
    port: server.hasPort ? server.port : null,
    path: '/ws',
  );
}

bool _isLocalHost(String host) => isLoopbackDevServerHost(host);

Map<String, Object?> _jsonMap(Object? value) {
  if (value is! Map) {
    return const {};
  }
  return value.map((key, item) => MapEntry(key.toString(), item));
}

String _text(Object? value) {
  return value is String ? value.trim() : '';
}
