import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmail_ui_user/features/recovery/data/recovery_api.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_model.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_session.dart';
import 'package:tmail_ui_user/main/utils/app_config.dart';

/// Redfluent Mail v0.39.3-rf23: the recovery hint bar's state machine and the rules that decide whether it (and the
/// sign-in page's "Forgot password?") shows. Nothing here touches the network: a fake service answers.

class FakeRecoveryApi implements RecoveryApi {
  bool enabled = true;
  bool? verified = false;
  RecoveryResult sendResult = const RecoveryResult.ok();
  RecoveryResult verifyResult = const RecoveryResult.ok();

  int statusCalls = 0;
  int meCalls = 0;
  final sent = <(String, String)>[]; // (authorization, email)
  final verifyCalls = <(String, String)>[]; // (authorization, code)
  final meAuthorizations = <String>[];

  /// When set, sendCode / verifyCode wait for it (to look at the state while a request is on its way).
  Completer<void>? hold;

  @override
  Future<bool> isEnabled() async {
    statusCalls++;
    return enabled;
  }

  @override
  Future<bool?> hasVerifiedRecovery(String authorization) async {
    meCalls++;
    meAuthorizations.add(authorization);
    return verified;
  }

  @override
  Future<RecoveryResult> sendCode(String authorization, String email) async {
    sent.add((authorization, email));
    await hold?.future;
    return sendResult;
  }

  @override
  Future<RecoveryResult> verifyCode(String authorization, String code) async {
    verifyCalls.add((authorization, code));
    await hold?.future;
    return verifyResult;
  }
}

class FakeDismissStore implements RecoveryDismissStore {
  final map = <String, int>{};
  bool throwOnWrite = false;

  @override
  int? dismissedAt(String address) => map[address];

  @override
  void dismiss(String address, int atMillis) {
    if (throwOnWrite) throw StateError('storage blocked');
    map[address] = atMillis;
  }
}

const _header = 'Basic YWxpY2VAZXhhbXBsZS50ZXN0OnRlc3Q=';

