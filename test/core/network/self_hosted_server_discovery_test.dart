import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/core/network/self_hosted_server_discovery.dart';

void main() {
  test('parses a ready self-hosted discovery runtime', () {
    final discovery = SelfHostedServerDiscovery.fromApiResponse(
      payload: _payload(),
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );

    expect(discovery.domain, 'chat.company.example');
    expect(discovery.name, 'Company Chat');
    expect(discovery.apiBaseUri, Uri.parse('https://chat.company.example'));
    expect(discovery.wsBaseUri, Uri.parse('wss://chat.company.example/ws'));
    expect(
      discovery.logoUrl,
      'https://chat.company.example/branding/company-logo.png',
    );
    expect(discovery.canRegister, isTrue);
  });

  test('internal VPSTTT modules only on chat.vpsttt.com internal zone', () {
    SelfHostedServerDiscovery parse(String domain, String? kind) {
      return SelfHostedServerDiscovery.fromApiResponse(
        payload: _payload(
          domain: domain,
          apiBaseUrl: 'https://$domain',
          wsBaseUrl: 'wss://$domain/ws',
          zoneKind: kind,
        ),
        requestedServer: Uri.parse('https://$domain'),
        mobileVersion: '1.2.0',
      );
    }

    final internal = parse('chat.vpsttt.com', 'vpsttt_internal');
    expect(internal.zoneKind, 'vpsttt_internal');
    expect(internal.vpstttInternalModules, isTrue);
    expect(internal.automationEnabled, isTrue);

    // Khách tự host bật automation trên server của họ vẫn không có module nội bộ.
    expect(
      parse('chat.company.example', 'dedicated').automationEnabled,
      isFalse,
    );
    expect(
      parse('chat.company.example', 'vpsttt_internal').automationEnabled,
      isFalse,
    );
    // Server cũ không trả kind: mặc định tắt.
    expect(parse('chat.vpsttt.com', null).automationEnabled, isFalse);

    // Snapshot lưu trên máy giữ nguyên zone kind.
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: internal.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.zoneKind, 'vpsttt_internal');
    expect(restored.automationEnabled, isTrue);
  });

  test(
    'admin_base_url: chỉ nhận cùng origin, sai thì bỏ (không hỏng discovery)',
    () {
      SelfHostedServerDiscovery parse(String? adminBaseUrl) {
        return SelfHostedServerDiscovery.fromApiResponse(
          payload: _payload(adminBaseUrl: adminBaseUrl),
          requestedServer: Uri.parse('https://chat.company.example'),
          mobileVersion: '1.2.0',
        );
      }

      final ok = parse('https://chat.company.example/admin');
      expect(ok.adminBaseUri, Uri.parse('https://chat.company.example/admin'));
      // Bản lưu trên máy giữ nguyên (lưu payload gốc, đọc lại khi mở app).
      expect(
        SelfHostedServerDiscovery.fromStorageSnapshot(
          encodedSnapshot: ok.toStorageSnapshot(),
          mobileVersion: '1.2.0',
        ).adminBaseUri,
        Uri.parse('https://chat.company.example/admin'),
      );
      expect(parse(null).adminBaseUri, isNull);
      expect(parse('').adminBaseUri, isNull);
      expect(parse('https://evil.example/admin').adminBaseUri, isNull);
      expect(
        parse('https://chat.company.example:8443/admin').adminBaseUri,
        isNull,
      );
      expect(parse('http://chat.company.example/admin').adminBaseUri, isNull);
      expect(
        parse('https://chat.company.example/admin?x=1').adminBaseUri,
        isNull,
      );
      expect(parse('javascript:alert(1)').adminBaseUri, isNull);
    },
  );

  test('rejects a runtime URL on another host', () {
    expect(
      () => SelfHostedServerDiscovery.fromApiResponse(
        payload: _payload(apiBaseUrl: 'https://attacker.example'),
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      ),
      throwsStateError,
    );
    expect(
      () => SelfHostedServerDiscovery.fromApiResponse(
        payload: _payload(
          domain: 'chat.example',
          apiBaseUrl: 'https://chat.example:8443',
          wsBaseUrl: 'wss://chat.example/ws',
        ),
        requestedServer: Uri.parse('https://chat.example:8443'),
        mobileVersion: '1.0.0',
      ),
      throwsStateError,
    );
  });

  test('rejects runtime URLs on a different port of the same host', () {
    expect(
      () => SelfHostedServerDiscovery.fromApiResponse(
        payload: _payload(
          domain: 'chat.example',
          apiBaseUrl: 'https://chat.example',
          wsBaseUrl: 'wss://chat.example/ws',
        ),
        requestedServer: Uri.parse('https://chat.example:8443'),
        mobileVersion: '1.0.0',
      ),
      throwsStateError,
    );
  });

  test('uses the requested local runtime for development', () {
    final discovery = SelfHostedServerDiscovery.fromApiResponse(
      payload: _payload(
        domain: 'localhost',
        apiBaseUrl: 'https://localhost',
        wsBaseUrl: 'wss://localhost/ws',
      ),
      requestedServer: Uri.parse('http://localhost:8080'),
      mobileVersion: '1.2.0',
    );

    expect(discovery.apiBaseUri, Uri.parse('http://localhost:8080'));
    expect(discovery.wsBaseUri, Uri.parse('ws://localhost:8080/ws'));
  });

  test('rejects a compatible instance when chat is disabled', () {
    expect(
      () => SelfHostedServerDiscovery.fromApiResponse(
        payload: _payload(chat: false),
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      ),
      throwsStateError,
    );
  });

  test('capability approvals: thiếu = false, bật thì giữ qua snapshot', () {
    Map<String, Object?> payloadWith(bool? approvals) {
      final payload = _payload(files: true, calls: true);
      final discovery =
          (payload['data']! as Map<String, Object?>)['discovery']!
              as Map<String, Object?>;
      final capabilities = discovery['capabilities']! as Map<String, Object?>;
      capabilities.remove('approvals');
      if (approvals != null) capabilities['approvals'] = approvals;
      return payload;
    }

    SelfHostedServerDiscovery parse(bool? approvals) =>
        SelfHostedServerDiscovery.fromApiResponse(
          payload: payloadWith(approvals),
          requestedServer: Uri.parse('https://chat.company.example'),
          mobileVersion: '1.2.0',
        );

    expect(parse(null).capabilities.approvals, isFalse);
    expect(parse(false).capabilities.approvals, isFalse);
    final enabled = parse(true);
    expect(enabled.capabilities.approvals, isTrue);
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: enabled.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.capabilities.approvals, isTrue);
  });

  test(
    'capability omnichannel_inbox: thiếu = false, bật thì giữ qua snapshot',
    () {
      SelfHostedServerDiscovery parse(bool? value) {
        final payload = _payload(files: true, calls: true);
        final discovery =
            (payload['data']! as Map<String, Object?>)['discovery']!
                as Map<String, Object?>;
        final capabilities = discovery['capabilities']! as Map<String, Object?>;
        capabilities.remove('omnichannel_inbox');
        if (value != null) capabilities['omnichannel_inbox'] = value;
        return SelfHostedServerDiscovery.fromApiResponse(
          payload: payload,
          requestedServer: Uri.parse('https://chat.company.example'),
          mobileVersion: '1.2.0',
        );
      }

      expect(parse(null).capabilities.omnichannelInbox, isFalse);
      expect(parse(false).capabilities.omnichannelInbox, isFalse);
      final enabled = parse(true);
      expect(enabled.capabilities.omnichannelInbox, isTrue);
      final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
        encodedSnapshot: enabled.toStorageSnapshot(),
        mobileVersion: '1.2.0',
      );
      expect(restored.capabilities.omnichannelInbox, isTrue);
    },
  );

  test('capabilities livekit / group_calls: thiếu = false, bật thì giữ', () {
    SelfHostedServerDiscovery parse(Map<String, Object?> extra) {
      final payload = _payload(files: true, calls: true);
      final discovery =
          (payload['data']! as Map<String, Object?>)['discovery']!
              as Map<String, Object?>;
      discovery['capabilities'] = <String, Object?>{
        ...(discovery['capabilities']! as Map<String, Object?>),
        ...extra,
      };
      return SelfHostedServerDiscovery.fromApiResponse(
        payload: payload,
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      );
    }

    final off = parse(const {});
    expect(off.capabilities.livekit, isFalse);
    expect(off.capabilities.groupCalls, isFalse);
    final on = parse(const {'livekit': true, 'group_calls': true});
    expect(on.capabilities.livekit, isTrue);
    expect(on.capabilities.groupCalls, isTrue);
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: on.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.capabilities.livekit, isTrue);
    expect(restored.capabilities.groupCalls, isTrue);
  });

  test('restores every capability from a validated cold-start snapshot', () {
    final discovery = SelfHostedServerDiscovery.fromApiResponse(
      payload: _payload(files: false, calls: false),
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );

    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: discovery.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );

    expect(restored.instanceId, discovery.instanceId);
    expect(restored.instanceScope, discovery.instanceScope);
    expect(restored.capabilities.files, isFalse);
    expect(restored.capabilities.calls, isFalse);
    expect(restored.capabilities.moderation, isTrue);
    expect(restored.capabilities.legalAcceptance, isTrue);
  });

  test('notice_bot capability is read and survives the snapshot', () {
    final payload = _payload();
    final discovery =
        (payload['data']! as Map<String, Object?>)['discovery']!
            as Map<String, Object?>;
    final parsedOld = SelfHostedServerDiscovery.fromApiResponse(
      payload: payload,
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );
    expect(parsedOld.capabilities.noticeBot, isFalse);

    (discovery['capabilities']! as Map<String, Object?>)['notice_bot'] = true;
    final parsed = SelfHostedServerDiscovery.fromApiResponse(
      payload: payload,
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );
    expect(parsed.capabilities.noticeBot, isTrue);
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: parsed.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.capabilities.noticeBot, isTrue);
  });

  test('work_hub và read_receipts được đọc và giữ trong bản lưu', () {
    final payload = _payload();
    final discovery =
        (payload['data']! as Map<String, Object?>)['discovery']!
            as Map<String, Object?>;
    final old = SelfHostedServerDiscovery.fromApiResponse(
      payload: payload,
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );
    expect(old.capabilities.workHub, isFalse);
    expect(old.capabilities.readReceipts, isFalse);

    final caps = discovery['capabilities']! as Map<String, Object?>;
    caps['work_hub'] = true;
    caps['read_receipts'] = true;
    final parsed = SelfHostedServerDiscovery.fromApiResponse(
      payload: payload,
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );
    expect(parsed.capabilities.workHub, isTrue);
    expect(parsed.capabilities.readReceipts, isTrue);
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: parsed.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.capabilities.workHub, isTrue);
    expect(restored.capabilities.readReceipts, isTrue);
  });

  test(
    'group_management và call_history: thiếu = tắt, có thì giữ trong bản lưu',
    () {
      final payload = _payload();
      final discovery =
          (payload['data']! as Map<String, Object?>)['discovery']!
              as Map<String, Object?>;
      final old = SelfHostedServerDiscovery.fromApiResponse(
        payload: payload,
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      );
      expect(old.capabilities.groupManagement, isFalse);
      expect(old.capabilities.callHistory, isFalse);

      final caps = discovery['capabilities']! as Map<String, Object?>;
      caps['group_management'] = true;
      caps['call_history'] = true;
      final parsed = SelfHostedServerDiscovery.fromApiResponse(
        payload: payload,
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      );
      expect(parsed.capabilities.groupManagement, isTrue);
      expect(parsed.capabilities.callHistory, isTrue);
      final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
        encodedSnapshot: parsed.toStorageSnapshot(),
        mobileVersion: '1.2.0',
      );
      expect(restored.capabilities.groupManagement, isTrue);
      expect(restored.capabilities.callHistory, isTrue);
    },
  );

  test(
    'client_errors và announcements: mặc định tắt, đọc và giữ trong bản lưu',
    () {
      final payload = _payload();
      final discovery =
          (payload['data']! as Map<String, Object?>)['discovery']!
              as Map<String, Object?>;
      final old = SelfHostedServerDiscovery.fromApiResponse(
        payload: payload,
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      );
      expect(old.capabilities.clientErrors, isFalse);
      expect(old.capabilities.announcements, isFalse);

      final caps = discovery['capabilities']! as Map<String, Object?>;
      caps['client_errors'] = true;
      caps['announcements'] = true;
      final parsed = SelfHostedServerDiscovery.fromApiResponse(
        payload: payload,
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      );
      expect(parsed.capabilities.clientErrors, isTrue);
      expect(parsed.capabilities.announcements, isTrue);
      final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
        encodedSnapshot: parsed.toStorageSnapshot(),
        mobileVersion: '1.2.0',
      );
      expect(restored.capabilities.clientErrors, isTrue);
      expect(restored.capabilities.announcements, isTrue);
    },
  );

  test('máy chủ cũ còn gửi cờ ide (IDE native đã gỡ): bỏ qua êm', () {
    final payload = _payload();
    final discovery =
        (payload['data']! as Map<String, Object?>)['discovery']!
            as Map<String, Object?>;
    (discovery['capabilities']! as Map<String, Object?>)['ide'] = true;
    final parsed = SelfHostedServerDiscovery.fromApiResponse(
      payload: payload,
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );
    expect(parsed.capabilities.toJson().containsKey('ide'), isFalse);
    expect(parsed.capabilities.ideWeb, isFalse);
    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: parsed.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );
    expect(restored.capabilities.toJson().containsKey('ide'), isFalse);
  });

  test('cold-start snapshot keeps account, privacy and session policy', () {
    final payload = _payload();
    final discovery =
        (payload['data']! as Map<String, Object?>)['discovery']!
            as Map<String, Object?>;
    (discovery['capabilities']! as Map<String, Object?>).addAll(<String, bool>{
      'rich_cards_v2': true,
      'secret_messages': true,
      'mfa': true,
      'qr_login': true,
      'device_approval': true,
      'email_verification': true,
    });
    discovery['privacy_policy'] = {
      'idle_lock_minutes': 15,
      'secret_message_ttl_hours': 6,
      'reveal_requires_reauth': false,
    };
    discovery['session_policy'] = {
      'max_session_age_hours': 720,
      'relogin_after_hours': 168,
      'device_approval_mode': 'required',
    };
    final live = SelfHostedServerDiscovery.fromApiResponse(
      payload: payload,
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );

    final restored = SelfHostedServerDiscovery.fromStorageSnapshot(
      encodedSnapshot: live.toStorageSnapshot(),
      mobileVersion: '1.2.0',
    );

    expect(restored.capabilities.qrLogin, isTrue);
    expect(restored.capabilities.deviceApproval, isTrue);
    expect(restored.capabilities.emailVerification, isTrue);
    expect(restored.capabilities.richCardsV2, isTrue);
    expect(restored.capabilities.secretMessages, isTrue);
    expect(restored.capabilities.mfa, isTrue);
    expect(restored.privacyPolicy.idleLockMinutes, 15);
    expect(restored.privacyPolicy.secretMessageTtlHours, 6);
    expect(restored.privacyPolicy.revealRequiresReauth, isFalse);
    expect(restored.sessionPolicy.toJson(), live.sessionPolicy.toJson());
    expect(restored.sessionPolicy.maxSessionAgeHours, 720);
    expect(
      live.privacyPolicy.toJson().keys,
      isNot(contains('qr_login')),
      reason: 'cờ đăng nhập thuộc capabilities, không thuộc privacy_policy',
    );
  });

  test('rejects discovery missing a mandatory safety capability', () {
    final payload = _payload();
    final discovery =
        (payload['data']! as Map<String, Object?>)['discovery']!
            as Map<String, Object?>;
    final capabilities = discovery['capabilities']! as Map<String, Object?>;
    capabilities.remove('reporting');

    expect(
      () => SelfHostedServerDiscovery.fromApiResponse(
        payload: payload,
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      ),
      throwsStateError,
    );
  });

  test('stale snapshot cannot override a stricter live mobile minimum', () {
    final cached = SelfHostedServerDiscovery.fromApiResponse(
      payload: _payload(minimumMobileVersion: '1.0.0'),
      requestedServer: Uri.parse('https://chat.company.example'),
      mobileVersion: '1.2.0',
    );
    expect(
      SelfHostedServerDiscovery.fromStorageSnapshot(
        encodedSnapshot: cached.toStorageSnapshot(),
        mobileVersion: '1.2.0',
      ).instanceId,
      cached.instanceId,
    );

    expect(
      () => SelfHostedServerDiscovery.fromApiResponse(
        payload: _payload(minimumMobileVersion: '2.0.0'),
        requestedServer: Uri.parse('https://chat.company.example'),
        mobileVersion: '1.2.0',
      ),
      throwsStateError,
    );
  });
}

