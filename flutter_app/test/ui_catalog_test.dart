import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/ui_catalog.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';

/// The goldens are the images the Linux CI run draws; CI is the gate. Other
/// hosts place the test font's glyph boxes a fraction of a pixel differently,
/// which repaints the top and bottom row of every text run (measured: 0.6% to
/// 2.6% of the pixels, layout identical). So Linux allows half a percent and
/// other hosts four: a local run still catches a moved, resized or recoloured
/// component. To refresh after an intended change, push and copy the
/// `*_testImage.png` files of the CI artifact `golden-failures` over
/// `test/goldens/`.
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  static final double maxDiff = Platform.isLinux ? 0.005 : 0.04;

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
