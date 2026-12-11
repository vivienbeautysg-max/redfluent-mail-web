import 'dart:async';

import 'package:dio/dio.dart';
import 'package:tmail_ui_user/main/utils/app_config.dart';

/// Why a call to the recovery service did not succeed (rf23).
enum RecoveryFailure { invalidEmail, sameSystem, wrongCode, expired, tooMany, other }

/// Answer of POST /rf-recovery/v1/recovery and /verify: [failure] is null on success.
class RecoveryResult {
  final RecoveryFailure? failure;

  const RecoveryResult.ok() : failure = null;

  const RecoveryResult.failed(RecoveryFailure this.failure);

  bool get isOk => failure == null;
}

/// The recovery service the webmail talks to (`/rf-recovery/v1/*` on the webmail's own origin). Nothing here
/// throws: every failure is a value, so the callers never show a stack trace or leave the bar half-built.
abstract class RecoveryApi {
  /// GET /status: true only for `{"enabled": true}`; any failure is false.
  Future<bool> isEnabled();

  /// GET /me with the session's own [authorization] header: whether the mailbox has a verified recovery
  /// address. Null when the answer is not a clear yes/no.
  Future<bool?> hasVerifiedRecovery(String authorization);

  /// POST /recovery {email}: sends a 6-digit code to [email].
  Future<RecoveryResult> sendCode(String authorization, String email);

  /// POST /verify {code}.
  Future<RecoveryResult> verifyCode(String authorization, String code);
}

/// [RecoveryApi] over a plain [Dio] of its own: no interceptors of the JMAP session (they would add or refresh
/// credentials of their own), only the session's header on the three authenticated calls. Same origin only: the
/// URL is the page's own origin + /rf-recovery/v1/<name>; without an http(s) page (mobile apps, VM tests) nothing
/// is sent and the answers are "disabled" / "unknown".
class DioRecoveryApi implements RecoveryApi {
  final Dio _dio;
  final Uri? _page;

  DioRecoveryApi({Dio? dio, Uri? page})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              sendTimeout: const Duration(seconds: 12),
              validateStatus: (_) => true,
              responseType: ResponseType.json,
            )),
        _page = page;

  Uri? _uri(String name) {
    final uri = AppConfig.recoveryUri(name, _page);
    return uri;
  }

  Options _options(String? authorization) => Options(
        headers: {
          if (authorization != null) 'Authorization': authorization,
          'Accept': 'application/json',
        },
        validateStatus: (_) => true,
      );

  static Map<String, dynamic>? _json(Object? data) => data is Map ? Map<String, dynamic>.from(data) : null;

  @override
  Future<bool> isEnabled() async {
    final uri = _uri('status');
    if (uri == null) return false;
    try {
      final response = await _dio.getUri<dynamic>(uri, options: _options(null));
      return response.statusCode == 200 && _json(response.data)?['enabled'] == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool?> hasVerifiedRecovery(String authorization) async {
    final uri = _uri('me');
    if (uri == null) return null;
    try {
      final response = await _dio.getUri<dynamic>(uri, options: _options(authorization));
      final body = _json(response.data);
      final verified = body?['verified'];
      // can_change false = the service will refuse to set a recovery email for this mailbox: no bar.
      if (body?['can_change'] == false) return null;
      return response.statusCode == 200 && verified is bool ? verified : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<RecoveryResult> sendCode(String authorization, String email) =>
      _post('recovery', authorization, {'email': email});

  @override
  Future<RecoveryResult> verifyCode(String authorization, String code) =>
      _post('verify', authorization, {'code': code});

  Future<RecoveryResult> _post(String name, String authorization, Map<String, String> body) async {
    final uri = _uri(name);
    if (uri == null) return const RecoveryResult.failed(RecoveryFailure.other);
    try {
      final response = await _dio.postUri<dynamic>(uri, data: body, options: _options(authorization));
      return mapAnswer(response.statusCode, _json(response.data)?['error']);
    } catch (_) {
      return const RecoveryResult.failed(RecoveryFailure.other);
    }
  }

  /// DESIGN.md: 200 ok; 400 invalid-email | same-system | wrong-code; 410 expired; 429 too many; anything else
  /// (500, 503 recovery-unavailable, 401, an unknown 400) is "other".
  static RecoveryResult mapAnswer(int? status, Object? error) {
    if (status == 200) return const RecoveryResult.ok();
    if (status == 429) return const RecoveryResult.failed(RecoveryFailure.tooMany);
    if (status == 410) return const RecoveryResult.failed(RecoveryFailure.expired);
    if (status == 400) {
      switch (error) {
        case 'invalid-email':
          return const RecoveryResult.failed(RecoveryFailure.invalidEmail);
        case 'same-system':
          return const RecoveryResult.failed(RecoveryFailure.sameSystem);
        case 'wrong-code':
          return const RecoveryResult.failed(RecoveryFailure.wrongCode);
      }
    }
    return const RecoveryResult.failed(RecoveryFailure.other);
  }
}
