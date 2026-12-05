import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/flavor/app_config.dart';
import '../../../../app/providers/foundation_providers.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/network/self_hosted_server_discovery.dart';
import '../../../../core/network/self_hosted_server_discovery_client.dart';
import '../../../../core/result/result.dart';
import '../../../../core/security/instance_session_mutation_lock.dart';
import '../../../../core/security/secure_key_value_store.dart';
import '../../../../core/security/server_account_registry.dart';
import '../../../../l10n/app_strings.dart';
import '../../application/use_cases/email_verification_use_cases.dart';
import '../../application/use_cases/login_mfa_use_cases.dart';
import '../../application/use_cases/login_use_case.dart';
import '../../application/use_cases/register_use_case.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/email_verification.dart';
import '../../domain/entities/legal_document_versions.dart';
import '../../domain/entities/login_mfa.dart';
import '../../domain/entities/oidc_provider.dart';
import 'auth_flow_providers.dart';

enum AuthFormMode { login, register }

enum LegalDocumentsStatus { idle, loading, ready, error }

typedef ServerConnector =
    Future<SelfHostedServerDiscovery> Function(String domain);

final serverConnectorProvider = Provider<ServerConnector>((ref) {
  final discoveryClient = ref.read(selfHostedServerDiscoveryClientProvider);
  return (domain) => _connectToServer(ref, discoveryClient, domain);
});

final loginControllerProvider =
    StateNotifierProvider.autoDispose<LoginController, LoginState>((ref) {
      final activeServer = ref.read(activeServerUriProvider);
      final activeDiscovery = ref.read(activeServerDiscoveryProvider);
      final oidc = ref.read(oidcLoginUseCaseProvider);
      final config = ref.read(appConfigProvider);
      final notice = ref.read(loginNoticeProvider);
      final prefill = ref.read(loginPrefillProvider);
      final controller = LoginController(
        initialServer: activeDiscovery == null
            ? prefill?.domain?.trim() ?? ''
            : _serverInputFromUri(activeServer),
        initialDiscovery: activeDiscovery,
        initialNotice: notice?.message,
        initialInviteToken: prefill?.inviteToken,
        loadRememberedIdentifier: () async {
          final scope = ref.read(activeServerDiscoveryProvider)?.instanceScope;
          if (scope == null) return null;
          return ref
              .read(serverAccountRegistryProvider)
              .loginIdentifierFor(scope);
        },
        rememberIdentifier: (identifier) async {
          final scope = ref.read(activeServerDiscoveryProvider)?.instanceScope;
          if (scope == null) return;
          await ref
              .read(serverAccountRegistryProvider)
              .rememberLoginIdentifier(
                instanceScope: scope,
                identifier: identifier,
              );
        },
        connectToServer: ref.read(serverConnectorProvider),
        login: (command) => ref.read(loginUseCaseProvider).execute(command),
        register: (command) =>
            ref.read(registerUseCaseProvider).execute(command),
        loadLegalDocumentVersions: () =>
            ref.read(loadLegalDocumentVersionsUseCaseProvider).execute(),
        oidcProviders: oidc.providers,
        oidcStart: ({required domain, required providerId}) =>
            oidc.start(domain: domain, providerId: providerId),
        oidcComplete:
            ({
              required code,
              required domain,
              required instanceScopeId,
              required attemptId,
              required remember,
            }) => oidc.complete(
              code: code,
              domain: domain,
              instanceScopeId: instanceScopeId,
              attemptId: attemptId,
              remember: remember,
            ),
        openExternalUrl: (uri) =>
            ref.read(externalUrlLauncherProvider).open(uri.toString()),
        recentServers: () => ref.read(serverAccountRegistryProvider).list(),
        hasStoredSession: () async {
          final repository = ref.read(authTokenRepositoryProvider);
          final guard = await repository.captureMutationGuard();
          if (guard == null) return false;
          final token = await repository.readAccessTokenIfCurrent(guard);
          return token?.trim().isNotEmpty == true &&
              await repository.isMutationGuardCurrent(guard);
        },
        expectedTermsVersion: config.termsVersion,
        expectedPrivacyVersion: config.privacyPolicyVersion,
      );
      if (notice != null) {
        // Chỉ hiện một lần cho lần về màn đăng nhập này.
        Future<void>.microtask(
          () => ref.read(loginNoticeProvider.notifier).state = null,
        );
      }
      ref.listen<LoginPrefill?>(loginPrefillProvider, (_, next) {
        if (next != null) controller.applyPrefill(next);
      });
      Future<void>.microtask(controller.loadRecentServers);
      if (activeDiscovery != null) {
        Future<void>.microtask(controller.resumeStoredSession);
        Future<void>.microtask(controller.refreshLegalDocumentVersions);
        Future<void>.microtask(controller.loadRememberedIdentifier);
      }
      if (activeDiscovery?.capabilities.sso == true) {
        Future<void>.microtask(controller.loadOidcProviders);
      }
      return controller;
    });

