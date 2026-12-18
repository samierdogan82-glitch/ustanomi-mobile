import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/profession_picker.dart';
import 'package:ustanomi_flutter/core/professions.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/upload/upload_repository.dart';

void main() {
  test('the seven clusters match the server (live_work_streams ENUM)', () {
    expect(kProfessionClusters.map((ProfessionCluster c) => c.code), <String>[
      'HOME_TECH',
      'AUTO_LOGISTICS',
      'DIGITAL_AI',
      'EVENTS_MEDIA',
      'ARTS_CREATIVE',
      'PERSONAL_WELLNESS',
      'EDUCATION_CONSULT',
    ]);
  });

  test('every cluster has professions and no profession repeats', () {
    final List<String> all = <String>[];
    for (final ProfessionCluster c in kProfessionClusters) {
      expect(c.professions, isNotEmpty, reason: c.code);
      all.addAll(c.professions);
    }
    expect(all.toSet().length, all.length);
  });

  test('profession -> cluster code, legacy codes still labelled', () {
    expect(clusterOfProfession('Elektrik'), 'HOME_TECH');
    expect(clusterOfProfession('Klima & Kombi'), 'HOME_TECH');
    expect(kAllProfessions.contains('Klima & Kombi'), isFalse);
    expect(isKnownProfession('Tadilat & Dekorasyon'), isTrue);
    expect(isKnownProfession('Uzman'), isFalse);
    expect(clusterOfProfession('Fotoğraf & Video'), 'EVENTS_MEDIA');
    expect(clusterOfProfession('Özel Ders'), 'EDUCATION_CONSULT');
    expect(clusterOfProfession('bilinmeyen'), 'HOME_TECH');
    expect(professionClusterLabel('DIGITAL_AI'), 'Dijital');
    // Posts uploaded with the old Flutter-only codes stay under "Ev".
    expect(professionClusterLabel('RENOVATION'), 'Ev');
    expect(professionClusterLabel('HOME_SERVICES'), 'Ev');
  });

  test('explore chips, upload map, request categories and feed labels use it',
      () {
    expect(kMarketplaceClusters.first, (null, 'Tümü'));
    expect(kMarketplaceClusters.skip(1).map(((String?, String) c) => c.$1),
        kProfessionClusters.map((ProfessionCluster c) => c.code));
    expect(kShowcaseClusters['Kuaför & Berber'], 'PERSONAL_WELLNESS');
    expect(kLeadCategories, contains('Yazılım & Web'));
    expect(kLeadCategories, contains('Elektrik'));
    expect(clusterLabel('AUTO_LOGISTICS'), 'Oto & Lojistik');
  });

  testWidgets('picker: cluster first, then its professions',
      (WidgetTester tester) async {
    String? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) =>
              ProfessionPicker(
            value: picked,
            onChanged: (String p) => setState(() => picked = p),
          ),
        ),
      ),
    ));
    expect(find.text('Elektrik'), findsOneWidget, reason: 'Ev is the default');
    expect(find.text('Yazılım & Web'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('cluster-DIGITAL_AI')));
    await tester.pump();
    expect(find.text('Elektrik'), findsNothing);
    await tester.tap(find.text('Yazılım & Web'));
    await tester.pump();
    expect(picked, 'Yazılım & Web');
  });

  testWidgets('picker opens on the cluster of a preset profession',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: ProfessionPicker(value: 'Özel Ders', onChanged: (_) {})),
    ));
    expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'Özel Ders'))
            .selected,
        isTrue);
  });
}
