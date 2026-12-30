import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';

Future<void> fillSchedule(WidgetTester tester, String district) async {
  final DateTime day = DateTime.now().add(const Duration(days: 3));
  if (find.byKey(const Key('slot-day')).evaluate().isEmpty) {
    await tester.dragUntilVisible(find.byKey(const Key('slot-day')),
        find.byType(Scrollable).last, const Offset(0, -180));
  }
  for (final MapEntry<String, String> entry in <String, String>{
    'İlçe': district,
    'Gün': visitDay(day),
    'Başlangıç': '14:30',
    'Bitiş': '15:30',
    'Bütçe (isteğe bağlı)': '2500,50',
    'Özel adres': 'Örnek Sokak No 15',
  }.entries) {
    final Finder field = find.widgetWithText(TextField, entry.key).first;
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, entry.value);
    await tester.pump();
  }
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}
