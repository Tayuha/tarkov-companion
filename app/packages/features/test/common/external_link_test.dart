import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

const _wikiUrl =
    'https://escapefromtarkov.fandom.com/wiki/Big_Customer';

Future<void> pumpLink(
  WidgetTester tester, {
  required ExternalUrlLauncher launcher,
  String url = _wikiUrl,
  Key key = const Key('external-link'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: Center(
          child: ExternalLink(key: key, url: url, label: url, launcher: launcher),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

TextStyle linkStyle(WidgetTester tester) {
  final text = tester.widget<Text>(
    find
        .descendant(
          of: find.byType(ExternalLink),
          matching: find.byType(Text),
        )
        .first,
  );
  return text.style!;
}

void main() {
  testWidgets('the fake launcher receives the exact URL', (tester) async {
    final calls = <Uri>[];
    await pumpLink(
      tester,
      launcher: (url) async {
        calls.add(url);
        return true;
      },
    );

    await tester.tap(find.byType(ExternalLink));
    await tester.pumpAndSettle();

    expect(calls, <Uri>[Uri.parse(_wikiUrl)]);
    expect(find.textContaining('Couldn\'t open'), findsNothing);
  });

  testWidgets('only http and https URLs reach the launcher', (tester) async {
    final calls = <Uri>[];
    await pumpLink(
      tester,
      url: 'javascript:alert(1)',
      launcher: (url) async {
        calls.add(url);
        return true;
      },
    );

    await tester.tap(find.byType(ExternalLink));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(
      find.text('Only http and https links can be opened.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed launch shows the inline failure message', (
    tester,
  ) async {
    await pumpLink(
      tester,
      key: const Key('failing-link'),
      launcher: (url) async => false,
    );

    await tester.tap(find.byKey(const Key('failing-link')));
    await tester.pumpAndSettle();

    expect(
      find.text("Couldn't open this link in your browser."),
      findsOneWidget,
    );
  });

  testWidgets('a throwing launcher is treated as a failed launch', (
    tester,
  ) async {
    await pumpLink(
      tester,
      launcher: (url) async => throw PlatformException(code: 'no-handler'),
    );

    await tester.tap(find.byType(ExternalLink));
    await tester.pumpAndSettle();

    expect(
      find.text("Couldn't open this link in your browser."),
      findsOneWidget,
    );
  });

  testWidgets('Enter and Space activate the focused link', (tester) async {
    final calls = <Uri>[];
    await pumpLink(
      tester,
      launcher: (url) async {
        calls.add(url);
        return true;
      },
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(calls, <Uri>[Uri.parse(_wikiUrl)]);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(calls, hasLength(2));
  });

  testWidgets('the link is underlined and shows the focus ring on Tab', (
    tester,
  ) async {
    await pumpLink(tester, launcher: (url) async => true);

    final tokens = const AppTokens.phosphor();
    expect(linkStyle(tester).decoration, TextDecoration.underline);
    expect(linkStyle(tester).color, tokens.info);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(linkStyle(tester).color, tokens.accent);
    final container = tester.widget<AnimatedContainer>(
      find
          .descendant(
            of: find.byType(ExternalLink),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    final border = (container.decoration! as BoxDecoration).border! as Border;
    expect(border.top.color, tokens.focusRing);
    expect(border.top.width, tokens.focusRingWidth);
  });

  testWidgets('hover accents the link and leaving restores the info colour', (
    tester,
  ) async {
    await pumpLink(tester, launcher: (url) async => true);

    final tokens = const AppTokens.phosphor();
    final center = tester.getCenter(find.byType(ExternalLink));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    await mouse.moveTo(center);
    await tester.pumpAndSettle();
    expect(linkStyle(tester).color, tokens.accent);

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(linkStyle(tester).color, tokens.info);
  });
}
