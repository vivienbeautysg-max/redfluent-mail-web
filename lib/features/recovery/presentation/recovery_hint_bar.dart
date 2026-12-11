import 'package:core/presentation/utils/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_model.dart';
import 'package:tmail_ui_user/features/recovery/presentation/recovery_hint_session.dart';
import 'package:tmail_ui_user/main/localizations/app_localizations.dart';

/// Colours of the bar for one brightness. Every text colour is set together with the background it sits on and
/// every pair has a contrast ratio of at least 4.5 (checked by the tests, both brightnesses).
class RecoveryBarColors {
  final Color background;
  final Color border;
  final Color text;
  final Color mutedText;
  final Color errorText;
  final Color linkText;
  final Color fieldBackground;
  final Color fieldText;
  final Color fieldHint;
  final Color buttonBackground;
  final Color buttonText;

  const RecoveryBarColors({
    required this.background,
    required this.border,
    required this.text,
    required this.mutedText,
    required this.errorText,
    required this.linkText,
    required this.fieldBackground,
    required this.fieldText,
    required this.fieldHint,
    required this.buttonBackground,
    required this.buttonText,
  });

  static const light = RecoveryBarColors(
    background: Color(0xFFEEF4FD),
    border: Color(0xFFB9CFEF),
    text: Color(0xFF1B1F23),
    mutedText: Color(0xFF475467),
    errorText: Color(0xFFB42318),
    linkText: Color(0xFF0A55B8),
    fieldBackground: Color(0xFFFFFFFF),
    fieldText: Color(0xFF1B1F23),
    fieldHint: Color(0xFF596273),
    buttonBackground: Color(0xFF0A55B8),
    buttonText: Color(0xFFFFFFFF),
  );

  static const dark = RecoveryBarColors(
    background: Color(0xFF1F2733),
    border: Color(0xFF3A475A),
    text: Color(0xFFF2F4F7),
    mutedText: Color(0xFFB6BFCC),
    errorText: Color(0xFFFDA29B),
    linkText: Color(0xFF8AB8FF),
    fieldBackground: Color(0xFF111827),
    fieldText: Color(0xFFF2F4F7),
    fieldHint: Color(0xFFA7B0BE),
    buttonBackground: Color(0xFF8AB8FF),
    buttonText: Color(0xFF0B1220),
  );

  static RecoveryBarColors of(Brightness brightness) => brightness == Brightness.dark ? dark : light;

  /// (text colour, background it is drawn on) - what the contrast test walks through.
  List<(Color, Color)> get textOnBackground => [
        (text, background),
        (mutedText, background),
        (errorText, background),
        (linkText, background),
        (fieldText, fieldBackground),
        (fieldHint, fieldBackground),
        (buttonText, buttonBackground),
      ];
}

/// The slim, non-modal bar above the message list that offers a signed-in mailbox without a verified recovery
/// email to add one (rf23). One in-flow row (wrapping on phones): no dialog, overlay, snackbar or toast, and it never
/// takes the focus by itself.
class RecoveryHintBar extends StatefulWidget {
  /// The signed-in mailbox address; empty (not signed in yet) shows nothing.
  final String address;

  /// This session's own Basic `Authorization` header; null (OIDC, signed out) shows nothing.
  final String? Function() authorization;

  /// Tests give their own model; the app uses the one of this session ([RecoveryHintSession]).
  final RecoveryHintModel? model;

  const RecoveryHintBar({
    Key? key,
    required this.address,
    required this.authorization,
    this.model,
  }) : super(key: key);

  @override
  State<RecoveryHintBar> createState() => _RecoveryHintBarState();
}

class _RecoveryHintBarState extends State<RecoveryHintBar> {
  late RecoveryHintModel? _model;
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();

  /// The user pressed something in this bar: only then may a new field take the focus (never on first build).
  bool _interacted = false;

  @override
  void initState() {
    super.initState();
    _model = _modelFor(widget);
    _emailController.text = _model?.emailDraft ?? '';
    _model?.start();
  }

  RecoveryHintModel? _modelFor(RecoveryHintBar bar) {
    if (bar.model != null) return bar.model;
    if (bar.address.trim().isEmpty) return null;
    return RecoveryHintSession.of(bar.address, bar.authorization);
  }

