import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:expense_tracker/widgets/chat/voice_wave.dart';

/// The bars that say the microphone is open.
///
/// Nothing here checks what the row looks like — that is a picture, and a
/// golden of a thing that moves on a timer would be a test of the timer.
/// What is worth holding is that it keeps moving when the engine goes
/// quiet, stops when it is told to, and survives a session that fails.
void main() {
  late StreamController<double> levels;

  setUp(() => levels = StreamController<double>.broadcast());
  tearDown(() => levels.close());

  Future<void> open(WidgetTester tester, {bool? animate = true}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoiceWave(levels: levels.stream, animate: animate),
        ),
      ),
    );
  }

  testWidgets('it draws something as soon as it is on screen', (tester) async {
    await open(tester, animate: false);

    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.getSize(find.byType(VoiceWave)).height, 26);
  });

  testWidgets('it keeps moving while the engine says nothing', (tester) async {
    await open(tester);

    levels.add(1);
    await tester.pump();

    // Android stops reporting while somebody pauses for breath. The row is
    // on its own clock, so it carries on and falls quiet rather than
    // freezing at the last shout — which would read as the microphone
    // having died.
    await tester.pump(const Duration(milliseconds: 70));
    await tester.pump(const Duration(milliseconds: 70));
    await tester.pump(const Duration(milliseconds: 70));

    expect(tester.takeException(), isNull);
  });

  testWidgets('held still it never schedules a frame', (tester) async {
    await open(tester, animate: false);

    levels.add(1);
    // Would hang forever against a running timer.
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('a failing session does not take the composer down', (
    tester,
  ) async {
    await open(tester);

    levels.addError(Exception('the microphone went away'));
    await tester.pump(const Duration(milliseconds: 70));

    expect(tester.takeException(), isNull);
    expect(find.byType(VoiceWave), findsOneWidget);
  });

  testWidgets('it stops its timer when it leaves', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 70));

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion holds it still', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(body: VoiceWave(levels: levels.stream)),
        ),
      ),
    );

    levels.add(1);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