final class LoginState {
  const LoginState({
    this.mode = AuthFormMode.login,
    this.displayName = '',
    this.email = '',
    this.username = '',
    this.inviteToken = '',
    this.domain = '',
    this.identifier = '',
    this.password = '',
    this.confirmPassword = '',
    this.legalAccepted = false,
    this.legalDocumentsStatus = LegalDocumentsStatus.idle,
    this.legalDocumentVersions,
    this.legalDocumentsError,
    this.remember = true,
    this.showPassword = false,
    this.showConfirmPassword = false,
    this.isLoading = false,
    this.oidcProviders = const [],
    this.loadingOidcProviderId,
    this.recentServers = const [],
    this.errorMessage,
    this.succeeded = false,
    this.serverConnected = false,
    this.serverName,
    this.logoUrl,
    this.registrationMode,
    this.noticeMessage,
    this.prefillRevision = 0,
    this.requiresDeviceApproval = false,
    this.emailVerification,
    this.mfaChallenge,
    this.mfaIdentifier,
  });

  final AuthFormMode mode;
  final String displayName;
  final String email;
  final String username;
  final String inviteToken;
  final String domain;
  final String identifier;
  final String password;
  final String confirmPassword;
  final bool legalAccepted;
  final LegalDocumentsStatus legalDocumentsStatus;
  final LegalDocumentVersions? legalDocumentVersions;
  final String? legalDocumentsError;
  final bool remember;
  final bool showPassword;
  final bool showConfirmPassword;
  final bool isLoading;
  final List<OidcProvider> oidcProviders;
  final String? loadingOidcProviderId;
  final List<ServerAccountSummary> recentServers;
  final String? errorMessage;
  final bool succeeded;
  final bool serverConnected;
  final String? serverName;
  final String? logoUrl;
  final String? registrationMode;

  /// Lý do vừa bị đưa về đăng nhập (phiên bị thu hồi, phải đăng nhập lại...).
  final String? noticeMessage;

  /// Tăng khi điền sẵn dữ liệu để ô nhập dựng lại với giá trị mới.
  final int prefillRevision;

  /// Đăng nhập thành công nhưng phiên đang chờ duyệt thiết bị (2.3).
  final bool requiresDeviceApproval;

  /// Máy chủ yêu cầu nhập mã xác minh email (2.6); giao diện mở màn nhập mã.
  final EmailVerificationTicket? emailVerification;

  /// Tài khoản bật xác thực hai lớp: giao diện mở màn nhập mã.
  final LoginMfaChallenge? mfaChallenge;

  /// Email / username vừa nhập của lượt [mfaChallenge] (để hiện trên màn nhập
  /// mã); null khi lượt đến từ SSO.
  final String? mfaIdentifier;

  bool get isLogin => mode == AuthFormMode.login;

  bool get canSubmit {
    if (isLoading || !serverConnected) {
      return false;
    }
    if (isLogin) {
      return identifier.trim().isNotEmpty && password.trim().isNotEmpty;
    }
    return displayName.trim().isNotEmpty &&
        email.trim().isNotEmpty &&
        username.trim().isNotEmpty &&
        password.trim().isNotEmpty &&
        confirmPassword.trim().isNotEmpty &&
        legalDocumentsStatus == LegalDocumentsStatus.ready &&
        legalDocumentVersions?.isComplete == true &&
        legalAccepted;
  }

  bool get canConnectServer => !isLoading && domain.trim().isNotEmpty;

