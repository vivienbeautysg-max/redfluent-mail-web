import 'dart:convert';

import 'package:core/presentation/views/html_viewer/html_content_viewer_on_web_widget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // rf20: iPadOS Safari and "Request Desktop Website" on iPhone report a Mac. Choosing the
  // scroll script of the message body from the user agent left finger swipes over the body
  // dead there, so both listeners must always be in the body document.
  group('HtmlContentViewerOnWeb.scrollForwardingScripts', () {
    const viewId = 'rfView1234';
    final scripts = HtmlContentViewerOnWeb.scrollForwardingScripts(viewId);

    test('listens to finger swipes', () {
      expect(scripts, contains("addEventListener('touchstart', onTouchStart"));
      expect(scripts, contains("addEventListener('touchmove', onTouchMove"));
      expect(scripts, contains("addEventListener('touchend', onTouchEnd"));
    });

    test('listens to wheel and trackpad turns', () {
      expect(scripts, contains("addEventListener('wheel', onWheel"));
    });

    test('tags the steps of a finger, not those of a wheel', () {
      expect('source: "touch"'.allMatches(scripts).length, 1);
      final touchMove = scripts.substring(
        scripts.indexOf('function onTouchMove'),
        scripts.indexOf('function onTouchEnd'),
      );
      expect(touchMove, contains('source: "touch"'));
      final wheel = scripts.substring(scripts.indexOf('function onWheel'));
      expect(wheel, isNot(contains('source')));
    });

    test('addresses this view only, with the events the widget listens to', () {
      expect('"$viewId"'.allMatches(scripts).length, 3);
      expect(scripts, contains('toDart: onScrollChanged'));
      expect(scripts, contains('toDart: onScrollEnd'));
    });

    test('declares each name once (one document: a second declaration would throw)', () {
      for (final name in const [
        'let lastY',
        'let lastTime',
        'let velocity',
        'function onWheel',
        'function onTouchStart',
        'function onTouchMove',
        'function onTouchEnd',
      ]) {
        expect(name.allMatches(scripts).length, 1, reason: name);
      }
    });
  });

  group('HtmlContentViewerOnWeb.isTouchScrollMessage', () {
    test('a step from a finger glides', () {
      expect(
        HtmlContentViewerOnWeb.isTouchScrollMessage(json.decode(
          '{"view":"v","type":"toDart: onScrollChanged","deltaY":12,"source":"touch"}',
        )),
        isTrue,
      );
    });

    test('a step from a wheel jumps', () {
      expect(
        HtmlContentViewerOnWeb.isTouchScrollMessage(json.decode(
          '{"view":"v","type":"toDart: onScrollChanged","deltaY":12}',
        )),
        isFalse,
      );
      expect(HtmlContentViewerOnWeb.isTouchScrollMessage({'source': 'wheel'}), isFalse);
    });

    test('anything else is not a finger', () {
      expect(HtmlContentViewerOnWeb.isTouchScrollMessage(null), isFalse);
      expect(HtmlContentViewerOnWeb.isTouchScrollMessage('touch'), isFalse);
      expect(HtmlContentViewerOnWeb.isTouchScrollMessage(<String, dynamic>{}), isFalse);
    });
  });
}
