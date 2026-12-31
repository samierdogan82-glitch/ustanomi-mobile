import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Local-only visual QA. No browser, account, network or document picker.
void main() {
  testWidgets('UST-150 reference, AG web and M2 widget evidence', (t) async {
    const surface = Key('compare');
    final refs = Platform.environment['UST_REFERENCE_ROOT']!;
    final web = Platform.environment['UST_AG_T10']!;
    t.view.physicalSize = const Size(830, 914);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final bytes =
          await File(Platform.environment['UST_RENDER_FONT']!).readAsBytes();
      await (FontLoader('Roboto')
            ..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    });
    for (final n in [104, 105, 126, 127, 128, 129, 130]) {
      final ag = n < 126;
      final dir = ag ? '11_Profil_ve_ayarlar' : '13_Usta_ol_ve_odeme_bilgileri';
      final ref = Directory('$refs/$dir')
          .listSync()
          .whereType<File>()
          .singleWhere((f) =>
              f.uri.pathSegments.last.startsWith('${n}_') &&
              f.path.endsWith('.png'));
      final candidate =
          File(ag ? '$web/${n}_web.png' : '../docs/kanit/ust150-m2/$n.png');
      final images = <ui.Image>[];
      await t.runAsync(() async {
        for (final f in [ref, candidate]) {
          final codec = await ui.instantiateImageCodec(await f.readAsBytes());
          images.add((await codec.getNextFrame()).image);
          codec.dispose();
        }
      });
      expect(images.length, 2);
      await t.pumpWidget(RepaintBoundary(
          key: surface,
          child: ColoredBox(
              color: const Color(0xffeae6de),
              child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var i = 0; i < 2; i++)
                          Column(children: [
                            SizedBox(
                                height: 50,
                                child: Center(
                                    child: Text(
                                        i == 0
                                            ? 'GPT • $n'
                                            : ag
                                                ? 'AG • Web $n'
                                                : 'M2 • Sentetik Flutter $n',
                                        style: const TextStyle(
                                            fontFamily: 'Roboto',
                                            fontSize: 18,
                                            color: Color(0xff201c17))))),
                            RawImage(
                                image: images[i],
                                width: 390,
                                height: 844,
                                fit: BoxFit.contain),
                          ])
                      ])))));
      await t.pump();
      await expectLater(find.byKey(surface),
          matchesGoldenFile('../../docs/kanit/ust150-m2/$n-pair.png'));
      await t.pumpWidget(const SizedBox.shrink());
      for (final image in images) {
        image.dispose();
      }
    }
  });
}
