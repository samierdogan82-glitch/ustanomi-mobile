// Optional local widget evidence. Supply a local TTF path, never bundle the font.
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/moderation/report_repository.dart';
import 'package:ustanomi_flutter/features/moderation/report_sheet.dart';

class _Synthetic extends Fake implements ReportRepository {
  @override
  Future<Receipt> report(
          {required String targetType,
          required String targetId,
          required String reasonCode,
          String details = ''}) async =>
      const Receipt('BG-104');

  @override
  Future<ReportState> lookup(String number) async => ReportState.pending;
}

void main() {
  testWidgets('135 and 136 local synthetic render', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final bytes =
          await File(Platform.environment['UST_RENDER_FONT']!).readAsBytes();
      await (FontLoader('Roboto')
            ..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
      await (FontLoader('MaterialIcons')
            ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
          .load();
    });
    const surface = Key('synthetic');
    await tester.pumpWidget(ProviderScope(
        overrides: [reportRepositoryProvider.overrideWithValue(_Synthetic())],
        child: RepaintBoundary(
            key: surface,
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                home: Scaffold(
                    backgroundColor: const Color(0xffeee8df),
                    body: Center(
                        child: Builder(
                            builder: (context) => TextButton(
                                onPressed: () => showReportSheet(context,
                                    targetType: 'PROFILE', targetId: '17'),
                                child:
                                    const Text('Bildirim formunu aç')))))))));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      await expectLater(find.byKey(surface),
          matchesGoldenFile('../../docs/kanit/ust150-m1/$name.png'));
    }

    await tap('Bildirim formunu aç');
    await tap('İzinsiz fotoğraf veya video');
    await capture('135');
    await tap('Şikâyet et');
    await capture('136');
    await tap('Kullanıcıyı engelle');
    await tap('Vazgeç');
    await tap('Bildirim kaydım');
    await tap('Durumu sorgula');
    expect(find.text(ReportState.pending.label), findsOneWidget);
    await capture('136-takip');
  });
}
