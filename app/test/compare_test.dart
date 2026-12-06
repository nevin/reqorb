import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqorb/bridge/engine.dart';
import 'package:reqorb/compare/compare_page.dart';
import 'package:reqorb/main.dart';
import 'package:reqorb/shared/theme.dart';
import 'package:reqorb/src/rust/api/core.dart';
import 'package:reqorb/workspace/workspace_store.dart';

import 'fake_engine.dart';

DiffLine _line(DiffKind kind, int? left, int? right, String text) =>
    DiffLine(kind: kind, left: left, right: right, text: text);

/// Twenty unchanged lines, one changed, then twenty more.
final _lines = [
  for (var i = 1; i <= 20; i++) _line(DiffKind.same, i, i, 'line $i'),
  _line(DiffKind.removed, 21, null, '"price": 10'),
  _line(DiffKind.added, null, 21, '"price": 12'),
  for (var i = 22; i <= 41; i++) _line(DiffKind.same, i, i, 'line $i'),
];

final _comparison = Comparison(
  headers: const [
    HeaderDiff(
      name: 'content-type',
      kind: DiffKind.same,
      left: 'application/json',
      right: 'application/json',
    ),
    HeaderDiff(
      name: 'x-version',
      kind: DiffKind.changed,
      left: '1',
      right: '2',
    ),
    HeaderDiff(name: 'date', kind: DiffKind.changed, left: 'Mon', right: 'Tue'),
  ],
  json: true,
  changes: const [
    JsonChange(
      path: 'body.price',
      kind: DiffKind.changed,
      left: '10',
      right: '12',
    ),
    JsonChange(
      path: 'body.tags[2]',
      kind: DiffKind.added,
      left: '',
      right: '"new"',
    ),
  ],
  moreChanges: 0,
  lines: _lines,
  rough: false,
  sameBody: false,
);

Exchange _exchange(String url, String body, {DateTime? at}) => Exchange(
  startedMs: (at ?? DateTime.now()).millisecondsSinceEpoch,
  request: Request(
    method: 'GET',
    url: url,
    headers: const [],
    form: const [],
    tests: const [],
    captures: const [],
  ),
  response: response(body: body),
);

