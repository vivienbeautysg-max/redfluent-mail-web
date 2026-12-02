import 'package:core/utils/platform_info.dart';
import 'package:flutter_test/flutter_test.dart';

// rf21: iPadOS Safari and iPhone "Request Desktop Website" report a Mac user
// agent. The browser's own answer to "is the primary input a finger" makes them
// touch devices all the same.
void main() {
  group('PlatformInfo touch device beyond the user agent (rf21)', () {
    final original = PlatformInfo.matchesMedia;
    final asked = <String>[];

    void browserSays({required bool fingerFirst}) {
      PlatformInfo.matchesMedia = (query) {
        asked.add(query);
        return fingerFirst;
      };
    }

    setUp(asked.clear);

    tearDown(() {
      PlatformInfo.matchesMedia = original;
      PlatformInfo.isTestingForWeb = false;
    });

    test('asks whether the primary input is a finger', () {
      expect(
        PlatformInfo.primaryInputTouchQuery,
        '(hover: none) and (pointer: coarse)',
      );
    });

    test('the user agent of this test run is no phone or tablet', () {
      PlatformInfo.isTestingForWeb = true;
      final ua = PlatformInfo.userAgent;
      expect(ua, isNot(contains('iphone')));
      expect(ua, isNot(contains('ipad')));
      expect(ua, isNot(contains('android')));
    });

    test('a finger-first browser with a desktop user agent is a touch device', () {
      PlatformInfo.isTestingForWeb = true;
      browserSays(fingerFirst: true);

      expect(PlatformInfo.isWebTouchDevice, isTrue);
      expect(PlatformInfo.isWebDesktop, isFalse);
      expect(PlatformInfo.isTouchPlatform, isTrue);
      expect(asked, contains(PlatformInfo.primaryInputTouchQuery));
    });

    test('a mouse or trackpad browser with a desktop user agent stays a desktop', () {
      PlatformInfo.isTestingForWeb = true;
      browserSays(fingerFirst: false);

      expect(PlatformInfo.isWebTouchDevice, isFalse);
      expect(PlatformInfo.isWebDesktop, isTrue);
      expect(PlatformInfo.isTouchPlatform, isFalse);
    });

    test('outside a browser the media query is not asked', () {
      browserSays(fingerFirst: true);

      expect(PlatformInfo.isWebTouchDevice, isFalse);
      expect(PlatformInfo.isWebDesktop, isFalse);
      expect(asked, isEmpty);
    });

    test('where the browser cannot be asked the answer is no', () {
      expect(original(PlatformInfo.primaryInputTouchQuery), isFalse);
    });
  });
}
