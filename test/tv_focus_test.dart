import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kumi/theme/app_theme.dart';
import 'package:kumi/widgets/focus_ring.dart';

Widget _harness(Widget child) {
  AppColors.setThemeBrightness(Brightness.dark);
  return MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('select key activates the focused card', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_harness(
      FocusRing(
        autofocus: true,
        onTap: () => taps++,
        child: const SizedBox(width: 120, height: 60),
      ),
    ));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(taps, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('arrow keys move focus between cards', (tester) async {
    final hits = <String>[];
    Widget card(String name) => FocusRing(
          onTap: () => hits.add(name),
          child: SizedBox(width: 120, height: 60),
        );

    await tester.pumpWidget(_harness(
      FocusTraversalGroup(
        child: Column(
          children: [
            FocusRing(
              autofocus: true,
              onTap: () => hits.add('first'),
              child: const SizedBox(width: 120, height: 60),
            ),
            card('second'),
            card('third'),
          ],
        ),
      ),
    ));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(hits, ['second']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(hits, ['second', 'third']);
  });
}
