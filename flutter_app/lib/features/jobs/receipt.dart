import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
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
  String? get warrantyTerms => _section('offer')['warrantyTerms'] as String?;
  String? get warranty => _section('offer')['warranty'] as String?;
  String? get terms => agreement?['terms'] as String?;
  String? get termsVersion => agreement?['termsVersion'] as String?;
  int? get proShareKurus =>
      int.tryParse('${_section('price')['proShareKurus'] ?? ''}');
  int? get feeKurus =>
      int.tryParse('${_section('price')['platformFeeKurus'] ?? ''}');

  /// Where the money is now, in the customer's words.
  String get statusLabel => switch (paymentStatus) {
        'HELD' => 'İş onayı bekleniyor',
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
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgPrimary,
    builder: (BuildContext ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (BuildContext ctx, ScrollController scroll) => SafeArea(
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: <Widget>[ReceiptCard(receipt: r)],
        ),
      ),
    ),
  );
}

/// The receipt itself: amount and status on top, then payment, parties,
/// service and the terms that were agreed, like a paper slip.
class ReceiptCard extends StatelessWidget {
  const ReceiptCard({super.key, required this.receipt});
  final JobReceipt receipt;

  StatusTone get _tone => switch (receipt.paymentStatus) {
        'HELD' => StatusTone.info,
        'RELEASED_TO_MASTER' => StatusTone.success,
        'REFUNDED_TO_CUSTOMER' => StatusTone.warning,
        _ => StatusTone.neutral,
      };

  @override
  Widget build(BuildContext context) {
    final JobReceipt r = receipt;
    return Container(
      decoration: BoxDecoration(
        color: context.colors.bgSurface,
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        border: Border.all(color: context.colors.borderSubtle),
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Header band in the brand gradient.
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              decoration: const BoxDecoration(
                gradient: UstanomiTokens.nightGradient,
                borderRadius: BorderRadius.vertical(
                    top: Radius.circular(UstanomiTokens.radiusMd)),
              ),
              child: Column(children: <Widget>[
                Row(children: <Widget>[
                  Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                        gradient: UstanomiTokens.brandGradient,
                        shape: BoxShape.circle),
                    child: const Icon(Icons.receipt_long_rounded,
                        size: 16, color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  const Text('Ustanomi · Makbuz',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  const Spacer(),
                  StatusChip(r.statusLabel,
                      tone: _tone,
                      icon: r.paymentStatus == 'HELD'
                          ? Icons.lock_outline_rounded
                          : null),
                ]),
                const SizedBox(height: 18),
                Text(_tl(r.amountKurus),
                    style: UstanomiTokens.tabularMono.copyWith(fontSize: 34)),
                if (r.paidAt != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(_dateTime(r.paidAt!),
                      style: TextStyle(color: context.colors.textMuted)),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _Section('Ödeme'),
                    _Line('İşlem no', r.reference, copy: true),
                    if (r.proShareKurus != null)
                      _Line('Uzmana aktarılacak', _tl(r.proShareKurus!)),
                    if (r.feeKurus != null)
                      _Line('Ustanomi hizmet bedeli', _tl(r.feeKurus!)),
                    if (r.agreement != null) ...<Widget>[
                      const _Dashed(),
                      const _Section('Taraflar'),
                      if (r.customerName != null)
                        _Line('Müşteri', r.customerName!),
                      if (r.proName != null) _Line('Uzman', r.proName!),
                      const _Dashed(),
                      const _Section('Hizmet'),
                      if (r.serviceTitle != null) _Line('İş', r.serviceTitle!),
                      if ((r.duration ?? '').isNotEmpty)
                        _Line('Süre', r.duration!),
                      if ((r.warranty ?? '').isNotEmpty)
                        _Line('Garanti', r.warranty!),
                      if (r.warrantyTerms != null) Text(r.warrantyTerms!),
                      if (r.terms != null) ...<Widget>[
                        const _Dashed(),
                        const _Section('Onaylanan koşullar'),
                        Text(r.terms!,
                            style: TextStyle(
                                color: context.colors.textMuted,
                                fontSize: 13,
                                height: 1.45)),
                        if (r.termsVersion != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                                'Ön Bilgilendirme Formu ve Mesafeli Hizmet Sözleşmesi · sürüm ${r.termsVersion}',
                                style: TextStyle(
                                    color: context.colors.textMuted,
                                    fontSize: 12)),
                          ),
                      ],
                      if (r.agreementHash != null) ...<Widget>[
                        const _Dashed(),
                        Row(children: <Widget>[
                          Icon(Icons.fingerprint_rounded,
                              size: 18, color: context.colors.textMuted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                                'Doğrulama kodu ${r.agreementHash!.substring(0, 16)}…',
                                style: TextStyle(
                                    color: context.colors.textMuted,
                                    fontSize: 12,
                                    fontFamily: 'monospace')),
                          ),
                          TextButton(
                            onPressed: () => Clipboard.setData(
                                ClipboardData(text: r.agreementHash!)),
                            child: const Text('Kopyala'),
                          ),
                        ]),
                      ],
                    ] else ...<Widget>[
                      const _Dashed(),
                      Text(
                          'Bu ödeme, onay kopyası tutulmaya başlanmadan önce yapıldı; burada yalnız ödeme bilgileri var.',
                          style: TextStyle(
                              color: context.colors.textMuted, fontSize: 12.5)),
                    ],
                  ]),
            ),
          ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(title.toUpperCase(),
            style: TextStyle(
                color: context.colors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8)),
      );
}

/// Perforation line between receipt sections.
class _Dashed extends StatelessWidget {
  const _Dashed();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(builder: (BuildContext c, BoxConstraints b) {
          final int n = (b.maxWidth / 8).floor();
          return Row(children: <Widget>[
            for (int i = 0; i < n; i++)
              Expanded(
                child: Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  color: context.colors.borderSubtle,
                ),
              ),
          ]);
        }),
      );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.copy = false});
  final String label;
  final String value;
  final bool copy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                  flex: 5,
                  child: Text(label,
                      style: TextStyle(color: context.colors.textMuted))),
              Expanded(
                flex: 7,
                child: copy
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                            Flexible(
                              child: SelectableText(value,
                                  textAlign: TextAlign.end,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'monospace',
                                      fontSize: 12.5)),
                            ),
                            IconButton(
                              tooltip: 'Kopyala',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              onPressed: () =>
                                  Clipboard.setData(ClipboardData(text: value)),
                            ),
                          ])
                    : Text(value,
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
      );
}