  LoginState copyWith({
    AuthFormMode? mode,
    String? displayName,
    String? email,
    String? username,
    String? inviteToken,
    String? domain,
    String? identifier,
    String? password,
    String? confirmPassword,
    bool? legalAccepted,
    LegalDocumentsStatus? legalDocumentsStatus,
    LegalDocumentVersions? legalDocumentVersions,
    bool clearLegalDocumentVersions = false,
    String? legalDocumentsError,
    bool clearLegalDocumentsError = false,
    bool? remember,
    bool? showPassword,
    bool? showConfirmPassword,
    bool? isLoading,
    List<OidcProvider>? oidcProviders,
    String? loadingOidcProviderId,
    bool clearOidcLoading = false,
    List<ServerAccountSummary>? recentServers,
    String? errorMessage,
    bool clearError = false,
    bool? succeeded,
    bool? serverConnected,
    String? serverName,
    String? logoUrl,
    String? registrationMode,
    bool clearServer = false,
    String? noticeMessage,
    bool clearNotice = false,
    int? prefillRevision,
    bool? requiresDeviceApproval,
    EmailVerificationTicket? emailVerification,
    bool clearEmailVerification = false,
    LoginMfaChallenge? mfaChallenge,
    String? mfaIdentifier,
    bool clearMfaChallenge = false,
  }) {
    return LoginState(
      noticeMessage: clearNotice ? null : noticeMessage ?? this.noticeMessage,
      prefillRevision: prefillRevision ?? this.prefillRevision,
      requiresDeviceApproval:
          requiresDeviceApproval ?? this.requiresDeviceApproval,
      emailVerification: clearEmailVerification
          ? null
          : emailVerification ?? this.emailVerification,
      mfaChallenge: clearMfaChallenge
          ? null
          : mfaChallenge ?? this.mfaChallenge,
      mfaIdentifier: clearMfaChallenge
          ? null
          : mfaIdentifier ?? this.mfaIdentifier,
      mode: mode ?? this.mode,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      username: username ?? this.username,
      inviteToken: inviteToken ?? this.inviteToken,
      domain: domain ?? this.domain,
      identifier: identifier ?? this.identifier,
      password: password ?? this.password,
      confirmPassword: confirmPassword ?? this.confirmPassword,
      legalAccepted: legalAccepted ?? this.legalAccepted,
      legalDocumentsStatus: legalDocumentsStatus ?? this.legalDocumentsStatus,
      legalDocumentVersions: clearLegalDocumentVersions
          ? null
          : legalDocumentVersions ?? this.legalDocumentVersions,
      legalDocumentsError: clearLegalDocumentsError
          ? null
          : legalDocumentsError ?? this.legalDocumentsError,
      remember: remember ?? this.remember,
      showPassword: showPassword ?? this.showPassword,
      showConfirmPassword: showConfirmPassword ?? this.showConfirmPassword,
      isLoading: isLoading ?? this.isLoading,
      oidcProviders: oidcProviders ?? this.oidcProviders,
      loadingOidcProviderId: clearOidcLoading
          ? null
          : loadingOidcProviderId ?? this.loadingOidcProviderId,
      recentServers: recentServers ?? this.recentServers,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      succeeded: succeeded ?? this.succeeded,
      serverConnected: serverConnected ?? this.serverConnected,
      serverName: clearServer ? null : serverName ?? this.serverName,
      logoUrl: clearServer ? null : logoUrl ?? this.logoUrl,
      registrationMode: clearServer
          ? null
          : registrationMode ?? this.registrationMode,
    );
  }
}

final class LoginController extends StateNotifier<LoginState> {
  LoginController({
    required String initialServer,
    SelfHostedServerDiscovery? initialDiscovery,
    required Future<SelfHostedServerDiscovery> Function(String domain)
    connectToServer,
    required Future<Result<AuthSession>> Function(LoginCommand command) login,
    required Future<Result<AuthSession>> Function(RegisterCommand command)
    register,
    required Future<Result<LegalDocumentVersions>> Function()
    loadLegalDocumentVersions,
    required Future<Result<List<OidcProvider>>> Function(String domain)
    oidcProviders,
    required Future<Result<Uri>> Function({
      required String domain,
      required String providerId,
    })
    oidcStart,
    required Future<Result<AuthSession>> Function({
      required String code,
      required String domain,
      required String instanceScopeId,
      required String attemptId,
      required bool remember,
    })
    oidcComplete,
    required Future<bool> Function(Uri uri) openExternalUrl,
    required Future<List<ServerAccountSummary>> Function() recentServers,
    required Future<bool> Function() hasStoredSession,
    required String expectedTermsVersion,
    required String expectedPrivacyVersion,
    String? initialNotice,
    String? initialInviteToken,
    Future<String?> Function()? loadRememberedIdentifier,
    Future<void> Function(String identifier)? rememberIdentifier,
  }) : _connectToServer = connectToServer,
       _login = login,
       _register = register,
       _loadLegalDocumentVersions = loadLegalDocumentVersions,
       _oidcProviders = oidcProviders,
       _oidcStart = oidcStart,
       _oidcComplete = oidcComplete,
       _openExternalUrl = openExternalUrl,
       _recentServers = recentServers,
       _hasStoredSession = hasStoredSession,
       _expectedTermsVersion = expectedTermsVersion.trim(),
       _expectedPrivacyVersion = expectedPrivacyVersion.trim(),
       _loadRememberedIdentifier = loadRememberedIdentifier,
       _rememberIdentifier = rememberIdentifier,
       super(
         LoginState(
           domain: initialServer,
           serverConnected: initialDiscovery != null,
           serverName: initialDiscovery?.name,
           logoUrl: initialDiscovery?.logoUrl,
           registrationMode: initialDiscovery?.registrationMode,
           noticeMessage:
               initialNotice ??
               (_cleanInviteToken(initialInviteToken).isEmpty
                   ? null
                   : _inviteNotice),
           inviteToken: _cleanInviteToken(initialInviteToken),
         ),
       );

  final Future<String?> Function()? _loadRememberedIdentifier;
  final Future<void> Function(String identifier)? _rememberIdentifier;

