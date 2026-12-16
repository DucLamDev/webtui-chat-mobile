import '../../../../core/network/api_response.dart';
import '../../../../core/network/api_transport.dart';
import '../../domain/entities/user_busy_state.dart';

/// Trạng thái Bận của chính mình: `GET / PUT / DELETE /api/v1/users/me/status`
/// (theo người, không theo workspace). Cả ba trả `data` cùng dạng.
final class UserStatusRemoteDataSource {
  const UserStatusRemoteDataSource(this._api);

  static const _path = '/api/v1/users/me/status';

  final ApiTransport _api;

  Future<UserBusyState> load() async {
    final response = await _api.get<Object>(_path);
    return _parse(response.data);
  }

  /// Bật Bận. [expiresAt] đổi sang UTC RFC3339; `null` = tới khi tắt.
  Future<UserBusyState> setBusy({String note = '', DateTime? expiresAt}) async {
    final trimmed = clampBusyNote(note.trim()).trim();
    final response = await _api.put<Object>(
      _path,
      data: {
        'status': 'busy',
        if (trimmed.isNotEmpty) 'note': trimmed,
        if (expiresAt != null)
          'expires_at': expiresAt.toUtc().toIso8601String(),
      },
    );
    return _parse(response.data);
  }

  Future<UserBusyState> clear() async {
    final response = await _api.delete<Object>(_path);
    return _parse(response.data);
  }

  UserBusyState _parse(Object? data) =>
      UserBusyState.fromStatusMap(jsonMap(envelopeData(data)));
}