void main() {
  group('the comparison page', () {
    late FakeEngine engine;

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(1200, 900),
    }) {
      engine = FakeEngine()..comparison = (_, _) => _comparison;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      return tester.pumpWidget(
        EngineScope(
          engine: engine,
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: ComparePage(
              left: CompareSide(
                label: 'Before',
                response: response(body: '{"price":10}'),
                method: 'GET',
                url: 'https://api.test/item',
              ),
              right: CompareSide(
                label: 'After',
                response: response(body: '{"price":12}'),
                method: 'GET',
                url: 'https://api.test/item',
              ),
              indent: Indent.twoSpaces,
            ),
          ),
        ),
      );
    }

    testWidgets('lists the values that changed, with their paths', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      expect(engine.compared.single.$1.body, '{"price":10}');
      expect(find.text('2 values differ in the body.'), findsOneWidget);
      expect(find.text('Changes (2)'), findsOneWidget);
      expect(find.text('body.price'), findsOneWidget);
      expect(find.text('"new"'), findsOneWidget);

      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          });
      await tester.tap(find.byKey(const Key('compare-copy-path-0')));
      await tester.pumpAndSettle();
      expect(copied, 'body.price');

      await tester.enterText(find.byKey(const Key('compare-filter')), 'tags');
      await tester.pumpAndSettle();
      expect(find.text('body.price'), findsNothing);
      expect(find.text('body.tags[2]'), findsOneWidget);
    });

    testWidgets('folds unchanged lines away until asked', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('compare-body-tab')));
      await tester.pumpAndSettle();
      expect(find.text('"price": 10'), findsOneWidget);
      expect(find.text('"price": 12'), findsOneWidget);
      // Three lines either side of the change stay; the rest fold.
      expect(find.text('line 18'), findsOneWidget);
      expect(find.text('line 17'), findsNothing);
      expect(find.text('line 25'), findsNothing);
      expect(find.text('⋯ 17 unchanged lines'), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('compare-fold-0')));
      await tester.pumpAndSettle();
      expect(find.text('line 1'), findsOneWidget);
      expect(find.byKey(const Key('compare-fold-0')), findsNothing);
    });

    testWidgets('hides headers that change every time unless asked', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      // The date is not counted among the headers that differ.
      await tester.tap(find.byKey(const Key('compare-headers-tab')));
      await tester.pumpAndSettle();
      bool shows(String name) =>
          find.byKey(Key('compare-header-$name')).evaluate().isNotEmpty;
      expect(
        [shows('x-version'), shows('date'), shows('content-type')],
        [true, false, false],
      );
      expect(find.textContaining('(1 hidden)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('compare-headers-noisy')));
      await tester.pumpAndSettle();
      expect(shows('date'), isTrue);
      await tester.tap(find.byKey(const Key('compare-headers-all')));
      await tester.pumpAndSettle();
      expect(shows('content-type'), isTrue);
    });

    testWidgets('swaps the sides and compares again', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('compare-swap')));
      await tester.pumpAndSettle();
      expect(engine.compared, hasLength(2));
      expect(engine.compared.last.$1.body, '{"price":12}');
    });

    testWidgets('says when the bodies are not JSON', (tester) async {
      await open(tester);
      engine.comparison = (left, right) => Comparison(
        headers: const [],
        json: false,
        changes: const [],
        moreChanges: 0,
        lines: [_line(DiffKind.same, 1, 1, 'hello')],
        rough: false,
        sameBody: true,
      );
      await tester.tap(find.byKey(const Key('compare-swap')));
      await tester.pumpAndSettle();
      expect(find.text('The bodies are the same.'), findsOneWidget);
      expect(find.byKey(const Key('compare-not-json')), findsOneWidget);
    });

    testWidgets('fits a narrow window', (tester) async {
      await open(tester, size: const Size(380, 800));
      await tester.pumpAndSettle();
      for (final tab in ['compare-body-tab', 'compare-headers-tab']) {
        await tester.tap(find.byKey(Key(tab)));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('in the app', () {
    late FakeEngine engine;
    late WorkspaceStore store;
    var sends = 0;

    Future<void> open(WidgetTester tester) async {
      engine = FakeEngine();
      store = WorkspaceStore('unused.json', engine: engine);
      sends = 0;
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ReqorbApp(store: store));
      addTearDown(() => tester.pump(const Duration(seconds: 5)));
      // Each answer counts up, so every response differs from the last.
      engine.onSend = (request) async {
        final body = '{"n":${++sends}}';
        return Sent(
          response: response(body: body),
          unresolved: const [],
          cookies: const [],
          exchanges: [
            _exchange(
              request.url,
              body,
              at: DateTime.now().add(Duration(seconds: sends)),
            ),
          ],
          tests: const [],
          captured: const [],
          captureProblems: const [],
          graphqlErrors: const [],
          console: const [],
        );
      };
    }

    Future<void> send(WidgetTester tester, String url) async {
      await tester.enterText(find.byKey(const Key('url')), url);
      await tester.tap(find.byKey(const Key('send')));
      await tester.pumpAndSettle();
    }

    testWidgets('compares a response with the one before it', (tester) async {
      await open(tester);
      // Nothing to compare before the first send.
      expect(find.byKey(const Key('compare-response')), findsNothing);
      await send(tester, 'https://api.test/item');
      await send(tester, 'https://api.test/item');

      await tester.tap(find.byKey(const Key('compare-response')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('compare-choose')), findsOneWidget);
      await tester.tap(find.byKey(const Key('compare-previous')));
      await tester.pumpAndSettle();
      expect(find.text('Compare responses'), findsOneWidget);
      final (left, right) = engine.compared.single;
      expect((left.body, right.body), ('{"n":1}', '{"n":2}'));
      expect(find.text('Previous response'), findsOneWidget);
    });

    testWidgets('compares with a response from the history', (tester) async {
      await open(tester);
      await send(tester, 'https://api.test/a');
      await send(tester, 'https://api.test/b');
      await send(tester, 'https://api.test/c');

      await tester.tap(find.byKey(const Key('compare-response')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('compare-history')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a response to compare with'), findsOneWidget);
      // Newest first: /c, /b, /a.
      await tester.tap(find.byKey(const Key('history-row-2')));
      await tester.pumpAndSettle();
      final (left, right) = engine.compared.single;
      expect((left.body, right.body), ('{"n":1}', '{"n":3}'));
    });

    testWidgets('the history compares a send with the one before it', (
      tester,
    ) async {
      await open(tester);
      await send(tester, 'https://api.test/item');
      await send(tester, 'https://api.test/other');
      await send(tester, 'https://api.test/item');
      await tester.tap(find.byKey(const Key('history')));
      await tester.pumpAndSettle();

      // The oldest send has nothing before it.
      await tester.tap(
        find.byKey(const Key('history-row-2')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      final before = tester.widget<PopupMenuItem<VoidCallback>>(
        find.byKey(const Key('history-compare-before')),
      );
      expect(before.enabled, isFalse);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      // The newest one skips the other address to find its predecessor.
      await tester.tap(
        find.byKey(const Key('history-row-0')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-compare-before')));
      await tester.pumpAndSettle();
      final (left, right) = engine.compared.single;
      expect((left.body, right.body), ('{"n":1}', '{"n":3}'));
    });

    testWidgets('the history compares any two sends', (tester) async {
      await open(tester);
      await send(tester, 'https://api.test/a');
      await send(tester, 'https://api.test/b');
      await tester.tap(find.byKey(const Key('history')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('history-row-0')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-compare-with')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history-comparing')), findsOneWidget);
      // The earlier one goes on the left, whichever was chosen first.
      await tester.tap(find.byKey(const Key('history-row-1')));
      await tester.pumpAndSettle();
      final (left, right) = engine.compared.single;
      expect((left.body, right.body), ('{"n":1}', '{"n":2}'));

      // Back on the history, the choice is over.
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history-comparing')), findsNothing);
    });
  });
}
