import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildUstanomiTheme(brightness: brightness),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('an error says what happened and offers a retry',
      (WidgetTester tester) async {
    int retries = 0;
    await tester.pumpWidget(_host(
        ErrorState(message: 'Teklifler alınamadı.', onRetry: () => retries++)));
    expect(find.text('Bir şey ters gitti'), findsOneWidget);
    expect(find.text('Teklifler alınamadı.'), findsOneWidget);
    await tester.tap(find.text('Tekrar dene'));
    expect(retries, 1);
    expect(tester.getSize(find.byType(FilledButton)).height,
        greaterThanOrEqualTo(48));

    // Nothing to retry: no dead button.
    await tester.pumpWidget(_host(const ErrorState()));
    expect(find.text('Biraz sonra tekrar dene.'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsNothing);
  });

  testWidgets('offline is its own state, with its own icon',
      (WidgetTester tester) async {
    int retries = 0;
    await tester.pumpWidget(_host(OfflineState(onRetry: () => retries++)));
    expect(find.text('Bağlantı yok'), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
    await tester.tap(find.text('Tekrar dene'));
    expect(retries, 1);
  });

  testWidgets('states fit a 320 px screen at text scale 1.3, both themes',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final Brightness b in Brightness.values) {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(
            size: Size(320, 640), textScaler: TextScaler.linear(1.3)),
        child: _host(
          Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            OfflineState(compact: true, onRetry: () {}),
            const SkeletonRow(),
          ]),
          brightness: b,
        ),
      ));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a skeleton row is as tall as a list row',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host(const SkeletonRow()));
    expect(tester.getSize(find.byType(SkeletonRow)).height, 72);
  });

  testWidgets('a sheet opens above nested navigators and returns a value',
      (WidgetTester tester) async {
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    String? picked;
    await tester.pumpWidget(MaterialApp(
      navigatorKey: root,
      theme: buildUstanomiTheme(brightness: Brightness.light),
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: AppButton('Sırala', onPressed: () async {
                picked = await showAppSheet<String>(
                  context,
                  title: 'Sıralama',
                  builder: (BuildContext context) => AppListRow(
                    title: 'En yakın',
                    onTap: () => Navigator.of(context).pop('near'),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Sırala'));
    await tester.pumpAndSettle();
    expect(find.text('Sıralama'), findsOneWidget);
    // On the root navigator: the nested one has nothing to pop.
    expect(root.currentState!.canPop(), isTrue);
    await tester.tap(find.text('En yakın'));
    await tester.pumpAndSettle();
    expect(picked, 'near');
    expect(find.text('Sıralama'), findsNothing);
  });

  testWidgets('a titled sheet closes from its close button',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host(Builder(
      builder: (BuildContext context) => AppButton('Aç',
          onPressed: () => showAppSheet<void>(context,
              title: 'Filtrele', builder: (_) => const Text('İçerik'))),
    )));
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    expect(find.text('İçerik'), findsOneWidget);
    await tester.tap(find.byTooltip('Kapat'));
    await tester.pumpAndSettle();
    expect(find.text('İçerik'), findsNothing);
  });
}
