import 'package:core/presentation/views/html_viewer/html_content_viewer_on_web_widget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // rf20: iPadOS Safari and "Request Desktop Website" on iPhone report a Mac. Choosing the
  // scroll script of the message body from the user agent left finger swipes over the body
  // dead there, so both listeners must always be in the body document.
  // rf22: a finger is reported as itself (where it is in the page, and when) for the page to
  // drag its scroll view; a wheel still as steps.
  group('HtmlContentViewerOnWeb.scrollForwardingScripts', () {
    const viewId = 'rfView1234';
    final scripts = HtmlContentViewerOnWeb.scrollForwardingScripts(viewId);
    String part(String from, String to) => scripts.substring(scripts.indexOf(from), scripts.indexOf(to));

    test('listens to a finger from touch to lift, cancel included', () {
      expect(scripts, contains("addEventListener('touchstart', onTouchStart"));
      expect(scripts, contains("addEventListener('touchmove', onTouchMove"));
      expect(scripts, contains("addEventListener('touchend', onTouchEnd"));
      expect(scripts, contains("addEventListener('touchcancel', onTouchEnd"));
    });

    test('listens to wheel and trackpad turns', () {
      expect(scripts, contains("addEventListener('wheel', onWheel"));
    });

    test('reports where the finger is in the page, not in the body that moves under it', () {
      final pageY = part('function rfTouchPageY', 'function rfFindTouch');
      expect(pageY, contains('touch.clientY + frame.getBoundingClientRect().top'));
      expect(pageY, contains('window.frameElement'));
      expect(pageY, contains('return touch.screenY'));
    });

    test('reports each step with its time, and computes no step or speed itself', () {
      final post = part('function rfPostTouch', 'function onTouchStart');
      expect(post, contains('y: rfTouchPageY(touch)'));
      expect(post, contains('t: e.timeStamp'));
      final touch = part('let rfTouchId', 'function onWheel');
      expect(touch, isNot(contains('deltaY')));
      expect(touch, isNot(contains('velocity')));
      expect(touch, isNot(contains('lastY')));
    });

    test('follows the first finger only', () {
      final start = part('function onTouchStart', 'function onTouchMove');
      expect(start, contains('if (rfTouchId !== null'));
      expect(start, contains('rfTouchId = touch.identifier'));
      final move = part('function onTouchMove', 'function onTouchEnd');
      expect(move, contains('rfFindTouch(e.changedTouches)'));
      final end = part('function onTouchEnd', "window.addEventListener('touchstart'");
      expect(end, contains('rfFindTouch(e.changedTouches)'));
      expect(end, contains('rfTouchId = null'));
    });

    test('names the four touch events the widget handles, and the wheel step', () {
      expect(scripts, contains('rfPostTouch("onTouchDragStart", e, touch)'));
      expect(scripts, contains('rfPostTouch("onTouchDragMove", e, touch)'));
      expect(scripts, contains(
          "rfPostTouch(e.type === 'touchcancel' ? \"onTouchDragCancel\" : \"onTouchDragEnd\", e, touch)"));
      expect(scripts, contains('toDart: onScrollChanged'));
      final wheel = scripts.substring(scripts.indexOf('function onWheel'));
      expect(wheel, contains('"deltaY": deltaY'));
    });

    test('addresses this view only', () {
      expect('"$viewId"'.allMatches(scripts).length, 2);
    });

    test('declares each name once (one document: a second declaration would throw)', () {
      for (final name in const [
        'let rfTouchId',
        'function rfTouchPageY',
        'function rfFindTouch',
        'function rfPostTouch',
        'function onWheel',
        'function onTouchStart',
        'function onTouchMove',
        'function onTouchEnd',
      ]) {
        expect(name.allMatches(scripts).length, 1, reason: name);
      }
    });
  });
}