  /// Điền sẵn email / username đăng nhập gần nhất của máy chủ này (2.8).
  Future<void> loadRememberedIdentifier() async {
    final load = _loadRememberedIdentifier;
    if (load == null || state.identifier.trim().isNotEmpty) return;
    String? identifier;
    try {
      identifier = (await load())?.trim();
    } on Object {
      identifier = null;
    }
    if (!mounted ||
        identifier == null ||
        identifier.isEmpty ||
        state.identifier.trim().isNotEmpty) {
      return;
    }
    state = state.copyWith(
      identifier: identifier,
      prefillRevision: state.prefillRevision + 1,
    );
  }

  /// Mở từ lời mời khi màn đăng nhập đang hiện: điền mã mời vào form đăng
  /// ký (người đã có tài khoản cứ đăng nhập), giữ thông báo lời mời.
  void applyPrefill(LoginPrefill prefill) {
    if (!mounted || state.isLoading) return;
    final token = _cleanInviteToken(prefill.inviteToken);
    final domain = prefill.domain?.trim() ?? '';
    state = state.copyWith(
      inviteToken: token.isEmpty ? null : token,
      domain: !state.serverConnected && domain.isNotEmpty ? domain : null,
      noticeMessage: token.isEmpty ? null : _inviteNotice,
      prefillRevision: state.prefillRevision + 1,
    );
  }

  void clearEmailVerification() {
    if (state.emailVerification != null) {
      state = state.copyWith(clearEmailVerification: true);
    }
  }

  void clearMfaChallenge() {
    if (state.mfaChallenge != null) {
      state = state.copyWith(clearMfaChallenge: true);
    }
  }

  /// Lỗi `MFA_REQUIRED` có lượt chờ hợp lệ: mở bước nhập mã thay vì báo lỗi.
  bool _openMfaStep(Failure failure, {String? identifier}) {
    final challenge = loginMfaChallengeOf(failure);
    if (challenge == null) return false;
    if (identifier != null) unawaited(_rememberLoginIdentifier(identifier));
    final shownIdentifier = identifier?.trim() ?? '';
    state = state
        .copyWith(clearMfaChallenge: true)
        .copyWith(
          isLoading: false,
          succeeded: false,
          clearError: true,
          clearOidcLoading: true,
          mfaChallenge: challenge,
          mfaIdentifier: shownIdentifier.isEmpty ? null : shownIdentifier,
        );
    return true;
  }

  Future<void> _rememberLoginIdentifier(String identifier) async {
    try {
      await _rememberIdentifier?.call(identifier);
    } on Object {
      // Chỉ để điền sẵn lần sau; lỗi lưu không ảnh hưởng đăng nhập.
    }
  }

  final Future<SelfHostedServerDiscovery> Function(String domain)
  _connectToServer;
  final Future<Result<AuthSession>> Function(LoginCommand command) _login;
  final Future<Result<AuthSession>> Function(RegisterCommand command) _register;
  final Future<Result<LegalDocumentVersions>> Function()
  _loadLegalDocumentVersions;
  final Future<Result<List<OidcProvider>>> Function(String domain)
  _oidcProviders;
  final Future<Result<Uri>> Function({
    required String domain,
    required String providerId,
  })
  _oidcStart;
  final Future<Result<AuthSession>> Function({
    required String code,
    required String domain,
    required String instanceScopeId,
    required String attemptId,
    required bool remember,
  })
  _oidcComplete;
  final Future<bool> Function(Uri uri) _openExternalUrl;
  final Future<List<ServerAccountSummary>> Function() _recentServers;
  final Future<bool> Function() _hasStoredSession;
  final String _expectedTermsVersion;
  final String _expectedPrivacyVersion;
  int _legalRequestGeneration = 0;
  bool _resumeStarted = false;

  Future<void> resumeStoredSession() async {
    if (_resumeStarted || !state.serverConnected || state.succeeded) return;
    _resumeStarted = true;
    state = state.copyWith(isLoading: true, clearError: true);
    var restored = false;
    try {
      restored = await _hasStoredSession();
    } on Object {
      restored = false;
    }
    if (!mounted) return;
    state = state.copyWith(isLoading: false, succeeded: restored);
  }

  void showLogin() => _setMode(AuthFormMode.login);
  void showRegister() {
    _setMode(AuthFormMode.register);
    if (state.serverConnected &&
        state.legalDocumentsStatus == LegalDocumentsStatus.idle) {
      unawaited(refreshLegalDocumentVersions());
    }
  }

  void _setMode(AuthFormMode mode) {
    if (state.mode == mode || state.isLoading) {
      return;
    }
    state = state.copyWith(
      mode: mode,
      legalAccepted: false,
      clearError: true,
      succeeded: false,
    );
  }