Map<String, Object?> _payload({
  String domain = 'chat.company.example',
  String apiBaseUrl = 'https://chat.company.example',
  String wsBaseUrl = 'wss://chat.company.example/ws',
  bool chat = true,
  bool files = true,
  bool calls = true,
  String minimumMobileVersion = '1.1.0',
  String? zoneKind,
  bool automation = true,
  String? adminBaseUrl,
}) {
  return {
    'data': {
      'discovery': {
        'version': '1',
        'instance_id': '11111111-1111-4111-8111-111111111111',
        'domain': domain,
        'zone': {
          'name': 'Company Chat',
          'status': 'active',
          'registration_mode': 'open',
          'kind': ?zoneKind,
        },
        'runtime': {
          'app_name': 'Company Chat',
          'logo_url': '/branding/company-logo.png',
          'app_version': 'self-hosted',
          'server_version': 'self-hosted',
          'api_contract_version': 1,
          'minimum_supported_mobile_version': minimumMobileVersion,
          'api_base_url': apiBaseUrl,
          'ws_base_url': wsBaseUrl,
          'admin_base_url': ?adminBaseUrl,
        },
        'capabilities': {
          'self_hosted': true,
          'chat': chat,
          'files': files,
          'calls': calls,
          'bots': true,
          'automation': automation,
          'moderation': true,
          'reporting': true,
          'blocking': true,
          'account_deletion': true,
          'legal_acceptance': true,
        },
        'deployment': {'status': 'ready'},
      },
    },
  };
}
