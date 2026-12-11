import 'package:core/presentation/extensions/color_extension.dart';
import 'package:core/presentation/utils/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:tmail_ui_user/features/recovery/data/recovery_api.dart';
import 'package:tmail_ui_user/main/localizations/app_localizations.dart';
import 'package:tmail_ui_user/main/utils/app_utils.dart';

/// Whether the sign-in page shows "Forgot password?" (rf23): true only when `GET /rf-recovery/v1/status` of the
/// webmail's own origin answered `{"enabled": true}`; anything else (kill switch off, 404, network error, no http
/// page) keeps the link hidden. Asked again each time the sign-in page is built until it has answered yes.
class ForgotPasswordStatus extends ValueNotifier<bool> {
  /// Room the link takes in the fixed-height sign-in card (12 above + 28 for the link).
  static const double extraHeight = 40;

  static final ForgotPasswordStatus instance = ForgotPasswordStatus._(DioRecoveryApi());

  final RecoveryApi _api;
  bool _asking = false;

  ForgotPasswordStatus._(this._api) : super(false);

  @visibleForTesting
  ForgotPasswordStatus.withApi(RecoveryApi api) : this._(api);

  Future<void> ensureLoaded() async {
    if (value || _asking) return;
    _asking = true;
    try {
      final enabled = await _api.isEnabled();
      if (enabled) value = true;
    } finally {
      _asking = false;
    }
  }
}

/// Sign-in page: "Forgot password?" opens /account/reset/ of the same origin in the same tab. Same look as the
/// other small links of the page (14 px, the sign-in blue).
class ForgotPasswordLinkWidget extends StatefulWidget {
  final ForgotPasswordStatus? status;

  const ForgotPasswordLinkWidget({Key? key, this.status}) : super(key: key);

  @override
  State<ForgotPasswordLinkWidget> createState() => _ForgotPasswordLinkWidgetState();
}

class _ForgotPasswordLinkWidgetState extends State<ForgotPasswordLinkWidget> {
  ForgotPasswordStatus get _status => widget.status ?? ForgotPasswordStatus.instance;

  @override
  void initState() {
    super.initState();
    _status.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _status,
      builder: (context, enabled, _) {
        if (!enabled) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            height: ForgotPasswordStatus.extraHeight - 12,
            child: InkWell(
              key: const ValueKey('forgot_password_link'),
              onTap: AppUtils.openForgotPasswordPage,
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              child: Center(
                widthFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    AppLocalizations.of(context).recoveryForgotPassword,
                    style: ThemeUtils.defaultTextStyleInterFont.copyWith(
                      color: AppColor.loginTextFieldFocusedBorder,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
