import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tmail_ui_user/features/recovery/data/recovery_api.dart';

/// Where the bar is (rf23). [hidden] covers "not asked yet", "not applicable" and "gone for good".
enum RecoveryHintStep { hidden, prompt, email, code, saved }

/// The short error shown inside the bar; the widget maps it to a translated text.
enum RecoveryHintError { invalidEmail, sameSystem, wrongCode, expired, tooMany, tryLater }

/// Remembers, per browser and per mailbox, that the user closed the bar.
abstract class RecoveryDismissStore {
  /// When the bar was dismissed for [address] (epoch milliseconds), null if never or not readable.
  int? dismissedAt(String address);

  void dismiss(String address, int atMillis);
}

/// The state machine behind the recovery hint bar (rf23): sign-in -> asked once -> A prompt -> B email ->
/// C code -> saved -> gone. No widget, no network of its own: [RecoveryApi] and [RecoveryDismissStore] are given.
class RecoveryHintModel extends ChangeNotifier {
  static const Duration dismissFor = Duration(days: 30);
  static const Duration savedShownFor = Duration(seconds: 3);
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$');
  static final RegExp _codeShape = RegExp(r'^[0-9]{6}$');

  final RecoveryApi _api;
  final RecoveryDismissStore _store;
  final DateTime Function() _now;
  final Duration _savedFor;
  final String address;
  final String? Function() _authorization;

  RecoveryHintStep _step = RecoveryHintStep.hidden;
  RecoveryHintError? _error;
  bool _busy = false;
  bool _started = false;
  bool _disposed = false;
  String _sentTo = '';
  String _emailDraft = '';
  Timer? _savedTimer;

  RecoveryHintModel({
    required this.address,
    required String? Function() authorization,
    required RecoveryApi api,
    required RecoveryDismissStore store,
    DateTime Function()? now,
    Duration savedFor = savedShownFor,
  })  : _authorization = authorization,
        _api = api,
        _store = store,
        _now = now ?? DateTime.now,
        _savedFor = savedFor;

  RecoveryHintStep get step => _step;

  RecoveryHintError? get error => _error;

  /// A request is on its way: the buttons wait.
  bool get busy => _busy;

  /// The address the code was sent to (step [RecoveryHintStep.code]).
  String get sentTo => _sentTo;

  /// What was typed in the email field before the last send, so the field is not emptied by an error.
  String get emailDraft => _emailDraft;

  bool get visible => _step != RecoveryHintStep.hidden;

  /// True when [address] closed the bar less than [dismissFor] ago. A time in the future (a wrong clock) does
  /// not hide the bar for longer than the period.
  bool isDismissed() {
    final at = _store.dismissedAt(address);
    if (at == null) return false;
    final age = _now().millisecondsSinceEpoch - at;
    return age >= 0 && age < dismissFor.inMilliseconds;
  }

  /// Asks the service, once per model: the bar appears only if the service is on AND the mailbox has no verified
  /// recovery email. Dismissed, signed in without a Basic header, or any failure: stays hidden (and, for a
  /// dismissed bar, nothing is sent at all). Later calls do nothing.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (isDismissed()) return;
    final authorization = _authorization();
    if (authorization == null || authorization.isEmpty) return;
    if (!await _api.isEnabled() || _disposed) return;
    final verified = await _api.hasVerifiedRecovery(authorization);
    if (_disposed || verified != false) return;
    _step = RecoveryHintStep.prompt;
    notifyListeners();
  }

  /// A -> B.
  void add() {
    if (_step != RecoveryHintStep.prompt) return;
    _step = RecoveryHintStep.email;
    _error = null;
    notifyListeners();
  }

  /// [x]: hide for 30 days for this mailbox on this browser (also from the email and code steps, so the bar can
  /// always be closed).
  void dismiss() {
    if (_step == RecoveryHintStep.hidden || _step == RecoveryHintStep.saved) return;
    try {
      _store.dismiss(address, _now().millisecondsSinceEpoch);
    } catch (_) {
      // not remembered (storage blocked): hidden for this session only
    }
    _step = RecoveryHintStep.hidden;
    notifyListeners();
  }

  /// B: "Send code".
  Future<void> submitEmail(String raw) async {
    if (_step != RecoveryHintStep.email || _busy) return;
    final email = raw.trim();
    _emailDraft = raw;
    if (!_emailShape.hasMatch(email) || email.length > 254) {
      _setError(RecoveryHintError.invalidEmail);
      return;
    }
    final authorization = _authorization();
    if (authorization == null) {
      _setError(RecoveryHintError.tryLater);
      return;
    }
    _begin();
    final result = await _api.sendCode(authorization, email);
    if (_disposed) return;
    _busy = false;
    if (result.isOk) {
      _sentTo = email;
      _error = null;
      _step = RecoveryHintStep.code;
    } else {
      _error = _errorFor(result.failure!);
    }
    notifyListeners();
  }

  /// C: "Verify".
  Future<void> submitCode(String raw) async {
    if (_step != RecoveryHintStep.code || _busy) return;
    final code = raw.trim();
    if (!_codeShape.hasMatch(code)) {
      _setError(RecoveryHintError.wrongCode);
      return;
    }
    final authorization = _authorization();
    if (authorization == null) {
      _setError(RecoveryHintError.tryLater);
      return;
    }
    _begin();
    final result = await _api.verifyCode(authorization, code);
    if (_disposed) return;
    _busy = false;
    if (result.isOk) {
      _error = null;
      _step = RecoveryHintStep.saved;
      notifyListeners();
      _savedTimer = Timer(_savedFor, () {
        if (_disposed) return;
        _step = RecoveryHintStep.hidden;
        notifyListeners();
      });
      return;
    }
    _error = _errorFor(result.failure!);
    if (result.failure == RecoveryFailure.expired) {
      // the code is gone: back to the email field (what was typed is still there) to ask for a new one
      _step = RecoveryHintStep.email;
    }
    notifyListeners();
  }

  void _begin() {
    _busy = true;
    _error = null;
    notifyListeners();
  }

  void _setError(RecoveryHintError error) {
    _error = error;
    notifyListeners();
  }

  static RecoveryHintError _errorFor(RecoveryFailure failure) {
    switch (failure) {
      case RecoveryFailure.invalidEmail:
        return RecoveryHintError.invalidEmail;
      case RecoveryFailure.sameSystem:
        return RecoveryHintError.sameSystem;
      case RecoveryFailure.wrongCode:
        return RecoveryHintError.wrongCode;
      case RecoveryFailure.expired:
        return RecoveryHintError.expired;
      case RecoveryFailure.tooMany:
        return RecoveryHintError.tooMany;
      case RecoveryFailure.other:
        return RecoveryHintError.tryLater;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _savedTimer?.cancel();
    super.dispose();
  }
}
