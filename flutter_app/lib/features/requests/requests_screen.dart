import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/ustanomi_domain.dart';

/// Customer's open requests and the escrow split preview for an accepted offer.
class RequestsScreen extends StatelessWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final EscrowSplitResult split =
        UstanomiDomain.calculateEscrowSplitKurus(150000);
    return Scaffold(
      appBar: AppBar(
          title: const Text('Taleplerim'),
          backgroundColor: UstanomiTokens.bgPrimary),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: ListTile(
              leading:
                  const Icon(Icons.bolt, color: UstanomiTokens.accentAmber),
              title: const Text('Sigorta panosu yenileme'),
              subtitle: Text('3 teklif · Güvenli ödeme: '
                  '${UstanomiDomain.formatMoneyFromKurus(split.totalKurus)}'),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Ustaya ödenecek: ${UstanomiDomain.formatMoneyFromKurus(split.proPayoutKurus)} · '
            'Hizmet bedeli: ${UstanomiDomain.formatMoneyFromKurus(split.platformFeeKurus)}',
            style: const TextStyle(color: UstanomiTokens.textMuted),
          ),
        ],
      ),
    );
  }
}
