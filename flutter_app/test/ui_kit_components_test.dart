import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';
import 'package:ustanomi_flutter/features/profile/avatar_repository.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildUstanomiTheme(brightness: brightness),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('a busy button shows progress and ignores taps',
      (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(_host(AppButton('Teklif al',
        icon: Icons.request_quote_rounded, onPressed: () => taps++)));
    await tester.tap(find.text('Teklif al'));
    expect(taps, 1);
    expect(tester.getSize(find.byType(FilledButton)).height,
        greaterThanOrEqualTo(48));

    await tester.pumpWidget(
        _host(AppButton('Teklif al', loading: true, onPressed: () => taps++)));
    await tester.tap(find.text('Teklif al'));
    expect(taps, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.bySemanticsLabel('Teklif al, yükleniyor'), findsOneWidget);
  });

  testWidgets('button kinds: amber main action, tonal second, red danger',
      (WidgetTester tester) async {
    const UstanomiColors c = UstanomiColors.light;
    Color? fill(WidgetTester t) => t
        .widget<Material>(find
            .descendant(
                of: find.byType(FilledButton), matching: find.byType(Material))
            .first)
        .color;
    await tester.pumpWidget(_host(AppButton('Öde', onPressed: () {})));
    expect(fill(tester), c.cta);
    await tester.pumpWidget(_host(
        AppButton('Vazgeç', kind: AppButtonKind.secondary, onPressed: () {})));
    expect(fill(tester), c.bgElevated);
    await tester.pumpWidget(
        _host(AppButton('Sil', kind: AppButtonKind.danger, onPressed: () {})));
    expect(fill(tester), c.danger);
  });

  testWidgets('a card carries its shadow on light only',
      (WidgetTester tester) async {
    List<BoxShadow>? shadow() => (tester
            .widget<DecoratedBox>(find
                .descendant(
                    of: find.byType(AppCard),
                    matching: find.byType(DecoratedBox))
                .first)
            .decoration as BoxDecoration)
        .boxShadow;
    await tester.pumpWidget(_host(const AppCard(child: Text('Kart'))));
    expect(shadow(), UstanomiTokens.shadowCard);
    await tester.pumpWidget(
        _host(const AppCard(child: Text('Kart')), brightness: Brightness.dark));
    await tester.pumpAndSettle(); // the theme change animates
    expect(shadow(), isNull);
  });

  testWidgets('a list row is 72 high and shows where a tap leads',
      (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(_host(AppListRow(
      title: 'Ödeme bilgileri',
      subtitle: 'IBAN ve fatura adresi',
      leading: const UserAvatar(url: null, radius: 20, name: 'Ahmet'),
      onTap: () => taps++,
    )));
    expect(tester.getSize(find.byType(AppListRow)).height,
        greaterThanOrEqualTo(72));
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    await tester.tap(find.text('Ödeme bilgileri'));
    expect(taps, 1);

    await tester.pumpWidget(_host(const AppListRow(title: 'Sürüm')));
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
  });

  testWidgets('a field is named by its label and shows its error',
      (WidgetTester tester) async {
    String typed = '';
    await tester.pumpWidget(_host(Padding(
      padding: const EdgeInsets.all(20),
      child: AppTextField(
        label: 'Telefon',
        hint: '5xx xxx xx xx',
        errorText: 'Numara eksik.',
        onChanged: (String v) => typed = v,
      ),
    )));
    expect(find.text('Telefon'), findsOneWidget);
    expect(find.text('Numara eksik.'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Telefon')), findsWidgets);
    await tester.enterText(find.byType(TextField), '555');
    expect(typed, '555');
  });

  testWidgets('a selected chip has a check mark and a 48 high target',
      (WidgetTester tester) async {
    bool? picked;
    await tester.pumpWidget(_host(
        AppChip('Boya', selected: false, onSelected: (bool v) => picked = v)));
    expect(tester.getSize(find.byType(ChoiceChip)).height,
        greaterThanOrEqualTo(48));
    await tester.tap(find.text('Boya'));
    expect(picked, isTrue);
    await tester
        .pumpWidget(_host(AppChip('Boya', selected: true, onSelected: (_) {})));
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).showCheckmark,
        isTrue);
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isTrue);
  });

  testWidgets('count badge: hidden at zero, capped at 99+',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host(const CountBadge(0)));
    expect(find.byType(Text), findsNothing);
    await tester.pumpWidget(_host(const CountBadge(7)));
    expect(find.bySemanticsLabel('7 yeni'), findsOneWidget);
    await tester.pumpWidget(_host(const CountBadge(120)));
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('price comes from kuruş; rating reads as a sentence',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host(const PriceText(125050, note: 'başlayan')));
    expect(
        find.textContaining('1.250,50 ₺', findRichText: true), findsOneWidget);
    await tester.pumpWidget(_host(const RatingLabel(rating: 4.76, count: 120)));
    expect(find.text('4,8'), findsOneWidget);
    expect(find.bySemanticsLabel('5 üzerinden 4,8, 120 değerlendirme'),
        findsOneWidget);
    await tester.pumpWidget(_host(const RatingLabel(rating: 0, count: 0)));
    expect(find.text('Yeni'), findsOneWidget);
  });

  for (final Brightness b in Brightness.values) {
    testWidgets('components fit 320 px at text scale 1.3 (${b.name})',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(
            size: Size(320, 900), textScaler: TextScaler.linear(1.3)),
        child: MaterialApp(
          theme: buildUstanomiTheme(brightness: b),
          home: Scaffold(
            body:
                ListView(padding: const EdgeInsets.all(20), children: <Widget>[
              AppButton('Güvenli havuza ödeme yap ve işi başlat',
                  icon: Icons.lock_rounded, expand: true, onPressed: () {}),
              const AppCard(
                child: Row(children: <Widget>[
                  Expanded(child: PriceText(123456789, note: 'başlayan fiyat')),
                  RatingLabel(rating: 4.9, count: 1280),
                ]),
              ),
              AppListRow(
                title: 'Çok uzun bir satır başlığı, taşmadan kısalmalı',
                subtitle: 'İkinci satır da uzun olabilir ve iki satıra iner',
                leading: const UserAvatar(url: null, radius: 20),
                trailing: const CountBadge(120),
                onTap: () {},
              ),
              const AppTextField(label: 'Adres', hint: 'Mahalle, sokak, no'),
              AppChip('Elektrik tesisatı', selected: true, onSelected: (_) {}),
            ]),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    });
  }
}