  void updateDisplayName(String value) {
    state = state.copyWith(
      displayName: value,
      clearError: true,
      succeeded: false,
    );
  }

  void updateEmail(String value) {
    state = state.copyWith(email: value, clearError: true, succeeded: false);
  }

  void updateUsername(String value) {
    state = state.copyWith(username: value, clearError: true, succeeded: false);
  }

  void updateInviteToken(String value) {
    state = state.copyWith(
      inviteToken: value,
      clearError: true,
      succeeded: false,
    );
  }

  void updateDomain(String value) {
    _legalRequestGeneration++;
    state = state.copyWith(
      domain: value,
      serverConnected: false,
      oidcProviders: const [],
      clearOidcLoading: true,
      clearError: true,
      succeeded: false,
      clearServer: true,
      legalAccepted: false,
      legalDocumentsStatus: LegalDocumentsStatus.idle,
      clearLegalDocumentVersions: true,
      clearLegalDocumentsError: true,
    );
  }

  Future<void> connectServer() async {
    if (!state.canConnectServer) {
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true, succeeded: false);
    try {
      final server = await _connectToServer(state.domain);
      state = state.copyWith(
        domain: server.apiBaseUri.host,
        isLoading: false,
        serverConnected: true,
        serverName: server.name,
        logoUrl: server.logoUrl,
        registrationMode: server.registrationMode,
        legalAccepted: false,
        legalDocumentsStatus: LegalDocumentsStatus.loading,
        clearLegalDocumentVersions: true,
        clearLegalDocumentsError: true,
      );
      await loadOidcProviders();
      await refreshLegalDocumentVersions();
      await loadRecentServers();
      await loadRememberedIdentifier();
      if (await _hasStoredSession()) {
        state = state.copyWith(succeeded: true);
      }
    } on Object catch (error) {
      state = state.copyWith(
        isLoading: false,
        serverConnected: false,
        errorMessage: _serverError(error),
        succeeded: false,
        clearServer: true,
        oidcProviders: const [],
        clearOidcLoading: true,
      );
    }
  }

  void changeServer() {
    if (state.isLoading) {
      return;
    }
    _legalRequestGeneration++;
    state = state.copyWith(
      mode: AuthFormMode.login,
      serverConnected: false,
      oidcProviders: const [],
      clearOidcLoading: true,
      clearError: true,
      succeeded: false,
      legalAccepted: false,
      legalDocumentsStatus: LegalDocumentsStatus.idle,
      clearLegalDocumentVersions: true,
      clearLegalDocumentsError: true,
    );
  }

  Future<void> loadRecentServers() async {
    final servers = await _recentServers();
    state = state.copyWith(recentServers: servers);
  }

  Future<void> selectRecentServer(ServerAccountSummary server) async {
    if (state.isLoading) {
      return;
    }
    updateDomain(server.baseUrl.toString());
    await connectServer();
  }

  void updateIdentifier(String value) {
    state = state.copyWith(
      identifier: value,
      clearError: true,
      succeeded: false,
    );
  }

  void updatePassword(String value) {
    state = state.copyWith(password: value, clearError: true, succeeded: false);
  }

  void updateConfirmPassword(String value) {
    state = state.copyWith(
      confirmPassword: value,
      clearError: true,
      succeeded: false,
    );
  }

  void updateLegalAcceptance(bool value) {
    state = state.copyWith(
      legalAccepted:
          value && state.legalDocumentsStatus == LegalDocumentsStatus.ready,
      clearError: true,
      succeeded: false,
    );
  }

  void updateRemember(bool value) {
    state = state.copyWith(remember: value, clearError: true);
  }

  void togglePasswordVisibility() {
    state = state.copyWith(showPassword: !state.showPassword);
  }

  void toggleConfirmPasswordVisibility() {
    state = state.copyWith(showConfirmPassword: !state.showConfirmPassword);
  }

