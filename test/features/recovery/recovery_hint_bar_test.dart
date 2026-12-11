import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmail_ui_user/features/recovery/data/recovery_api.dart';
import 'package:tmail_ui_user/features/recovery/presentation/forgot_password_link.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_bar.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_model.dart';
import 'package:tmail_ui_user/main/localizations/app_localizations.dart';
import 'package:tmail_ui_user/main/localizations/app_localizations_delegate.dart';
import 'package:tmail_ui_user/main/localizations/localization_service.dart';

import 'recovery_hint_model_test.dart' show FakeDismissStore, FakeRecoveryApi;

/// Redfluent Mail v0.39.3-rf23: what the recovery hint bar and the sign-in link look like and do. No network:
/// a fake service answers.
const _header = 'Basic YWxpY2VAZXhhbXBsZS50ZXN0OnRlc3Q=';

double _luminance(Color c) {
  double channel(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final l1 = _luminance(a), l2 = _luminance(b);
  final hi = l1 > l2 ? l1 : l2, lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  late FakeRecoveryApi api;
  late FakeDismissStore store;
  late RecoveryHintModel model;
  final now = DateTime.utc(2026, 12, 11, 8);

  setUp(() {
    api = FakeRecoveryApi();
    store = FakeDismissStore();
    model = RecoveryHintModel(
      address: 'alice@example.test',
      authorization: () => _header,
      api: api,
      store: store,
      now: () => now,
      savedFor: const Duration(seconds: 3),
    );
  });

  tearDown(() => model.dispose());

  Future<void> pumpBar(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    ThemeData? theme,
    double textScale = 1.0,
    RecoveryHintModel? withModel,
    bool withExistingField = true,
    FocusNode? existingFocus,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? ThemeData.light(),
      locale: LocalizationService.defaultLocale,
      supportedLocales: LocalizationService.supportedLocales,
      localeResolutionCallback: LocalizationService.resolveLocale,
      localizationsDelegates: const [
        AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Column(
          children: [
            RecoveryHintBar(
              address: 'alice@example.test',
              authorization: () => _header,
              model: withModel ?? model,
            ),
            if (withExistingField)
              Padding(
                padding: const EdgeInsets.all(8),
                child: TextField(key: const ValueKey('existing_search'), focusNode: existingFocus),
              ),
            const Expanded(child: SizedBox.expand()),
          ],
        ),
      ),
    ));
    await tester.pump();
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  group('visibility', () {
    testWidgets('the service is asked once when the bar is first built', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      await tester.pump();
      expect(api.statusCalls, 1);
      expect(api.meCalls, 1);
    });

    testWidgets('service off or recovery already verified: no bar', (tester) async {
      api.enabled = false;
      await pumpBar(tester);
      await tester.pump();
      expect(key('recovery_hint_bar'), findsNothing);
      api.enabled = true;
      api.verified = true;
      final other = RecoveryHintModel(
          address: 'bob@example.test', authorization: () => _header, api: api, store: store, now: () => now);
      addTearDown(other.dispose);
      await pumpBar(tester, withModel: other);
      await tester.pump();
      expect(key('recovery_hint_bar'), findsNothing);
    });

    testWidgets('service on, no verified recovery email: the prompt with its text, Add and x', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      expect(key('recovery_hint_bar'), findsOneWidget);
      expect(find.text('Add a recovery email to reset a forgotten password.'), findsOneWidget);
      expect(find.descendant(of: key('recovery_hint_add'), matching: find.text('Add')), findsOneWidget);
      expect(key('recovery_hint_dismiss'), findsOneWidget);
    });

    testWidgets('x hides it, and a rebuilt bar for the same mailbox stays hidden for 30 days', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      await tester.tap(key('recovery_hint_dismiss'));
      await tester.pump();
      expect(key('recovery_hint_bar'), findsNothing);
      expect(store.map.keys, ['alice@example.test']);

      final again = RecoveryHintModel(
          address: 'alice@example.test', authorization: () => _header, api: api, store: store, now: () => now);
      addTearDown(again.dispose);
      final calls = api.statusCalls;
      await pumpBar(tester, withModel: again);
      await tester.pump();
      expect(key('recovery_hint_bar'), findsNothing);
      expect(api.statusCalls, calls);
    });

    testWidgets('an empty address (not signed in yet) draws nothing and asks nothing', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [AppLocalizationsDelegate()],
        home: Scaffold(body: RecoveryHintBar(address: ' ', authorization: () => _header)),
      ));
      expect(key('recovery_hint_bar'), findsNothing);
      expect(api.statusCalls, 0);
    });
  });

  group('the flow, as the user sees it', () {
    testWidgets('A -> B -> C -> saved for 3 seconds -> gone, no dialog, overlay, snackbar or toast', (tester) async {
      await pumpBar(tester);
      await tester.pump();

      void expectNothingModal() {
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(MaterialBanner), findsNothing);
      }

      expectNothingModal();
      await tester.tap(key('recovery_hint_add'));
      await tester.pump();
      expect(key('recovery_hint_email'), findsOneWidget);
      expect(find.descendant(of: key('recovery_hint_send'), matching: find.text('Send code')), findsOneWidget);
      expectNothingModal();

      await tester.enterText(key('recovery_hint_email'), 'me@gmail.test');
      await tester.tap(key('recovery_hint_send'));
      await tester.pump();
      await tester.pump();
      expect(api.sent, [(_header, 'me@gmail.test')]);
      expect(key('recovery_hint_code'), findsOneWidget);
      expect(find.descendant(of: key('recovery_hint_verify'), matching: find.text('Verify')), findsOneWidget);
      expect(find.text('Sent to me@gmail.test'), findsOneWidget);

      await tester.enterText(key('recovery_hint_code'), '123456');
      await tester.tap(key('recovery_hint_verify'));
      await tester.pump();
      await tester.pump();
      expect(api.verifyCalls, [(_header, '123456')]);
      expect(find.text('Recovery email saved'), findsOneWidget);
      expectNothingModal();

      await tester.pump(const Duration(milliseconds: 2900));
      expect(find.text('Recovery email saved'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(key('recovery_hint_bar'), findsNothing);
      expect(find.text('Recovery email saved'), findsNothing);
    });

    testWidgets('the code field takes digits only, at most six', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      await tester.tap(key('recovery_hint_add'));
      await tester.pump();
      await tester.enterText(key('recovery_hint_email'), 'me@gmail.test');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump();
      await tester.enterText(key('recovery_hint_code'), '12a34-56789');
      expect(tester.widget<TextField>(key('recovery_hint_code')).controller!.text, '123456');
    });

    final errors = <String, (RecoveryResult, String)>{
      'invalid email shape': (const RecoveryResult.ok(), 'Enter a valid email'),
      '400 same-system': (const RecoveryResult.failed(RecoveryFailure.sameSystem), 'Use an address outside this mail service'),
      '429': (const RecoveryResult.failed(RecoveryFailure.tooMany), 'Too many attempts. Try again later.'),
      '5xx': (const RecoveryResult.failed(RecoveryFailure.other), 'Try again later.'),
    };
    errors.forEach((name, expected) {
      testWidgets('email step, $name: "${expected.$2}" inline in the bar', (tester) async {
        await pumpBar(tester);
        await tester.pump();
        await tester.tap(key('recovery_hint_add'));
        await tester.pump();
        api.sendResult = expected.$1;
        await tester.enterText(key('recovery_hint_email'), name == 'invalid email shape' ? 'nope' : 'me@gmail.test');
        await tester.tap(key('recovery_hint_send'));
        await tester.pump();
        await tester.pump();
        expect(find.descendant(of: key('recovery_hint_bar'), matching: find.text(expected.$2)), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        if (name == 'invalid email shape') expect(api.sent, isEmpty);
      });
    });

    testWidgets('code step: wrong code and expired code', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      await tester.tap(key('recovery_hint_add'));
      await tester.pump();
      await tester.enterText(key('recovery_hint_email'), 'me@gmail.test');
      await tester.tap(key('recovery_hint_send'));
      await tester.pump();
      await tester.pump();

      api.verifyResult = const RecoveryResult.failed(RecoveryFailure.wrongCode);
      await tester.enterText(key('recovery_hint_code'), '000000');
      await tester.tap(key('recovery_hint_verify'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Wrong code'), findsOneWidget);
      expect(key('recovery_hint_code'), findsOneWidget);

      api.verifyResult = const RecoveryResult.failed(RecoveryFailure.expired);
      await tester.tap(key('recovery_hint_verify'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Code expired'), findsOneWidget);
      expect(key('recovery_hint_email'), findsOneWidget);
      expect(tester.widget<TextField>(key('recovery_hint_email')).controller!.text, 'me@gmail.test');
    });
  });

  group('never in the way', () {
    testWidgets('a control that has the focus keeps it when the bar appears, and while the user types in the bar',
        (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pumpBar(tester, existingFocus: focus);
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);

      // the bar appears (answer of the service arrives after the user is already typing elsewhere)
      await tester.pump();
      expect(key('recovery_hint_bar'), findsOneWidget);
      expect(focus.hasPrimaryFocus, isTrue);

      // the model moves on by itself (not by a press in this bar): the focus still stays where it was
      model.add();
      await tester.pump();
      expect(key('recovery_hint_email'), findsOneWidget);
      expect(focus.hasPrimaryFocus, isTrue);
    });

    testWidgets('a field the bar builds on its own does not take the focus; one the user asked for does', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      model.add(); // not a press in this bar (e.g. the list was rebuilt while the model was in this step)
      await tester.pump();
      final email = tester.widget<EditableText>(find.descendant(of: key('recovery_hint_email'), matching: find.byType(EditableText)));
      expect(email.focusNode.hasPrimaryFocus, isFalse);

      // the user presses "Send code": the code field that appears takes the focus
      await tester.enterText(key('recovery_hint_email'), 'me@gmail.test');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(key('recovery_hint_send'));
      await tester.pump();
      await tester.pump();
      final code = tester.widget<EditableText>(find.descendant(of: key('recovery_hint_code'), matching: find.byType(EditableText)));
      expect(code.focusNode.hasPrimaryFocus, isTrue);
    });

    testWidgets('the existing control under the bar is still there and still hit-testable', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      await tester.tap(key('existing_search'));
      await tester.pump();
      final editable = find.descendant(of: key('existing_search'), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(editable).focusNode.hasPrimaryFocus, isTrue);
      expect(key('existing_search').hitTestable(), findsOneWidget);
    });

    testWidgets('it sits in the flow: its own height, above the list, nothing overlapping', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      final bar = tester.getRect(key('recovery_hint_bar'));
      final list = tester.getRect(key('existing_search'));
      expect(bar.bottom, lessThanOrEqualTo(list.top));
      expect(bar.height, lessThan(80));
    });

    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('phone width $width, text x$scale: every step fits, no overflow', (tester) async {
          await pumpBar(tester, size: Size(width, 700), textScale: scale);
          await tester.pump();
          expect(tester.takeException(), isNull);
          void fits() {
            expect(tester.takeException(), isNull);
            final rect = tester.getRect(key('recovery_hint_bar'));
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(width));
          }

          fits();
          await tester.tap(key('recovery_hint_add'));
          await tester.pump();
          fits();
          api.sendResult = const RecoveryResult.failed(RecoveryFailure.sameSystem);
          await tester.enterText(key('recovery_hint_email'), 'a-rather-long-address-for-a-phone@some-long-domain.example.test');
          await tester.tap(key('recovery_hint_send'));
          await tester.pump();
          await tester.pump();
          fits();
          api.sendResult = const RecoveryResult.ok();
          await tester.tap(key('recovery_hint_send'));
          await tester.pump();
          await tester.pump();
          fits();
          expect(key('recovery_hint_code'), findsOneWidget);
          api.verifyResult = const RecoveryResult.failed(RecoveryFailure.tooMany);
          await tester.enterText(key('recovery_hint_code'), '123456');
          await tester.tap(key('recovery_hint_verify'));
          await tester.pump();
          await tester.pump();
          fits();
          api.verifyResult = const RecoveryResult.ok();
          await tester.tap(key('recovery_hint_verify'));
          await tester.pump();
          await tester.pump();
          fits();
          await tester.pump(const Duration(seconds: 4));
        });
      }
    }
  });

  group('light and dark', () {
    testWidgets('every step builds in the dark theme and the bar takes the dark colours', (tester) async {
      await pumpBar(tester, theme: ThemeData.dark());
      await tester.pump();
      final decoration = tester.widget<Container>(key('recovery_hint_bar')).decoration as BoxDecoration;
      expect(decoration.color, RecoveryBarColors.dark.background);
      await tester.tap(key('recovery_hint_add'));
      await tester.pump();
      await tester.enterText(key('recovery_hint_email'), 'nope');
      await tester.tap(key('recovery_hint_send'));
      await tester.pump();
      expect(find.text('Enter a valid email'), findsOneWidget);
      final error = tester.widget<Text>(key('recovery_hint_error'));
      expect(error.style!.color, RecoveryBarColors.dark.errorText);
      expect(tester.takeException(), isNull);
    });

    testWidgets('light theme takes the light colours', (tester) async {
      await pumpBar(tester);
      await tester.pump();
      final decoration = tester.widget<Container>(key('recovery_hint_bar')).decoration as BoxDecoration;
      expect(decoration.color, RecoveryBarColors.light.background);
    });

    for (final entry in {'light': RecoveryBarColors.light, 'dark': RecoveryBarColors.dark}.entries) {
      test('${entry.key}: every text colour has contrast >= 4.5 on the background it is set with', () {
        for (final (text, background) in entry.value.textOnBackground) {
          expect(_contrast(text, background), greaterThanOrEqualTo(4.5), reason: '$text on $background');
        }
      });
    }

    test('the contrast helper itself: black on white is 21, white on white is 1', () {
      expect(_contrast(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.05));
      expect(_contrast(const Color(0xFFFFFFFF), const Color(0xFFFFFFFF)), closeTo(1, 0.001));
    });
  });

  group('sign-in page link', () {
    Future<ForgotPasswordStatus> pumpLink(WidgetTester tester, FakeRecoveryApi fake) async {
      final status = ForgotPasswordStatus.withApi(fake);
      addTearDown(status.dispose);
      await tester.pumpWidget(MaterialApp(
        locale: LocalizationService.defaultLocale,
        supportedLocales: LocalizationService.supportedLocales,
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: Scaffold(body: Center(child: ForgotPasswordLinkWidget(status: status))),
      ));
      await tester.pump();
      await tester.pump();
      return status;
    }

    testWidgets('/status {"enabled": false} (kill switch off): no link', (tester) async {
      final fake = FakeRecoveryApi()..enabled = false;
      final status = await pumpLink(tester, fake);
      expect(fake.statusCalls, 1);
      expect(key('forgot_password_link'), findsNothing);
      expect(find.text('Forgot password?'), findsNothing);
      expect(status.value, isFalse);
    });

    testWidgets('/status {"enabled": true}: the link "Forgot password?" is there', (tester) async {
      final status = await pumpLink(tester, FakeRecoveryApi());
      expect(key('forgot_password_link'), findsOneWidget);
      expect(find.text('Forgot password?'), findsOneWidget);
      expect(status.value, isTrue);
    });

    testWidgets('a "no" is asked again the next time the page is built, a "yes" is kept', (tester) async {
      final fake = FakeRecoveryApi()..enabled = false;
      final status = ForgotPasswordStatus.withApi(fake);
      addTearDown(status.dispose);
      await status.ensureLoaded();
      expect(status.value, isFalse);
      fake.enabled = true;
      await status.ensureLoaded();
      expect(status.value, isTrue);
      await status.ensureLoaded();
      expect(fake.statusCalls, 2);
    });
  });

  group('strings', () {
    test('English texts are exactly the contract of DESIGN.md', () async {
      await AppLocalizations.load(LocalizationService.defaultLocale);
      final l10n = AppLocalizations();
      expect(l10n.recoveryForgotPassword, 'Forgot password?');
      expect(l10n.recoveryHintMessage, 'Add a recovery email to reset a forgotten password.');
      expect(l10n.recoveryHintAdd, 'Add');
      expect(l10n.recoverySendCode, 'Send code');
      expect(l10n.recoveryVerify, 'Verify');
      expect(l10n.recoverySentTo('me@gmail.test'), 'Sent to me@gmail.test');
      expect(l10n.recoverySaved, 'Recovery email saved');
      expect(l10n.recoveryErrorInvalidEmail, 'Enter a valid email');
      expect(l10n.recoveryErrorSameSystem, 'Use an address outside this mail service');
      expect(l10n.recoveryErrorWrongCode, 'Wrong code');
      expect(l10n.recoveryErrorCodeExpired, 'Code expired');
      expect(l10n.recoveryErrorTooMany, 'Too many attempts. Try again later.');
      expect(l10n.recoveryErrorTryLater, 'Try again later.');
    });

    for (final locale in const [
      Locale('zh', 'Hans'), Locale('de'), Locale('fr'), Locale('it'), Locale('pt', 'BR'), Locale('ru'), Locale('vi'),
      Locale('ar'), Locale('mn'),
    ]) {
      test('$locale has its own text for every recovery string', () async {
        await AppLocalizations.load(const Locale('en', 'US'));
        final english = AppLocalizations();
        final englishTexts = [
          english.recoveryForgotPassword, english.recoveryHintMessage, english.recoveryHintAdd,
          english.recoveryHintDismiss, english.recoveryEmailHint, english.recoverySendCode,
          english.recoveryCodeHint, english.recoveryVerify, english.recoverySentTo('x'), english.recoverySaved,
          english.recoveryErrorInvalidEmail, english.recoveryErrorSameSystem, english.recoveryErrorWrongCode,
          english.recoveryErrorCodeExpired, english.recoveryErrorTooMany, english.recoveryErrorTryLater,
        ];
        await AppLocalizations.load(locale);
        final l10n = AppLocalizations();
        final texts = [
          l10n.recoveryForgotPassword, l10n.recoveryHintMessage, l10n.recoveryHintAdd, l10n.recoveryHintDismiss,
          l10n.recoveryEmailHint, l10n.recoverySendCode, l10n.recoveryCodeHint, l10n.recoveryVerify,
          l10n.recoverySentTo('x'), l10n.recoverySaved, l10n.recoveryErrorInvalidEmail,
          l10n.recoveryErrorSameSystem, l10n.recoveryErrorWrongCode, l10n.recoveryErrorCodeExpired,
          l10n.recoveryErrorTooMany, l10n.recoveryErrorTryLater,
        ];
        for (var i = 0; i < texts.length; i++) {
          expect(texts[i], isNotEmpty);
          expect(texts[i], isNot(englishTexts[i]), reason: '$locale string #$i is still English');
        }
        expect(l10n.recoverySentTo('me@gmail.test'), contains('me@gmail.test'));
      });
    }

    tearDownAll(() => AppLocalizations.load(LocalizationService.defaultLocale));
  });
}