  @override
  void didUpdateWidget(RecoveryHintBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.address != widget.address || oldWidget.model != widget.model) {
      _model = _modelFor(widget);
      _model?.start();
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    if (model == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        if (!model.visible) return const SizedBox.shrink();
        final colors = RecoveryBarColors.of(Theme.of(context).brightness);
        return Container(
          key: const ValueKey('recovery_hint_bar'),
          width: double.infinity,
          padding: const EdgeInsetsDirectional.only(start: 16, end: 4, top: 4, bottom: 4),
          decoration: BoxDecoration(
            color: colors.background,
            border: Border(bottom: BorderSide(color: colors.border)),
          ),
          child: _content(context, model, colors),
        );
      },
    );
  }

  Widget _content(BuildContext context, RecoveryHintModel model, RecoveryBarColors colors) {
    final l10n = AppLocalizations.of(context);
    final style = ThemeUtils.defaultTextStyleInterFont.copyWith(color: colors.text, fontSize: 14, height: 1.3);
    switch (model.step) {
      case RecoveryHintStep.hidden:
        return const SizedBox.shrink();
      case RecoveryHintStep.prompt:
        return _row(model, colors, [
          Expanded(child: Text(l10n.recoveryHintMessage, style: style)),
          const SizedBox(width: 8),
          _button(
            key: 'recovery_hint_add',
            label: l10n.recoveryHintAdd,
            colors: colors,
            onPressed: () {
              _interacted = true;
              model.add();
            },
          ),
        ], l10n);
      case RecoveryHintStep.email:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _row(model, colors, [
              Expanded(
                child: _field(
                  key: 'recovery_hint_email',
                  controller: _emailController,
                  hint: l10n.recoveryEmailHint,
                  colors: colors,
                  keyboardType: TextInputType.emailAddress,
                  onSubmitted: (_) => _sendCode(model),
                ),
              ),
              const SizedBox(width: 8),
              _button(
                key: 'recovery_hint_send',
                label: l10n.recoverySendCode,
                colors: colors,
                onPressed: model.busy ? null : () => _sendCode(model),
              ),
            ], l10n),
            _errorLine(model, colors, l10n),
          ],
        );
      case RecoveryHintStep.code:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _row(model, colors, [
              Expanded(
                child: _field(
                  key: 'recovery_hint_code',
                  controller: _codeController,
                  hint: l10n.recoveryCodeHint,
                  colors: colors,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  onSubmitted: (_) => _verify(model),
                ),
              ),
              const SizedBox(width: 8),
              _button(
                key: 'recovery_hint_verify',
                label: l10n.recoveryVerify,
                colors: colors,
                onPressed: model.busy ? null : () => _verify(model),
              ),
            ], l10n),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12, bottom: 4),
              child: Text(
                l10n.recoverySentTo(model.sentTo),
                key: const ValueKey('recovery_hint_sent_to'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: colors.mutedText, fontSize: 13),
              ),
            ),
            _errorLine(model, colors, l10n),
          ],
        );
      case RecoveryHintStep.saved:
        return Padding(
          padding: const EdgeInsetsDirectional.only(top: 8, bottom: 8, end: 12),
          child: Text(
            l10n.recoverySaved,
            key: const ValueKey('recovery_hint_saved'),
            style: style,
          ),
        );
    }
  }

  /// A row of [children] followed by the close button.
  Widget _row(RecoveryHintModel model, RecoveryBarColors colors, List<Widget> children, AppLocalizations l10n) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ...children,
        IconButton(
          key: const ValueKey('recovery_hint_dismiss'),
          onPressed: model.dismiss,
          icon: Icon(Icons.close, size: 18, color: colors.mutedText, semanticLabel: l10n.recoveryHintDismiss),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        ),
      ],
    );
  }

  Widget _errorLine(RecoveryHintModel model, RecoveryBarColors colors, AppLocalizations l10n) {
    final error = model.error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12, bottom: 6),
      child: Text(
        errorText(l10n, error),
        key: const ValueKey('recovery_hint_error'),
        style: ThemeUtils.defaultTextStyleInterFont.copyWith(color: colors.errorText, fontSize: 13, height: 1.3),
      ),
    );
  }

  /// The inline error of [error] in the current language.
  static String errorText(AppLocalizations l10n, RecoveryHintError error) {
    switch (error) {
      case RecoveryHintError.invalidEmail:
        return l10n.recoveryErrorInvalidEmail;
      case RecoveryHintError.sameSystem:
        return l10n.recoveryErrorSameSystem;
      case RecoveryHintError.wrongCode:
        return l10n.recoveryErrorWrongCode;
      case RecoveryHintError.expired:
        return l10n.recoveryErrorCodeExpired;
      case RecoveryHintError.tooMany:
        return l10n.recoveryErrorTooMany;
      case RecoveryHintError.tryLater:
        return l10n.recoveryErrorTryLater;
    }
  }

  void _sendCode(RecoveryHintModel model) {
    _interacted = true;
    _codeController.clear();
    model.submitEmail(_emailController.text);
  }

  void _verify(RecoveryHintModel model) {
    _interacted = true;
    model.submitCode(_codeController.text);
  }

  Widget _button({
    required String key,
    required String label,
    required RecoveryBarColors colors,
    required VoidCallback? onPressed,
  }) {
    // Same colours enabled or waiting, so the label keeps its contrast while a request is on its way.
    final background = WidgetStatePropertyAll<Color>(colors.buttonBackground);
    final foreground = WidgetStatePropertyAll<Color>(colors.buttonText);
    return ElevatedButton(
      key: ValueKey(key),
      onPressed: onPressed,
      style: ButtonStyle(
        backgroundColor: background,
        foregroundColor: foreground,
        elevation: const WidgetStatePropertyAll<double>(0),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 36)),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.symmetric(horizontal: 14)),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
        ),
      ),
      child: Text(
        label,
        style: ThemeUtils.defaultTextStyleInterFont.copyWith(
          color: colors.buttonText,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _field({
    required String key,
    required TextEditingController controller,
    required String hint,
    required RecoveryBarColors colors,
    required TextInputType keyboardType,
    required ValueChanged<String> onSubmitted,
    int? maxLength,
    List<TextInputFormatter>? formatters,
  }) {
    final textStyle = ThemeUtils.defaultTextStyleInterFont.copyWith(color: colors.fieldText, fontSize: 14);
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: color),
        );
    return SizedBox(
      height: 40,
      child: TextField(
        key: ValueKey(key),
        controller: controller,
        // A field that appears because of a press in this bar may take the focus; one that is built on its own
        // (the page was rebuilt) never does.
        autofocus: _interacted,
        keyboardType: keyboardType,
        textInputAction: TextInputAction.send,
        autocorrect: false,
        enableSuggestions: false,
        maxLength: maxLength,
        inputFormatters: formatters,
        onSubmitted: onSubmitted,
        style: textStyle,
        cursorColor: colors.linkText,
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          filled: true,
          fillColor: colors.fieldBackground,
          hintText: hint,
          hintStyle: textStyle.copyWith(color: colors.fieldHint),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          enabledBorder: border(colors.border),
          focusedBorder: border(colors.linkText),
        ),
      ),
    );
  }
}
