import 'package:core/utils/app_logger.dart';
import 'package:core/utils/web_renderer/canvas_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:universal_html/html.dart' as universal_html;

abstract class PlatformInfo {
  @visibleForTesting
  static bool isTestingForWeb = false;
  static bool isIntegrationTesting = false;

  static bool get isWeb => kIsWeb || isTestingForWeb;
  static bool get isLinux =>
      !isWeb && defaultTargetPlatform == TargetPlatform.linux;
  static bool get isWindows =>
      !isWeb && defaultTargetPlatform == TargetPlatform.windows;
  static bool get isMacOS =>
      !isWeb && defaultTargetPlatform == TargetPlatform.macOS;
  static bool get isFuchsia =>
      !isWeb && defaultTargetPlatform == TargetPlatform.fuchsia;
  static bool get isIOS =>
      !isWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static bool get isAndroid =>
      !isWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get isMobile => isAndroid || isIOS;
  static bool get isDesktop => isLinux || isWindows || isMacOS;
  static bool get isCanvasKit => isRendererCanvasKit;

  static String get platformNameOS {
    var platformName = '';
    if (isWeb) {
      platformName = 'Web';
    } else if (isAndroid) {
      platformName = 'Android';
    } else if (isIOS) {
      platformName = 'IOS';
    } else if (isFuchsia) {
      platformName = 'Fuchsia';
    } else if (isLinux) {
      platformName = 'Linux';
    } else if (isMacOS) {
      platformName = 'MacOS';
    } else if (isWindows) {
      platformName = 'Windows';
    }
    log('PlatformInfo::platformNameOS(): $platformName');
    return platformName;
  }

  static String get userAgent =>
      isWeb ? universal_html.window.navigator.userAgent.toLowerCase() : '';

  /// Web browser on a mobile phone
  static bool get isWebMobile =>
      isWeb && (userAgent.contains('iphone') ||
          (userAgent.contains('android') && userAgent.contains('mobile')));

  /// Web browser on a tablet device
  static bool get isWebTablet =>
      isWeb && (userAgent.contains('ipad') ||
          (userAgent.contains('android') && !userAgent.contains('mobile')));

  /// Web browser on a desktop (PC/Mac): not a touch device.
  static bool get isWebDesktop => isWeb && !isWebTouchDevice;

  /// Touch devices: a phone or tablet user agent, or (rf21) a browser whose
  /// primary input is a finger. iPadOS Safari and iPhone "Request Desktop
  /// Website" report a Mac, so the user agent alone took them for desktops.
  static bool get isWebTouchDevice =>
      isWeb && (isWebMobile || isWebTablet || _isWebPrimaryInputTouch);

  /// rf21: CSS media features describe the hardware, whatever the user agent
  /// claims. A touch laptop's primary input is its trackpad: still a desktop.
  static bool get _isWebPrimaryInputTouch =>
      isWeb && matchesMedia(primaryInputTouchQuery);

  @visibleForTesting
  static const String primaryInputTouchQuery =
      '(hover: none) and (pointer: coarse)';

  /// Whether [query] matches in this browser; false where it cannot be asked
  /// (outside a browser `window.matchMedia` throws UnimplementedError).
  @visibleForTesting
  static bool Function(String query) matchesMedia = _browserMatchesMedia;

  static bool _browserMatchesMedia(String query) {
    try {
      return universal_html.window.matchMedia(query).matches;
    } catch (_) {
      return false;
    }
  }

  /// Phone, tablet, or a web browser running on one.
  static bool get isTouchPlatform => isWebTouchDevice || isMobile;
}
