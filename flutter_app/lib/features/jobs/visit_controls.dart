import 'package:material_ui/material_ui.dart';

import '../../core/ustanomi_domain.dart';
import 'job_models.dart';

String _localTime(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}.${two(date.month)}.${date.year} · ${two(date.hour)}:${two(date.minute)}';
}

class VisitControls extends StatelessWidget {
  const VisitControls(
      {super.key,
      required this.job,
      required this.isPro,
      required this.busy,
      required this.onAction});
  final EscrowJob job;
  final bool isPro;
  final bool busy;
  final void Function(VisitAction, DateTime?) onAction;

  Future<void> _confirm(BuildContext context, VisitAction action) async {
    DateTime? proposal;
    if (action == VisitAction.propose) {
      final DateTime now = DateTime.now();
      final DateTime? day = await showDatePicker(
          context: context,
          initialDate: now,
          firstDate: now,
          lastDate: DateTime(9999, 12, 31),
          helpText: 'Yeni randevu günü',
          cancelText: 'Vazgeç',
          confirmText: 'Saat seç');
      if (day == null || !context.mounted) return;
      final TimeOfDay? time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.now(),
          helpText: 'Randevu saati',
          cancelText: 'Vazgeç',
          confirmText: 'Devam et');
      if (time == null || !context.mounted) return;
      proposal = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      if (!proposal.isAfter(DateTime.now())) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('İleri bir tarih ve saat seçin.')));
        return;
      }
    }
    final String body = switch (action) {
      VisitAction.earlyStart =>
        '${job.title}\n\n${job.visit.earlyText}\n\nMetin sürümü · ${job.visit.earlyVersion}',
      VisitAction.cancel ||
      VisitAction.proAbsent =>
        'İş iptal edilecek ve başlatılamayacak. ${UstanomiDomain.formatMoneyFromKurus(job.amountKurus)} tutarında kesintisiz iade için işlem açılacak. İade doğrulandığında iki tarafa da bildirim gelecek.',
      VisitAction.customerAbsent =>
        'İşin başlaması durdurulacak. Müşteriye haber verilecek. Ödeme, iş onaylanana kadar PayTR\'de bekler. Yeni tarih önerebilirsiniz.',
      VisitAction.propose =>
        '${_localTime(proposal!)} için onay istenecek. Öneri sonuçlanana kadar iş başlatılamaz.',
      VisitAction.accept =>
        'Yeni randevu ${_localTime(job.visit.offerAt!)} olarak kaydedilecek. Ödeme, iş onaylanana kadar PayTR\'de bekler.',
      _ =>
        'Önceki randevu durumu korunacak. Ödeme, iş onaylanana kadar PayTR\'de bekler.',
    };
    final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialog) => AlertDialog(
                title: Text(action.label),
                scrollable: true,
                content: Text(body),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Vazgeç')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Onayla')),
                ]));
    if (confirmed == true && context.mounted) onAction(action, proposal);
  }

  @override
  Widget build(BuildContext context) {
    final PaidVisit visit = job.visit;
    if (visit.refundPending) {
      return Text(
          '${visit.issue == 'PRO_ABSENT' ? 'Usta gelmediği için iş iptal edildi.' : 'Müşteri işi iptal etti.'} '
          'Tam iade doğrulandığında bildirim gelecek.');
    }
    final bool own = visit.offerBy == (isPro ? job.masterId : job.customerId);
    final List<VisitAction> actions = <VisitAction>[
      if (visit.needsConsent && !isPro) VisitAction.earlyStart,
      if (visit.offerAt == null)
        VisitAction.propose
      else if (own)
        VisitAction.withdraw
      else ...<VisitAction>[
        if (visit.offerAt!.isAfter(DateTime.now())) VisitAction.accept,
        VisitAction.decline,
      ],
      if (!visit.future && isPro && visit.issue == null)
        VisitAction.customerAbsent,
      if (!visit.future && !isPro) VisitAction.proAbsent,
      if (!isPro) VisitAction.cancel,
    ];
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (visit.needsConsent && visit.earlyUntil != null)
            Text(
                '${_localTime(visit.earlyUntil!)} öncesinde başlamak için müşteri onayı gerekir. Durum değiştiğinde listeyi yenileyin.'),
          if (visit.issue == 'CUSTOMER_ABSENT')
            const Text(
                'Müşteri adreste bulunamadı. Ödeme PayTR\'de bekliyor. Yeni tarih önerin veya destekle iletişime geçin.'),
          if (visit.at != null)
            Text('Randevu · ${_localTime(visit.at!)}'
                '${visit.endAt == null ? '' : ' – ${_localTime(visit.endAt!)}'} (yerel saat)'),
          if (visit.future && isPro)
            const Text('Randevu saati geldiğinde listeyi yenileyin.'),
          if (visit.offerAt != null)
            Text(
                '${own ? 'Yanıt bekleniyor' : 'Yeni tarih önerisi'} · ${_localTime(visit.offerAt!)} (yerel saat)'),
          Wrap(spacing: 8, children: <Widget>[
            for (final VisitAction action in actions)
              TextButton(
                  onPressed: busy ? null : () => _confirm(context, action),
                  child: Text(action.label)),
          ]),
        ]);
  }
}
