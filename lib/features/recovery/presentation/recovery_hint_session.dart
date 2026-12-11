import 'package:tmail_ui_user/features/recovery/data/recovery_api.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_model.dart';
import 'package:tmail_ui_user/main/universal_import/html_stub.dart' as html;

/// [RecoveryDismissStore] in this origin's localStorage: key `rf-recovery-dismissed:<address>` (lower case),
/// value = epoch milliseconds. Storage that is blocked or full reads as "not dismissed" and writes nothing.
class LocalStorageRecoveryDismissStore implements RecoveryDismissStore {
  static const String keyPrefix = 'rf-recovery-dismissed:';

  const LocalStorageRecoveryDismissStore();

  static String keyFor(String address) => '$keyPrefix${address.trim().toLowerCase()}';

  @override
  int? dismissedAt(String address) {
    try {
      return int.tryParse(html.window.localStorage[keyFor(address)] ?? '');
    } catch (_) {
      return null;
    }
  }

  @override
  void dismiss(String address, int atMillis) {
    try {
      html.window.localStorage[keyFor(address)] = '$atMillis';
    } catch (_) {
      // blocked storage: the bar is only hidden until the page is reloaded
    }
  }
}

/// The one [RecoveryHintModel] of the signed-in mailbox: it lives as long as the page, so the service is asked
/// once per session however often the message list is rebuilt, and a mailbox that signs in after another one gets
/// its own.
class RecoveryHintSession {
  const RecoveryHintSession._();

  static RecoveryHintModel? _current;
  static String _currentKey = '';

  /// What is standing in for the network and the storage: only tests change it.
  static RecoveryApi? apiOverride;
  static RecoveryDismissStore? storeOverride;

  static RecoveryHintModel of(String address, String? Function() authorization) {
    final key = address.trim().toLowerCase();
    final current = _current;
    if (current != null && _currentKey == key) return current;
    current?.dispose();
    final model = RecoveryHintModel(
      address: address.trim(),
      authorization: authorization,
      api: apiOverride ?? DioRecoveryApi(),
      store: storeOverride ?? const LocalStorageRecoveryDismissStore(),
    );
    _current = model;
    _currentKey = key;
    return model;
  }

  /// For tests: forget the model.
  static void reset() {
    _current?.dispose();
    _current = null;
    _currentKey = '';
    apiOverride = null;
    storeOverride = null;
  }
}