void main() {
  late FakeRecoveryApi api;
  late FakeDismissStore store;
  late DateTime now;
  String? header;

  RecoveryHintModel makeModel({String address = 'alice@example.test', Duration savedFor = const Duration(milliseconds: 20)}) =>
      RecoveryHintModel(
        address: address,
        authorization: () => header,
        api: api,
        store: store,
        now: () => now,
        savedFor: savedFor,
      );

  setUp(() {
    api = FakeRecoveryApi();
    store = FakeDismissStore();
    now = DateTime.utc(2026, 12, 11, 8);
    header = _header;
  });

  group('when the bar shows', () {
    test('service on and no verified recovery email: the prompt (A)', () async {
      final model = makeModel();
      await model.start();
      expect(model.step, RecoveryHintStep.prompt);
      expect(model.visible, isTrue);
      expect(api.meAuthorizations, [_header]);
    });

    test('service off: nothing, and the mailbox is not even asked', () async {
      api.enabled = false;
      final model = makeModel();
      await model.start();
      expect(model.visible, isFalse);
      expect(api.meCalls, 0);
    });

    test('recovery email already verified: nothing', () async {
      api.verified = true;
      final model = makeModel();
      await model.start();
      expect(model.visible, isFalse);
    });

    test('an answer that is not a clear no (null): nothing', () async {
      api.verified = null;
      final model = makeModel();
      await model.start();
      expect(model.visible, isFalse);
    });

    test('no Basic header (OIDC, signed out): nothing, nothing is sent', () async {
      header = null;
      final model = makeModel();
      await model.start();
      expect(model.visible, isFalse);
      expect(api.statusCalls, 0);
      expect(api.meCalls, 0);
    });

    test('asked once per model however often start is called', () async {
      final model = makeModel();
      await model.start();
      await model.start();
      await Future.wait([model.start(), model.start()]);
      expect(api.statusCalls, 1);
      expect(api.meCalls, 1);
    });

    test('the session keeps one model per mailbox, a new mailbox gets its own', () async {
      RecoveryHintSession.reset();
      RecoveryHintSession.apiOverride = api;
      RecoveryHintSession.storeOverride = store;
      addTearDown(RecoveryHintSession.reset);
      final first = RecoveryHintSession.of('alice@example.test', () => header);
      expect(RecoveryHintSession.of(' Alice@Example.test ', () => header), same(first));
      final other = RecoveryHintSession.of('bob@example.test', () => header);
      expect(other, isNot(same(first)));
    });
  });

  group('dismiss: 30 days, per mailbox, per browser', () {
    test('x hides the bar and writes the time under the mailbox address', () async {
      final model = makeModel();
      await model.start();
      model.dismiss();
      expect(model.visible, isFalse);
      expect(store.map, {'alice@example.test': now.millisecondsSinceEpoch});
    });

    test('a dismissed mailbox is hidden without any request, for 30 days', () async {
      store.map['alice@example.test'] = now.subtract(const Duration(days: 29, hours: 23)).millisecondsSinceEpoch;
      final model = makeModel();
      await model.start();
      expect(model.visible, isFalse);
      expect(api.statusCalls, 0);
      expect(api.meCalls, 0);
    });

    test('after 30 days the bar is back', () async {
      store.map['alice@example.test'] = now.subtract(const Duration(days: 30, minutes: 1)).millisecondsSinceEpoch;
      final model = makeModel();
      await model.start();
      expect(model.step, RecoveryHintStep.prompt);
    });

    test('another mailbox on the same browser is not affected', () async {
      store.map['alice@example.test'] = now.millisecondsSinceEpoch;
      final model = makeModel(address: 'bob@example.test');
      await model.start();
      expect(model.step, RecoveryHintStep.prompt);
    });

    test('a time in the future (wrong clock) does not hide the bar', () async {
      store.map['alice@example.test'] = now.add(const Duration(days: 400)).millisecondsSinceEpoch;
      final model = makeModel();
      await model.start();
      expect(model.step, RecoveryHintStep.prompt);
    });

    test('blocked storage: hidden for this page, no crash', () async {
      store.throwOnWrite = true;
      final model = makeModel();
      await model.start();
      model.dismiss();
      expect(model.visible, isFalse);
    });

    test('the close button works from the email and code steps too', () async {
      final model = makeModel();
      await model.start();
      model.add();
      model.dismiss();
      expect(model.visible, isFalse);
      expect(store.map, isNotEmpty);
    });
  });

  group('the flow A -> B -> C -> saved -> gone', () {
    test('happy path, with the session header on each call', () async {
      final model = makeModel();
      await model.start();
      model.add();
      expect(model.step, RecoveryHintStep.email);
      await model.submitEmail(' me@gmail.test ');
      expect(model.step, RecoveryHintStep.code);
      expect(model.sentTo, 'me@gmail.test');
      expect(api.sent, [(_header, 'me@gmail.test')]);
      await model.submitCode('123456');
      expect(model.step, RecoveryHintStep.saved);
      expect(api.verifyCalls, [(_header, '123456')]);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(model.step, RecoveryHintStep.hidden);
      expect(model.visible, isFalse);
    });

    test('add only works from the prompt; send and verify only from their own step', () async {
      final model = makeModel();
      await model.submitEmail('me@gmail.test');
      await model.submitCode('123456');
      expect(api.sent, isEmpty);
      expect(api.verifyCalls, isEmpty);
      await model.start();
      await model.submitCode('123456');
      expect(api.verifyCalls, isEmpty);
    });

    test('a request that is on its way blocks a second one', () async {
      final model = makeModel();
      await model.start();
      model.add();
      api.hold = Completer<void>();
      final first = model.submitEmail('me@gmail.test');
      expect(model.busy, isTrue);
      await model.submitEmail('me@gmail.test');
      expect(api.sent.length, 1);
      api.hold!.complete();
      await first;
      expect(model.busy, isFalse);
      expect(model.step, RecoveryHintStep.code);
    });

    test('the saved text is not shown before the service said ok', () async {
      final model = makeModel();
      await model.start();
      model.add();
      await model.submitEmail('me@gmail.test');
      api.hold = Completer<void>();
      final verifying = model.submitCode('123456');
      expect(model.step, RecoveryHintStep.code);
      api.hold!.complete();
      await verifying;
      expect(model.step, RecoveryHintStep.saved);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });

    test('disposed while a request is on its way: no crash, no change', () async {
      final model = makeModel();
      await model.start();
      model.add();
      api.hold = Completer<void>();
      final pending = model.submitEmail('me@gmail.test');
      model.dispose();
      api.hold!.complete();
      await pending;
    });
  });

  group('inline errors', () {
    Future<RecoveryHintModel> atEmail() async {
      final model = makeModel();
      await model.start();
      model.add();
      return model;
    }

    Future<RecoveryHintModel> atCode() async {
      final model = await atEmail();
      await model.submitEmail('me@gmail.test');
      return model;
    }

    for (final bad in ['', 'plain', 'a@b', 'a b@c.d', '@c.d', 'a@.d', 'a@b..d']) {
      test('"$bad" is not an email: "Enter a valid email" and nothing is sent', () async {
        final model = await atEmail();
        await model.submitEmail(bad);
        expect(model.error, RecoveryHintError.invalidEmail);
        expect(model.step, RecoveryHintStep.email);
        expect(api.sent, isEmpty);
      });
    }

    final sendCases = {
      RecoveryFailure.invalidEmail: RecoveryHintError.invalidEmail,
      RecoveryFailure.sameSystem: RecoveryHintError.sameSystem,
      RecoveryFailure.tooMany: RecoveryHintError.tooMany,
      RecoveryFailure.other: RecoveryHintError.tryLater,
    };
    sendCases.forEach((failure, error) {
      test('send code answered $failure -> $error, field stays', () async {
        final model = await atEmail();
        api.sendResult = RecoveryResult.failed(failure);
        await model.submitEmail('me@gmail.test');
        expect(model.error, error);
        expect(model.step, RecoveryHintStep.email);
        expect(model.emailDraft, 'me@gmail.test');
        expect(model.busy, isFalse);
        // a new try clears the error and can succeed
        api.sendResult = const RecoveryResult.ok();
        await model.submitEmail('me@gmail.test');
        expect(model.error, isNull);
        expect(model.step, RecoveryHintStep.code);
      });
    });

    for (final bad in ['', '12345', '1234567', 'abcdef', '12 456']) {
      test('"$bad" is not a code: "Wrong code" and nothing is sent', () async {
        final model = await atCode();
        await model.submitCode(bad);
        expect(model.error, RecoveryHintError.wrongCode);
        expect(model.step, RecoveryHintStep.code);
        expect(api.verifyCalls, isEmpty);
      });
    }

    test('wrong code from the service stays on the code step', () async {
      final model = await atCode();
      api.verifyResult = const RecoveryResult.failed(RecoveryFailure.wrongCode);
      await model.submitCode('000000');
      expect(model.error, RecoveryHintError.wrongCode);
      expect(model.step, RecoveryHintStep.code);
    });

    test('too many tries and anything else are short messages on the same step', () async {
      final model = await atCode();
      api.verifyResult = const RecoveryResult.failed(RecoveryFailure.tooMany);
      await model.submitCode('000000');
      expect(model.error, RecoveryHintError.tooMany);
      api.verifyResult = const RecoveryResult.failed(RecoveryFailure.other);
      await model.submitCode('000000');
      expect(model.error, RecoveryHintError.tryLater);
      expect(model.step, RecoveryHintStep.code);
    });

    test('expired code: "Code expired", back to the email step to ask again', () async {
      final model = await atCode();
      api.verifyResult = const RecoveryResult.failed(RecoveryFailure.expired);
      await model.submitCode('123456');
      expect(model.error, RecoveryHintError.expired);
      expect(model.step, RecoveryHintStep.email);
      expect(model.emailDraft, 'me@gmail.test');
    });
  });

  group('DioRecoveryApi (a fake adapter, no network)', () {
    final page = Uri.parse('https://mail.example.test/#/mailbox');

    DioRecoveryApi apiWith(_Adapter adapter, {Uri? onPage}) {
      final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = adapter;
      return DioRecoveryApi(dio: dio, page: onPage ?? page);
    }

    test('status asks the page\'s own origin, without any Authorization header', () async {
      final adapter = _Adapter((_) => _Reply(200, {'enabled': true}));
      expect(await apiWith(adapter).isEnabled(), isTrue);
      expect(adapter.requests.single.uri.toString(), 'https://mail.example.test/rf-recovery/v1/status');
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
    });

    test('status is true only for {"enabled": true} with a 200', () async {
      Future<bool> status(_Reply reply) => apiWith(_Adapter((_) => reply)).isEnabled();
      expect(await status(_Reply(200, {'enabled': false})), isFalse);
      expect(await status(_Reply(200, {'enabled': 'true'})), isFalse);
      expect(await status(_Reply(200, {})), isFalse);
      expect(await status(_Reply(404, {'enabled': true})), isFalse);
      expect(await status(_Reply(200, 'not json')), isFalse);
      expect(await status(_Reply(500, {})), isFalse);
    });

    test('status failure (network error) is false, not an exception', () async {
      expect(await apiWith(_Adapter((_) => throw const SocketLikeError())).isEnabled(), isFalse);
    });

    test('me sends the session header and reads verified', () async {
      final adapter = _Adapter((_) => _Reply(200, {'recovery': null, 'verified': false, 'pending': false}));
      expect(await apiWith(adapter).hasVerifiedRecovery(_header), isFalse);
      expect(adapter.requests.single.uri.path, '/rf-recovery/v1/me');
      expect(adapter.requests.single.headers['Authorization'], _header);
      expect(await apiWith(_Adapter((_) => _Reply(200, {'verified': true}))).hasVerifiedRecovery(_header), isTrue);
      expect(
        await apiWith(_Adapter((_) => _Reply(200, {'verified': false, 'can_change': false}))).hasVerifiedRecovery(_header),
        isNull,
      );
      expect(
        await apiWith(_Adapter((_) => _Reply(200, {'verified': false, 'can_change': true}))).hasVerifiedRecovery(_header),
        isFalse,
      );
    });

    test('me that is not a clear yes/no is null', () async {
      Future<bool?> me(_Reply reply) => apiWith(_Adapter((_) => reply)).hasVerifiedRecovery(_header);
      expect(await me(_Reply(401, {'verified': false})), isNull);
      expect(await me(_Reply(200, {'verified': 'no'})), isNull);
      expect(await me(_Reply(200, {})), isNull);
      expect(await me(_Reply(503, {'error': 'recovery-unavailable'})), isNull);
    });

    test('recovery and verify post JSON with the session header', () async {
      final adapter = _Adapter((_) => _Reply(200, {'ok': true}));
      final api = apiWith(adapter);
      expect((await api.sendCode(_header, 'me@gmail.test')).isOk, isTrue);
      expect((await api.verifyCode(_header, '123456')).isOk, isTrue);
      expect(adapter.requests.map((r) => '${r.method} ${r.uri.path}'),
          ['POST /rf-recovery/v1/recovery', 'POST /rf-recovery/v1/verify']);
      expect(adapter.requests.every((r) => r.headers['Authorization'] == _header), isTrue);
      expect(adapter.bodies, [jsonEncode({'email': 'me@gmail.test'}), jsonEncode({'code': '123456'})]);
    });

    test('answers map to the failures of the contract', () {
      RecoveryFailure? of(int? status, [Object? error]) => DioRecoveryApi.mapAnswer(status, error).failure;
      expect(DioRecoveryApi.mapAnswer(200, null).isOk, isTrue);
      expect(of(400, 'invalid-email'), RecoveryFailure.invalidEmail);
      expect(of(400, 'same-system'), RecoveryFailure.sameSystem);
      expect(of(400, 'wrong-code'), RecoveryFailure.wrongCode);
      expect(of(400, 'something-new'), RecoveryFailure.other);
      expect(of(400), RecoveryFailure.other);
      expect(of(410, 'expired'), RecoveryFailure.expired);
      expect(of(429), RecoveryFailure.tooMany);
      expect(of(503, 'recovery-unavailable'), RecoveryFailure.other);
      expect(of(401), RecoveryFailure.other);
      expect(of(null), RecoveryFailure.other);
    });

    test('a transport error on a POST is "other"', () async {
      final api = apiWith(_Adapter((_) => throw const SocketLikeError()));
      expect((await api.sendCode(_header, 'me@gmail.test')).failure, RecoveryFailure.other);
    });

    test('without an http(s) page (apps, VM tests) nothing is sent', () async {
      final adapter = _Adapter((_) => _Reply(200, {'enabled': true, 'verified': false, 'ok': true}));
      final api = apiWith(adapter, onPage: Uri.parse('file:///tmp/index.html'));
      expect(await api.isEnabled(), isFalse);
      expect(await api.hasVerifiedRecovery(_header), isNull);
      expect((await api.sendCode(_header, 'me@gmail.test')).failure, RecoveryFailure.other);
      expect(adapter.requests, isEmpty);
    });
  });

  group('URLs and the localStorage key', () {
    test('the reset page and the service are on the page\'s own origin', () {
      final page = Uri.parse('https://mail.example.com/#/mailbox?x=1');
      expect(AppConfig.forgotPasswordUri(page).toString(), 'https://mail.example.com/account/reset/');
      expect(AppConfig.recoveryUri('status', page).toString(), 'https://mail.example.com/rf-recovery/v1/status');
      expect(AppConfig.recoveryUri('me', Uri.parse('http://localhost:8080/')).toString(),
          'http://localhost:8080/rf-recovery/v1/me');
    });

    test('no http(s) page: no URL', () {
      expect(AppConfig.forgotPasswordUri(Uri.parse('file:///x/index.html')), isNull);
      expect(AppConfig.recoveryUri('status', Uri.parse('about:blank')), isNull);
    });

    test('the dismissal is stored per lower-cased mailbox address in localStorage', () {
      const local = LocalStorageRecoveryDismissStore();
      expect(LocalStorageRecoveryDismissStore.keyFor(' Alice@Example.test '), 'rf-recovery-dismissed:alice@example.test');
      expect(local.dismissedAt('nobody-rf23@example.test'), isNull);
      local.dismiss('Alice-rf23@Example.test', 1234567);
      expect(local.dismissedAt('alice-rf23@example.test'), 1234567);
      expect(local.dismissedAt('bob-rf23@example.test'), isNull);
    });
  });
}

class SocketLikeError implements Exception {
  const SocketLikeError();
}

class _Reply {
  final int status;
  final Object body;

  _Reply(this.status, this.body);
}

/// A [HttpClientAdapter] that answers from a function and records what was asked: the only "network" of the tests.
class _Adapter implements HttpClientAdapter {
  final _Reply Function(RequestOptions) _answer;
  final requests = <RequestOptions>[];
  final bodies = <String>[];

  _Adapter(this._answer);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      bodies.add(utf8.decode(bytes));
    }
    final reply = _answer(options);
    final text = reply.body is String ? reply.body as String : jsonEncode(reply.body);
    return ResponseBody.fromString(text, reply.status, headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    });
  }

  @override
  void close({bool force = false}) {}
}