  Future<void> submit() async {
    if (state.isLoading || !state.canSubmit) {
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true, succeeded: false);
    if (!state.isLogin &&
        state.registrationMode != 'open' &&
        !(state.registrationMode == 'invite_only' &&
            state.inviteToken.trim().isNotEmpty)) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: state.registrationMode == 'invite_only'
            ? tr(
                'Server ${state.serverName} chỉ nhận tài khoản qua lời mời.',
                'Server ${state.serverName} only accepts accounts through invitations.',
              )
            : tr(
                'Server ${state.serverName} đang đóng đăng ký tài khoản.',
                'Server ${state.serverName} is closed to new registrations.',
              ),
      );
      return;
    }
    final legalVersions = state.legalDocumentVersions;
    final result = state.isLogin
        ? await _login(
            LoginCommand(
              identifier: state.identifier,
              password: state.password,
              remember: state.remember,
            ),
          )
        : await _register(
            RegisterCommand(
              displayName: state.displayName,
              email: state.email,
              username: state.username,
              password: state.password,
              confirmPassword: state.confirmPassword,
              inviteToken: state.inviteToken,
              termsAccepted: state.legalAccepted,
              termsVersion: legalVersions?.termsVersion ?? '',
              privacyAccepted: state.legalAccepted,
              privacyVersion: legalVersions?.privacyVersion ?? '',
              // Registration has no remember toggle. Its explicit policy is a
              // durable session, matching the account-creation expectation.
              remember: true,
            ),
          );

    final identifier = state.isLogin ? state.identifier : state.email;
    switch (result) {
      case Success<AuthSession>(:final value):
        await _rememberLoginIdentifier(identifier);
        if (!mounted) return;
        state = state.copyWith(
          isLoading: false,
          succeeded: true,
          clearNotice: true,
          requiresDeviceApproval: value.isPendingApproval,
        );
      case FailureResult<AuthSession>(failure: final failure):
        _applyAuthFailure(failure, identifier: identifier);
    }
  }

  /// Lỗi đăng nhập / đăng ký có mã riêng của Lõi 2: cần xác minh email thì mở
  /// màn nhập mã, email ngoài tên miền cho phép thì báo rõ.
  void _applyAuthFailure(Failure failure, {required String identifier}) {
    if (_openMfaStep(failure, identifier: identifier)) return;
    if (failure.hasCode(EmailVerificationErrorCode.required)) {
      final ticket = EmailVerificationTicket.fromJson(failure.details);
      if (ticket != null) {
        unawaited(_rememberLoginIdentifier(identifier));
        state = state.copyWith(
          isLoading: false,
          succeeded: false,
          clearError: true,
          emailVerification: ticket,
        );
        return;
      }
    }
    state = state.copyWith(
      isLoading: false,
      errorMessage: failure.hasCode(EmailVerificationErrorCode.domainNotAllowed)
          ? emailDomainNotAllowedMessage(failure)
          : failure.message,
      succeeded: false,
    );
  }

  Future<void> loadOidcProviders() async {
    if (!state.serverConnected || state.domain.trim().isEmpty) {
      return;
    }
    final result = await _oidcProviders(state.domain);
    switch (result) {
      case Success<List<OidcProvider>>(:final value):
        state = state.copyWith(oidcProviders: value);
      case FailureResult<List<OidcProvider>>():
        state = state.copyWith(oidcProviders: const []);
    }
  }

  Future<void> refreshLegalDocumentVersions() async {
    if (!state.serverConnected) {
      return;
    }
    final generation = ++_legalRequestGeneration;
    final domain = state.domain.trim().toLowerCase();
    state = state.copyWith(
      legalAccepted: false,
      legalDocumentsStatus: LegalDocumentsStatus.loading,
      clearLegalDocumentVersions: true,
      clearLegalDocumentsError: true,
    );
    final result = await _loadLegalDocumentVersions();
    if (generation != _legalRequestGeneration ||
        !state.serverConnected ||
        state.domain.trim().toLowerCase() != domain) {
      return;
    }
    switch (result) {
      case Success<LegalDocumentVersions>(value: final versions)
          when versions.isComplete && _matchesPublisherVersions(versions):
        state = state.copyWith(
          legalDocumentsStatus: LegalDocumentsStatus.ready,
          legalDocumentVersions: versions,
          clearLegalDocumentsError: true,
        );
      case Success<LegalDocumentVersions>(value: final versions)
          when versions.isComplete:
        state = state.copyWith(
          legalDocumentsStatus: LegalDocumentsStatus.error,
          clearLegalDocumentVersions: true,
          legalDocumentsError: tr(
            'Phiên bản chính sách của máy chủ không tương thích với tài liệu '
                'được ứng dụng công bố. Không thể đăng ký an toàn.',
            'The server policy version is not compatible with the documents '
                'published by the app. Cannot register safely.',
          ),
        );
      case Success<LegalDocumentVersions>():
        state = state.copyWith(
          legalDocumentsStatus: LegalDocumentsStatus.error,
          clearLegalDocumentVersions: true,
          legalDocumentsError: tr(
            'Máy chủ chưa cung cấp đủ phiên bản tài liệu pháp lý.',
            'The server did not provide all legal document versions.',
          ),
        );
      case FailureResult<LegalDocumentVersions>(failure: final failure):
        state = state.copyWith(
          legalDocumentsStatus: LegalDocumentsStatus.error,
          clearLegalDocumentVersions: true,
          legalDocumentsError: failure.message,
        );
    }
  }

  bool _matchesPublisherVersions(LegalDocumentVersions versions) {
    return _expectedTermsVersion.isNotEmpty &&
        _expectedPrivacyVersion.isNotEmpty &&
        versions.termsVersion.trim() == _expectedTermsVersion &&
        versions.privacyVersion.trim() == _expectedPrivacyVersion;
  }

  Future<void> loginWithOidc(OidcProvider provider) async {
    if (state.isLoading || !state.serverConnected) {
      return;
    }
    state = state.copyWith(
      isLoading: true,
      loadingOidcProviderId: provider.id,
      clearError: true,
      succeeded: false,
    );
    final result = await _oidcStart(
      domain: state.domain,
      providerId: provider.id,
    );
    switch (result) {
      case Success<Uri>(:final value):
        final opened = await _openExternalUrl(value);
        state = state.copyWith(
          isLoading: false,
          clearOidcLoading: true,
          errorMessage: opened
              ? null
              : tr(
                  'Không thể mở trình duyệt để đăng nhập SSO.',
                  'Could not open the browser for SSO sign-in.',
                ),
          clearError: opened,
        );
      case FailureResult<Uri>(failure: final failure):
        state = state.copyWith(
          isLoading: false,
          clearOidcLoading: true,
          errorMessage: failure.message,
        );
    }
  }

  Future<void> handleDeepLink(Uri uri) async {
    if (uri.scheme.toLowerCase() != 'webtui' ||
        uri.host.toLowerCase() != 'oidc' ||
        uri.path != '/callback') {
      return;
    }
    final callbackDomain = uri.queryParameters['server']?.toLowerCase() ?? '';
    final activeDomain = _domainHost(state.domain);
    if (!state.serverConnected ||
        callbackDomain.isEmpty ||
        callbackDomain != activeDomain) {
      state = state.copyWith(
        errorMessage: tr(
          'Callback SSO không thuộc máy chủ đang kết nối.',
          'The SSO callback does not belong to the connected server.',
        ),
        isLoading: false,
        clearOidcLoading: true,
      );
      return;
    }
    final providerError = uri.queryParameters['error']?.trim();
    if (providerError != null && providerError.isNotEmpty) {
      state = state.copyWith(
        errorMessage: tr(
          'Nhà cung cấp SSO đã từ chối đăng nhập.',
          'The SSO provider rejected the sign-in.',
        ),
        isLoading: false,
        clearOidcLoading: true,
      );
      return;
    }
    final code = uri.queryParameters['oidc_code']?.trim() ?? '';
    final instanceScopeId = uri.queryParameters['instance_scope']?.trim() ?? '';
    final attemptId = uri.queryParameters['attempt']?.trim() ?? '';
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearOidcLoading: true,
    );
    final result = await _oidcComplete(
      code: code,
      domain: callbackDomain,
      instanceScopeId: instanceScopeId,
      attemptId: attemptId,
      remember: state.remember,
    );
    switch (result) {
      case Success<AuthSession>(:final value):
        state = state.copyWith(
          isLoading: false,
          succeeded: true,
          clearNotice: true,
          requiresDeviceApproval: value.isPendingApproval,
        );
      case FailureResult<AuthSession>(failure: final failure):
        if (_openMfaStep(failure)) return;
        state = state.copyWith(
          isLoading: false,
          errorMessage: failure.message,
          succeeded: false,
        );
    }
  }
}

