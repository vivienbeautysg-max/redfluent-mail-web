import 'package:core/presentation/views/html_viewer/iframe_touch_scroller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// rf22: a finger on the message body (an iframe) must move the email view exactly as a finger on the view
// itself does: step for step while it is down, then the platform's fling. Upstream animated 50 ms towards
// every step instead, which never moved while steps kept coming once a frame, then jumped on lift.
void main() {
  Future<ScrollController> pumpView(WidgetTester tester, {double contentHeight = 5000}) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          height: 600,
          width: 300,
          child: SingleChildScrollView(
            controller: controller,
            child: SizedBox(height: contentHeight, width: 300),
          ),
        ),
      ),
    ));
    return controller;
  }

  IframeTouchScroller scrollerFor(WidgetTester tester) {
    final context = tester.element(find.byType(SingleChildScrollView));
    return IframeTouchScroller(
      velocityTrackerBuilder: () => ScrollConfiguration.of(context)
          .velocityTrackerBuilder(context)(const PointerDownEvent(kind: PointerDeviceKind.touch)),
    );
  }

  /// Moves the finger through [ys], one step a frame (16 ms), from [t]; returns the time of the last step.
  Future<double> drag(WidgetTester tester, IframeTouchScroller scroller, List<double> ys, double t,
      {void Function(double y)? afterEachFrame}) async {
    for (final y in ys) {
      t += 16;
      scroller.move(y: y, timeMs: t);
      await tester.pump(const Duration(milliseconds: 16));
      afterEachFrame?.call(y);
    }
    return t;
  }

  testWidgets('the content follows the finger step for step while it is down', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    expect(scroller.isTracking, isTrue);
    await drag(tester, scroller, const [490, 470, 430, 400, 395, 300], 0,
        afterEachFrame: (y) => expect(controller.offset, 500 - y, reason: 'finger at $y'));
  });

  testWidgets('moving back down moves the content back with it', (tester) async {
    final controller = await pumpView(tester);
    controller.jumpTo(1000);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 200, timeMs: 0);
    await drag(tester, scroller, const [230, 300, 420], 0,
        afterEachFrame: (y) => expect(controller.offset, 1000 - (y - 200), reason: 'finger at $y'));
  });

  testWidgets('a quick lift flings the content on', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final t = await drag(tester, scroller, const [460, 420, 380, 340, 300, 260], 0);
    expect(controller.offset, 240);
    scroller.end(timeMs: t + 8);
    await tester.pump(); // the fling's first frame starts its clock
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.offset, greaterThan(300), reason: 'still moving after the lift');
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(500), reason: 'about 2500 px/s carries it well on');
    expect(scroller.isTracking, isFalse);
  });

  testWidgets('a finger that stopped before lifting does not fling', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final t = await drag(tester, scroller, const [460, 420, 380, 340], 0);
    await tester.pump(const Duration(milliseconds: 120));
    scroller.end(timeMs: t + 120);
    await tester.pumpAndSettle();
    expect(controller.offset, 160);
  });

  testWidgets('a finger that rested before lifting does not fling, even when the page hears of it late',
      (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final t = await drag(tester, scroller, const [460, 420, 380, 340], 0);
    // the body saw the lift 300 ms after the last move; its message reaches the page at once
    scroller.end(timeMs: t + 300);
    await tester.pumpAndSettle();
    expect(controller.offset, 160);
  });

  testWidgets('a quick twitch shorter than a touch slop does not fling (a tap that slipped)', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final t = await drag(tester, scroller, const [494, 488], 0);
    expect(controller.offset, 12);
    scroller.end(timeMs: t + 4);
    await tester.pumpAndSettle();
    expect(controller.offset, 12);
  });

  testWidgets('a cancelled touch does not fling', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final t = await drag(tester, scroller, const [460, 420, 380, 340], 0);
    scroller.end(timeMs: t + 8, cancelled: true);
    await tester.pumpAndSettle();
    expect(controller.offset, 160);
  });

  testWidgets('a touch stops a running fling, and lifting without moving leaves it there', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    var t = await drag(tester, scroller, const [460, 420, 380, 340, 300], 0);
    scroller.end(timeMs: t + 8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final flung = controller.offset;
    expect(flung, greaterThan(200), reason: 'the fling is running');
    t += 58;
    scroller.start(controller, y: 400, timeMs: t);
    await tester.pump(const Duration(milliseconds: 16));
    final held = controller.offset;
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.offset, held, reason: 'the touch holds the fling');
    scroller.end(timeMs: t + 216);
    await tester.pumpAndSettle();
    expect(controller.offset, held, reason: 'a tap does not scroll');
  });

  testWidgets('android: pulling down at the top stays at the top', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 200, timeMs: 0);
    await drag(tester, scroller, const [260, 320], 0, afterEachFrame: (_) => expect(controller.offset, 0));
  });

  testWidgets('iOS: pulling down at the top stretches past it and springs back on lift', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 200, timeMs: 0);
    final t = await drag(tester, scroller, const [240, 280, 320], 0);
    expect(controller.offset, lessThan(-20), reason: 'the bounce of iOS');
    scroller.end(timeMs: t + 8);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS: the content still follows the finger', (tester) async {
    final controller = await pumpView(tester);
    controller.jumpTo(1000);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final offsets = <double>[];
    await drag(tester, scroller, const [480, 440, 400, 300], 0, afterEachFrame: (_) => offsets.add(controller.offset));
    // iOS eases into a drag on its first step (as for a finger on the view itself), then follows exactly
    expect(offsets[0], inInclusiveRange(1000.5, 1020));
    expect(offsets[1] - offsets[0], closeTo(40, 1e-6));
    expect(offsets[2] - offsets[1], closeTo(40, 1e-6));
    expect(offsets[3] - offsets[2], closeTo(100, 1e-6));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS: a touch while it springs back, lifted without moving, still lets it settle at the top',
      (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 200, timeMs: 0);
    final t = await drag(tester, scroller, const [240, 280, 320], 0);
    scroller.end(timeMs: t + 8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    scroller.start(controller, y: 300, timeMs: t + 40);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.offset, lessThan(0), reason: 'held past the top');
    scroller.end(timeMs: t + 140);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  group('messages from the body document', () {
    Map<String, dynamic> at(double y, double t) => {'view': 'v', 'y': y, 't': t};

    testWidgets('start, moves and lift drive the view', (tester) async {
      final controller = await pumpView(tester);
      final scroller = scrollerFor(tester);
      expect(scroller.handleMessage(controller, 'toDart: onTouchDragStart', at(500, 0)), isTrue);
      expect(scroller.isTracking, isTrue);
      var t = 0.0;
      for (final y in const [470.0, 430.0, 400.0]) {
        t += 16;
        expect(scroller.handleMessage(controller, 'toDart: onTouchDragMove', at(y, t)), isTrue);
        await tester.pump(const Duration(milliseconds: 16));
        expect(controller.offset, 500 - y);
      }
      expect(scroller.handleMessage(controller, 'toDart: onTouchDragEnd', at(400, t + 8)), isTrue);
      expect(scroller.isTracking, isFalse);
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(150), reason: 'flung on');
    });

    testWidgets('a cancel message does not fling', (tester) async {
      final controller = await pumpView(tester);
      final scroller = scrollerFor(tester);
      scroller.handleMessage(controller, 'toDart: onTouchDragStart', at(500, 0));
      var t = 0.0;
      for (final y in const [470.0, 430.0, 400.0]) {
        t += 16;
        scroller.handleMessage(controller, 'toDart: onTouchDragMove', at(y, t));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scroller.handleMessage(controller, 'toDart: onTouchDragCancel', at(400, t + 8)), isTrue);
      expect(scroller.isTracking, isFalse);
      await tester.pumpAndSettle();
      expect(controller.offset, 100);
    });

    testWidgets('JSON numbers may be whole', (tester) async {
      final controller = await pumpView(tester);
      final scroller = scrollerFor(tester);
      scroller.handleMessage(controller, 'toDart: onTouchDragStart', {'y': 500, 't': 0});
      scroller.handleMessage(controller, 'toDart: onTouchDragMove', {'y': 450, 't': 16});
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, 50);
    });

    testWidgets("other messages are not the finger's", (tester) async {
      final controller = await pumpView(tester);
      final scroller = scrollerFor(tester);
      expect(scroller.handleMessage(controller, 'toDart: onScrollChanged', {'deltaY': 40}), isFalse);
      expect(scroller.handleMessage(controller, 'toDart: htmlHeight', {'height': 900}), isFalse);
      expect(scroller.handleMessage(controller, null, at(1, 1)), isFalse);
      expect(scroller.handleMessage(controller, 12, at(1, 1)), isFalse);
      expect(scroller.isTracking, isFalse);
    });

    testWidgets('a malformed finger message, or one with no scroll view, is swallowed and does nothing',
        (tester) async {
      final controller = await pumpView(tester);
      final scroller = scrollerFor(tester);
      expect(scroller.handleMessage(controller, 'toDart: onTouchDragStart', {'t': 0}), isTrue);
      expect(scroller.handleMessage(controller, 'toDart: onTouchDragStart', {'y': '500', 't': 0}), isTrue);
      expect(scroller.handleMessage(controller, 'toDart: onTouchDragStart', 'y=500'), isTrue);
      expect(scroller.handleMessage(null, 'toDart: onTouchDragStart', at(500, 0)), isTrue);
      expect(scroller.isTracking, isFalse);
    });
  });

  testWidgets('a view too short to scroll ignores the finger', (tester) async {
    final controller = await pumpView(tester, contentHeight: 300);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    expect(scroller.isTracking, isFalse);
    await drag(tester, scroller, const [450, 400], 0);
    expect(controller.offset, 0);
  });

  testWidgets('no scroll view attached: nothing happens, nothing throws', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final scroller = IframeTouchScroller(velocityTrackerBuilder: () => VelocityTracker.withKind(PointerDeviceKind.touch));
    scroller.start(controller, y: 500, timeMs: 0);
    scroller.move(y: 400, timeMs: 16);
    scroller.end(timeMs: 32);
    scroller.cancel();
    expect(scroller.isTracking, isFalse);
  });

  testWidgets('letting go mid-drag (the body goes away) stops there and ignores later steps', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    final t = await drag(tester, scroller, const [460, 420, 380], 0);
    scroller.cancel();
    expect(scroller.isTracking, isFalse);
    scroller.move(y: 200, timeMs: t + 16);
    scroller.end(timeMs: t + 32);
    await tester.pumpAndSettle();
    expect(controller.offset, 120);
  });

  testWidgets('the view rebuilt with a new scroll position mid-drag: the old drag is dropped', (tester) async {
    final controller = await pumpView(tester);
    final scroller = scrollerFor(tester);
    scroller.start(controller, y: 500, timeMs: 0);
    await drag(tester, scroller, const [460, 420], 0);
    await tester.pumpWidget(const SizedBox());
    expect(scroller.isTracking, isFalse);
    scroller.move(y: 300, timeMs: 80);
    scroller.end(timeMs: 96);
    scroller.cancel(); // what the body does after the frame it went away in
    expect(tester.takeException(), isNull);
  });
}
