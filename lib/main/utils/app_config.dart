import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:tmail_ui_user/features/login/data/network/config/oidc_constant.dart';

class AppConfig {
  const AppConfig._();

  static const int defaultMinInputLengthAutocomplete = 3;
  static const int warningAttachmentFileSizeInMegabytes = 10;
  static const int defaultLimitAutocomplete = 8;

  static const String appDashboardConfigurationPath = "configurations/app_dashboard.json";
  static const String attachmentKeywordsConfigurationPath = "configurations/attachment_keywords.json";
  static const String iOSKeychainSharingGroupId = 'KUT463DS29.com.linagora.ios.teammail.shared';
  static const String iOSKeychainSharingService = 'com.linagora.ios.teammail.sessions';
  static const String saasPlatform = 'saas';
  /// Redfluent Mail's privacy policy where there is no webmail host (the mobile apps' welcome page).
  static const String linagoraPrivacyUrl = 'https://mail.redfluent.com/legal/privacy/';
  /// Privacy policy page, served by the gateway on every webmail host (mail.redfluent.com, mail.<customer domain>).
  static const String privacyPolicyPath = '/legal/privacy/';
  static const String sourceCodeUrl = 'https://github.com/vivienbeautysg-max/redfluent-mail-web';
  /// Self-service password page, served by the gateway on the webmail's own origin.
  static const String changePasswordPath = '/account/password/';
  /// Apple Mail setup guide (iPhone / iPad / Mac), served by the gateway on every webmail host.
  static const String setupGuidePath = '/guide/';
  /// The guide where there is no webmail host (mobile apps, VM tests).
  static const String setupGuideFallbackUrl = 'https://mail.redfluent.com/guide/';
  /// AI access page (the user's keys for their own AI tools), served by the gateway on every webmail host.
  static const String aiAccessPath = '/account/ai/';
  /// The AI access page where there is no webmail host (mobile apps, VM tests).
  static const String aiAccessFallbackUrl = 'https://mail.redfluent.com/account/ai/';
  /// Self-service password reset page, served by the gateway on the webmail's own origin (rf23).
  static const String forgotPasswordPath = '/account/reset/';
  /// The recovery service, served by the gateway on the webmail's own origin (rf23): /rf-recovery/v1/<name>.
  static const String recoveryServicePath = '/rf-recovery/v1/';
  static const String saasRegistrationUrl = 'https://sign-up.twake.app';
  static const String saasJmapServerUrl = 'https://jmap.twake.app';

  static Uri changePasswordUri([Uri? base]) => (base ?? Uri.base).resolve(changePasswordPath);

  /// The privacy policy on the webmail's own origin, so a customer's staff stay on mail.<their domain>;
  /// [linagoraPrivacyUrl] when the page has no http(s) host (mobile apps, VM tests).
  static String privacyPolicyUrl([Uri? base]) =>
      _onWebmailHost(privacyPolicyPath, linagoraPrivacyUrl, base);

  /// The Apple Mail setup guide on the webmail's own origin; [setupGuideFallbackUrl] without an http(s) host.
  static String setupGuideUrl([Uri? base]) =>
      _onWebmailHost(setupGuidePath, setupGuideFallbackUrl, base);

  /// The AI access page on the webmail's own origin; [aiAccessFallbackUrl] without an http(s) host.
  static String aiAccessUrl([Uri? base]) =>
      _onWebmailHost(aiAccessPath, aiAccessFallbackUrl, base);

  /// The reset page on the webmail's own origin; null where there is no http(s) host (mobile apps, VM tests).
  static Uri? forgotPasswordUri([Uri? base]) => _sameOrigin(forgotPasswordPath, base);

  /// One route of the recovery service on the webmail's own origin; null where there is no http(s) host.
  static Uri? recoveryUri(String name, [Uri? base]) => _sameOrigin('$recoveryServicePath$name', base);

  static Uri? _sameOrigin(String path, Uri? base) {
    final page = base ?? _currentPage();
    if (page == null || !(page.isScheme('https') || page.isScheme('http')) || page.host.isEmpty) {
      return null;
    }
    return page.resolve(path);
  }

  static String _onWebmailHost(String path, String fallback, Uri? base) {
    final page = base ?? _currentPage();
    if (page == null || !(page.isScheme('https') || page.isScheme('http')) || page.host.isEmpty) {
      return fallback;
    }
    return page.resolve(path).toString();
  }

  static Uri? _currentPage() {
    try {
      return Uri.base;
    } catch (_) {
      return null;
    }
  }

  static String get baseUrl => dotenv.get('SERVER_URL', fallback: '');
  static String get domainRedirectUrl => dotenv.get('DOMAIN_REDIRECT_URL', fallback: '');
  static String get webOidcClientId => dotenv.get('WEB_OIDC_CLIENT_ID', fallback: '');
  static bool get appGridDashboardAvailable {
    final supported = dotenv.get('APP_GRID_AVAILABLE', fallback: 'unsupported');
    if (supported == 'supported') {
      return true;
    }
    return false;
  }
  static bool get fcmAvailable {
    final supportedOtherPlatform = dotenv.get('FCM_AVAILABLE', fallback: 'unsupported');
    final supportedIOSPlatform = dotenv.get('IOS_FCM', fallback: 'unsupported');
    if (kIsWeb) return supportedOtherPlatform == 'supported';
    if (Platform.isIOS) {
      return supportedIOSPlatform == 'supported';
    } else {
      return supportedOtherPlatform == 'supported';
    }
  }
  static List<String> get oidcScopes {
    try {
      final envScopes = dotenv.get('OIDC_SCOPES', fallback: '');

      if (envScopes.isNotEmpty) {
        return envScopes.split(',');
      }

      return OIDCConstant.oidcScope;
    } catch (e) {
      return OIDCConstant.oidcScope;
    }
  }

  static String? get forwardWarningMessage {
    final forwardWarningMessage = dotenv.get(
      'FORWARD_WARNING_MESSAGE',
      fallback: '',
    );

    if (forwardWarningMessage.trim().isEmpty) {
      return null;
    }

    return forwardWarningMessage;
  }

  static String get _platformEnv => dotenv.get('PLATFORM', fallback: 'other');

  static bool get isSaasPlatForm => _platformEnv.toLowerCase() == saasPlatform;

  static bool get isWebSocketEchoPingEnabled => dotenv.get('WS_ECHO_PING', fallback: 'false') == 'true';

  static bool get isCozyIntegrationEnabled => dotenv.get('COZY_INTEGRATION', fallback: 'false') == 'true';

  static String get cozyExternalBridgeVersion => dotenv.get('COZY_EXTERNAL_BRIDGE_VERSION', fallback: '1.3.0');

  static bool get isForceEmailQueryEnabled =>
      dotenv.get('FORCE_EMAIL_QUERY', fallback: 'false') == 'true';

  /// Hosts an openApp deep link may point the app to.
  static List<String> get deepLinkAllowedHosts => [
    Uri.parse(saasRegistrationUrl).host,
    Uri.parse(saasJmapServerUrl).host,
  ];
}