String get _inviteNotice => tr(
  'Bạn đang mở một lời mời. Hãy đăng nhập, hoặc đăng ký với mã mời đã '
      'điền sẵn, để tham gia workspace.',
  'You opened an invitation. Sign in, or sign up with the invite code already '
      'filled in, to join the workspace.',
);

final _inviteTokenPattern = RegExp(r'^[A-Za-z0-9_-]{8,256}$');

String _cleanInviteToken(String? value) {
  final token = value?.trim() ?? '';
  return _inviteTokenPattern.hasMatch(token) ? token : '';
}

/// `true` khi app chưa có discovery (mở app lúc mạng / máy chủ lỗi) và máy chủ
/// vừa kết nối đúng là máy chủ đang lưu: không phải đổi máy chủ thật.
@visibleForTesting
bool isReconnectToStoredInstance({
  required SelfHostedServerDiscovery? activeDiscovery,
  required String? storedScopeId,
  required SelfHostedServerDiscovery discovery,
}) {
  final stored = storedScopeId?.trim() ?? '';
  return activeDiscovery == null &&
      stored.isNotEmpty &&
      stored == discovery.instanceScope.storageId;
}

Future<SelfHostedServerDiscovery> _connectToServer(
  Ref ref,
  SelfHostedServerDiscoveryClient discoveryClient,
  String rawDomain,
) async {
  final discovery = await discoveryClient.discover(rawDomain);
  final previousServer = ref.read(activeServerUriProvider);
  final previousDiscovery = ref.read(activeServerDiscoveryProvider);
  final willSwitch =
      previousServer != discovery.apiBaseUri ||
      previousDiscovery?.instanceScope != discovery.instanceScope;
  if (willSwitch && previousDiscovery != null) {
    try {
      await ref.read(pushNotificationServiceProvider).unregister();
    } on Object {
      // The old server may be offline. Stale payload actions remain blocked
      // by their required instance_id even when remote cleanup cannot run.
    }
  }
  return InstanceSessionMutationLock.runExclusive(() async {
    final activeServer = ref.read(activeServerUriProvider);
    final activeDiscovery = ref.read(activeServerDiscoveryProvider);
    final registry = ref.read(serverAccountRegistryProvider);
    final serverChanged =
        activeServer != discovery.apiBaseUri ||
        activeDiscovery?.instanceScope != discovery.instanceScope;
    final secureStore = ref.read(secureKeyValueStoreProvider);
    if (serverChanged) {
      // Mở app lúc mạng / máy chủ lỗi: chưa có discovery nên trông như đổi máy
      // chủ, dù người dùng chỉ kết nối lại đúng máy chủ đang lưu (mã phạm vi
      // gồm cả mã máy chủ lẫn địa chỉ). Giữ phiên
      // VPSTTT IDE trong trường hợp đó (không bắt đăng nhập lại mật khẩu + 2FA).
      final sameInstance = isReconnectToStoredInstance(
        activeDiscovery: activeDiscovery,
        storedScopeId: await secureStore.read(
          SecureStoreKey.activeInstanceScopeId,
        ),
        discovery: discovery,
      );
      await registry.stashActiveSession();
      await ref
          .read(sessionStateRepositoryProvider)
          .resetForServerSwitch(sameInstance: sameInstance);
      await registry.activate(discovery.instanceScope);
    }
    await secureStore.delete(SecureStoreKey.instanceDiscoverySnapshot);
    await secureStore.write(
      SecureStoreKey.instanceBaseUrl,
      discovery.apiBaseUri.toString(),
    );
    await secureStore.write(
      SecureStoreKey.instanceWsBaseUrl,
      discovery.wsBaseUri.toString(),
    );
    await secureStore.write(
      SecureStoreKey.instanceOrganizationName,
      discovery.name,
    );
    await secureStore.write(SecureStoreKey.instanceId, discovery.instanceId);
    await secureStore.write(
      SecureStoreKey.activeInstanceScopeId,
      discovery.instanceScope.storageId,
    );
    await secureStore.write(
      SecureStoreKey.activeInstanceGeneration,
      const Uuid().v4(),
    );
    if (discovery.logoUrl case final logoUrl?) {
      await secureStore.write(
        SecureStoreKey.instanceOrganizationLogoUrl,
        logoUrl,
      );
    } else {
      await secureStore.delete(SecureStoreKey.instanceOrganizationLogoUrl);
    }
    await secureStore.write(
      SecureStoreKey.instanceRegistrationMode,
      discovery.registrationMode,
    );
    await secureStore.write(
      SecureStoreKey.instanceAppVersion,
      discovery.appVersion,
    );
    await secureStore.write(
      SecureStoreKey.instanceDiscoverySnapshot,
      discovery.toStorageSnapshot(),
    );
    await secureStore.write(
      SecureStoreKey.liveDiscoveryValidatedScopeId,
      discovery.instanceScope.storageId,
    );
    final durableSession =
        await secureStore.read(SecureStoreKey.sessionPersistence) ==
            durableSessionPersistenceValue &&
        await registry.hasDurableSessionForScopeId(
          discovery.instanceScope.storageId,
        );
    await ref
        .read(nativeInstanceBindingServiceProvider)
        .setValidatedInstance(
          discovery.instanceScope,
          durableSession: durableSession,
        );
    await registry.rememberServer(
      instanceScope: discovery.instanceScope,
      wsBaseUrl: discovery.wsBaseUri,
      name: discovery.name,
      logoUrl: discovery.logoUrl,
    );
    ref.read(activeServerRuntimeProvider.notifier).state =
        ActiveServerRuntime.fromDiscovery(discovery);
    return discovery;
  });
}

String _serverError(Object error) {
  if (error is SelfHostedServerConnectionException) {
    return tr(
      'Không thể kết nối tới server. Hãy kiểm tra domain, DNS và TLS.',
      'Could not connect to the server. Check the domain, DNS and TLS.',
    );
  }
  return error
      .toString()
      .replaceFirst(RegExp(r'^(StateError|FormatException):\s*'), '')
      .trim();
}

String _serverInputFromUri(Uri uri) {
  final isLocal =
      uri.host == 'localhost' ||
      uri.host == '127.0.0.1' ||
      uri.host.endsWith('.localhost');
  if (isLocal || uri.scheme != 'https' || uri.hasPort) {
    return uri.toString().replaceFirst(RegExp(r'/$'), '');
  }
  return uri.host;
}

String _domainHost(String value) {
  final trimmed = value.trim();
  final uri = Uri.tryParse(
    trimmed.contains('://') ? trimmed : 'https://$trimmed',
  );
  return uri?.host.toLowerCase() ?? '';
}
