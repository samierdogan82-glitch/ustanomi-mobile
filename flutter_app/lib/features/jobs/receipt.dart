import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../messages/messages_models.dart' show parseServerTime;

/// `escrow_jobs.php?action=receipt`: the payment and the particulars both
/// parties agreed to at checkout (stored as a copy with its SHA-256).
class JobReceipt {
  const JobReceipt({
    required this.jobId,
    required this.reference,
    required this.amountKurus,
    required this.paymentStatus,
    required this.paidAt,
    this.agreement,
    this.agreementHash,
  });

  final int jobId;
  final String reference;
  final int amountKurus;
  final String paymentStatus;
  final DateTime? paidAt;

  /// Null for jobs paid before the copy was kept.
  final Map<String, Object?>? agreement;
  final String? agreementHash;

  factory JobReceipt.fromJson(Map<String, Object?> j) {
    final Map<String, Object?> pay =
        (j['payment'] as Map<Object?, Object?>? ?? const <Object?, Object?>{})
            .cast<String, Object?>();
    final Object? ag = j['agreement'];
    final Map<String, Object?>? agMap =
        ag is Map ? ag.cast<String, Object?>() : null;
    final Object? snap = agMap?['snapshot'];
    return JobReceipt(
      jobId: int.tryParse('${j['jobId'] ?? 0}') ?? 0,
      reference: '${pay['reference'] ?? ''}',
      amountKurus: int.tryParse('${pay['amountKurus'] ?? 0}') ?? 0,
      paymentStatus: '${pay['status'] ?? ''}',
      paidAt: pay['paidAt'] == null ? null : parseServerTime(pay['paidAt']),
      agreement: snap is Map ? snap.cast<String, Object?>() : null,
      agreementHash: agMap?['sha256'] as String?,
    );
  }

  Map<String, Object?> _section(String key) {
    final Object? v = agreement?[key];
    return v is Map ? v.cast<String, Object?>() : const <String, Object?>{};
  }

  String? get proName => _section('pro')['name'] as String?;
  String? get customerName => _section('customer')['name'] as String?;
  String? get serviceTitle => _section('service')['title'] as String?;
  String? get duration => _section('offer')['estimatedDuration'] as String?;
  String? get warranty => _section('offer')['warranty'] as String?;
  String? get terms => agreement?['terms'] as String?;
  String? get termsVersion => agreement?['termsVersion'] as String?;
  int? get proShareKurus =>
      int.tryParse('${_section('price')['proShareKurus'] ?? ''}');
  int? get feeKurus =>
      int.tryParse('${_section('price')['platformFeeKurus'] ?? ''}');

  /// Where the money is now, in the customer's words.
  String get statusLabel => switch (paymentStatus) {
        'HELD' => 'Güvenli havuzda',
        'RELEASED_TO_MASTER' => 'Uzmana serbest bırakıldı',
        'REFUNDED_TO_CUSTOMER' => 'İade edildi',
        _ => paymentStatus,
      };
}

String _tl(int kurus) => UstanomiDomain.formatMoneyFromKurus(kurus);

String _dateTime(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Loads and shows the receipt; errors become a snackbar.
Future<void> showReceiptSheet(
    BuildContext context, Future<JobReceipt> Function() load) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final JobReceipt r;
  try {
    r = await load();
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: UstanomiTokens.bgElevated,
    builder: (BuildContext ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Makbuz',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            _Line('İşlem no', r.reference, copy: true),
            if (r.paidAt != null) _Line('Ödeme tarihi', _dateTime(r.paidAt!)),
            _Line('Tutar', _tl(r.amountKurus)),
            if (r.proShareKurus != null)
              _Line('Uzmana aktarılacak', _tl(r.proShareKurus!)),
            if (r.feeKurus != null)
              _Line('Ustanomi hizmet bedeli', _tl(r.feeKurus!)),
            _Line('Durum', r.statusLabel),
            if (r.agreement != null) ...<Widget>[
              const Divider(height: 28),
              Text('Onaylanan bilgiler',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (r.serviceTitle != null) _Line('Hizmet', r.serviceTitle!),
              if (r.proName != null) _Line('Uzman', r.proName!),
              if (r.customerName != null) _Line('Müşteri', r.customerName!),
              if ((r.duration ?? '').isNotEmpty) _Line('Süre', r.duration!),
              if ((r.warranty ?? '').isNotEmpty) _Line('Garanti', r.warranty!),
              if (r.termsVersion != null)
                _Line('Sözleşme sürümü', r.termsVersion!),
              if (r.terms != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(r.terms!,
                      style: const TextStyle(
                          color: UstanomiTokens.textMuted, fontSize: 13)),
                ),
              if (r.agreementHash != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SelectableText('Doğrulama kodu: ${r.agreementHash}',
                      style: const TextStyle(
                          color: UstanomiTokens.textMuted, fontSize: 11)),
                ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                    'Bu ödeme, onay kopyası tutulmaya başlanmadan önce yapıldı.',
                    style: TextStyle(
                        color: UstanomiTokens.textMuted, fontSize: 12)),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.copy = false});
  final String label;
  final String value;
  final bool copy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                  width: 150,
                  child: Text(label,
                      style: const TextStyle(color: UstanomiTokens.textMuted))),
              Expanded(
                  child: copy
                      ? GestureDetector(
                          onLongPress: () =>
                              Clipboard.setData(ClipboardData(text: value)),
                          child: SelectableText(value,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)))
                      : Text(value,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
      );
}
