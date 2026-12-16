import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';

void main() {
  test('receipt reads the payment and the agreed particulars', () {
    final JobReceipt r = JobReceipt.fromJson(<String, Object?>{
      'jobId': 55,
      'payment': <String, Object?>{
        'reference': 'UST-TX-20261202-ABCD',
        'amountKurus': 165000,
        'status': 'HELD',
        'paidAt': '2026-12-02 10:00:00',
      },
      'agreement': <String, Object?>{
        'sha256': 'a' * 64,
        'snapshot': <String, Object?>{
          'termsVersion': '2026-11-29',
          'customer': <String, Object?>{'userId': 7, 'name': 'Ayşe K.'},
          'pro': <String, Object?>{'userId': 2, 'name': 'Mehmet Usta'},
          'service': <String, Object?>{'title': 'Sigorta panosu'},
          'offer': <String, Object?>{
            'estimatedDuration': '1 gün',
            'warranty': '12 Ay'
          },
          'price': <String, Object?>{
            'totalKurus': 165000,
            'proShareKurus': 145200,
            'platformFeeKurus': 19800,
          },
          'terms': 'Ödemen iş onaylanana kadar PayTR\'de bekler.',
        },
      },
    });
    expect(r.jobId, 55);
    expect(r.reference, 'UST-TX-20261202-ABCD');
    expect(r.statusLabel, 'İş onayı bekleniyor');
    expect(r.paidAt!.isUtc, isFalse, reason: 'shown in local time');
    expect(r.proName, 'Mehmet Usta');
    expect(r.customerName, 'Ayşe K.');
    expect(r.proShareKurus! + r.feeKurus!, r.amountKurus);
    expect(r.agreementHash, hasLength(64));
  });

  test('older payments have a receipt without the agreed copy', () {
    final JobReceipt r = JobReceipt.fromJson(<String, Object?>{
      'jobId': 1,
      'payment': <String, Object?>{
        'reference': 'X',
        'amountKurus': 1000,
        'status': 'RELEASED_TO_MASTER'
      },
      'agreement': null,
    });
    expect(r.agreement, isNull);
    expect(r.proName, isNull);
    expect(r.statusLabel, 'Uzmana serbest bırakıldı');
  });
}
