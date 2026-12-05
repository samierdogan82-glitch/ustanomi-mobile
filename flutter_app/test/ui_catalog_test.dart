import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/ui_catalog.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';

/// Goldens are recorded on Windows and checked on Linux in CI. Text is drawn
/// with the test font on both, so only anti-aliased edges can differ: allow
/// half a percent of the pixels, fail on anything larger.
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  static const double maxDiff = 0.005;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final ComparisonResult result = await GoldenFileComparator.compareLists(
        imageBytes, await getGoldenBytes(golden));
    if (result.passed || result.diffPercent <= maxDiff) return true;
    throw FlutterError(await generateFailureOutput(result, golden, basedir));
  }
}

const Key _shot = Key('catalog-section');

/// One catalogue section on the page background, at phone width.
Widget _sectionHost(UiCatalogSection s, Brightness b) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildUstanomiTheme(brightness: b),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: _shot,
            child: Builder(
              builder: (BuildContext context) => ColoredBox(
                color: context.colors.bgPrimary,
                child: Padding(
                  padding: const EdgeInsets.all(UstanomiTokens.space4),
                  child: Builder(builder: s.builder),
                ),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  final GoldenFileComparator previous = goldenFileComparator;
  setUpAll(() {
    goldenFileComparator = _TolerantComparator((previous as LocalFileComparator)
        .basedir
        .resolve('ui_catalog_test.dart'));
  });
  tearDownAll(() => goldenFileComparator = previous);

  for (final Brightness b in Brightness.values) {
    for (final UiCatalogSection s in kUiCatalogSections) {
      testWidgets('golden: ${s.slug}, ${b.name}', (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_sectionHost(s, b));
        expect(tester.takeException(), isNull);
        await expectLater(find.byKey(_shot),
            matchesGoldenFile('goldens/ui_kit_${s.slug}_${b.name}.png'));
      });
    }
  }

  testWidgets('every section fits a 320 px screen at text scale 1.3',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final Brightness b in Brightness.values) {
      for (final UiCatalogSection s in kUiCatalogSections) {
        await tester.pumpWidget(MediaQuery(
          data: const MediaQueryData(
              size: Size(320, 1600), textScaler: TextScaler.linear(1.3)),
          child: _sectionHost(s, b),
        ));
        expect(tester.takeException(), isNull, reason: '${s.slug}, ${b.name}');
      }
    }
  });

  testWidgets('the catalogue lists every section and flips its own theme',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 6000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildUstanomiTheme(brightness: Brightness.light),
      home: const UiCatalogScreen(),
    ));
    expect(find.text(kUiCatalogTitle), findsOneWidget);
    for (final UiCatalogSection s in kUiCatalogSections) {
      expect(find.text(s.title), findsOneWidget);
    }
    Brightness shown() =>
        Theme.of(tester.element(find.byType(ListView))).brightness;
    expect(shown(), Brightness.light);
    await tester.tap(find.byTooltip('Koyu temayı göster'));
    await tester.pump();
    expect(shown(), Brightness.dark);
    expect(find.byTooltip('Açık temayı göster'), findsOneWidget);

    await tester.tap(find.text('Alt pencereyi aç'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AppSheet), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
