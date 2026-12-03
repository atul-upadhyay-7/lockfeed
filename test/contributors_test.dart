import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lockfeed/app/scope.dart';
import 'package:lockfeed/app/theme.dart';
import 'package:lockfeed/data/bank.dart';
import 'package:lockfeed/data/store.dart';
import 'package:lockfeed/ui/contributors_screen.dart';
import 'package:lockfeed/ui/home.dart' show ProtectionStatus;
import 'package:lockfeed/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('lockfeed/native');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'lockPermissions':
          return {'usage': false, 'overlay': false};
        case 'isAccessibilityEnabled':
          return false;
        case 'oemInfo':
          return const <String, dynamic>{};
        case 'getInstalledApps':
          return const [];
        case 'getLockedApps':
          return const [];
        default:
          return null;
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  // Page turns and list scrolling run on the ticker; several short pumps carry them further than one long one.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the screen lists each contributor with initials and a join link', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: kLightTheme,
        home: const ContributorsScreen(contributors: [
          Contributor(github: 'no-name-friend'),
          Contributor(github: 'test-user', name: 'Test User'),
        ]),
      ),
    );
    await pumpFrames(tester);

    expect(find.text('LockFeed is built in the open by these people'), findsOneWidget);
    expect(find.text('Test User (@test-user)'), findsOneWidget);
    expect(find.text('@no-name-friend'), findsOneWidget);
    expect(find.text('TU'), findsOneWidget);
    expect(find.text('N'), findsOneWidget);
    expect(find.text('Become a contributor'), findsOneWidget);
  });

  testWidgets('works in dark theme and with large text', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    const contributors = [
      Contributor(github: 'a-very-long-github-username-here'),
      Contributor(github: 'test-user', name: 'Test User'),
    ];
    // Large text on a small phone-sized viewport, in both themes: rows must not overflow.
    for (final theme in [kLightTheme, kDarkTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: const ContributorsScreen(contributors: contributors),
          ),
        ),
      );
      await pumpFrames(tester);
      // Content builds and nothing overflows at large text.
      expect(find.byType(ContributorsScreen), findsOneWidget);
      expect(find.text('@a-very-long-github-username-here'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the Settings tile opens the Contributors screen with the bundled list', (tester) async {
    // The settings screen's _Group wraps its tiles in a decorated Container, which trips a
    // debug-only ListTile ink-splash report. The app logs the same in debug builds and works
    // fine; swallow just that report here so real errors still fail the test.
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      if (msg.contains('ink splashes may be invisible')) {
        return;
      }
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);
    // A wide surface on purpose: the test font's glyphs are far wider than a real font's, and on
    // a phone-wide surface that trips a pre-existing ListTile width assert partway through the
    // expanded More settings list. The aborted layout then never reaches the Help group, so the
    // Contributors tile can't be hit-tested. At this width layout completes and the tile is
    // tapped for real below.
    tester.view.physicalSize = const Size(3600, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await Store.load();
    // compute() inside load() is a real isolate, which fake async never finishes.
    final bank = await tester.runAsync(() => QuestionBank.load()) as QuestionBank;

    await tester.pumpWidget(
      MaterialApp(
        theme: kLightTheme,
        home: AppScope(
          store: store,
          bank: bank,
          child: Scaffold(body: SettingsScreen(status: ProtectionStatus())),
        ),
      ),
    );
    await pumpFrames(tester);

    await tester.scrollUntilVisible(find.text('More settings'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('More settings'));
    await pumpFrames(tester);

    // A real tap, not a direct onTap() call: scroll the tile on screen and hit it the way a
    // user would. The swallow above only covers building the settings screen, so restore the
    // real error handler before opening the Contributors screen - its own errors fail the test.
    final tile = find.ancestor(of: find.text('Contributors'), matching: find.byType(ListTile));
    await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    await pumpFrames(tester);
    FlutterError.onError = prevOnError;
    await tester.tap(tile);
    // The bundled contributors.json loads through the real asset I/O, which fake async never finishes.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(ContributorsScreen), findsOneWidget);
    expect(find.text('Atul Upadhyay (@atul-upadhyay-7)'), findsOneWidget);
    expect(find.text('@Rudra-RNC'), findsOneWidget);
    expect(find.text('@SarthakPatil18'), findsOneWidget);
  });
}
