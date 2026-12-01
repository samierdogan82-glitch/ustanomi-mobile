import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'social_models.dart';

/// Verified business block on a pro profile: brand mark, legal name,
/// categories, service area, a service-request entry and the store address.
/// No prices or stock: those are only on the business's own site.
class BusinessCard extends StatelessWidget {
  const BusinessCard({
    super.key,
    required this.business,
    required this.onRequest,
    this.canRequest = true,
  });

  final BusinessProfile business;

  /// Starts the normal Ustanomi direct-hire request with this category.
  final void Function(BusinessCategory category) onRequest;

  /// False on one's own profile.
  final bool canRequest;

  Future<void> _pickAndRequest(BuildContext context) async {
    if (business.categories.length == 1) {
      onRequest(business.categories.single);
      return;
    }
    final BusinessCategory? c = await showModalBottomSheet<BusinessCategory>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: UstanomiTokens.bgSurface,
      builder: (BuildContext sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Hangi konuda?',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          for (final BusinessCategory x in business.categories)
            ListTile(
              title: Text(x.label),
              onTap: () => Navigator.of(sheet).pop(x),
            ),
        ]),
      ),
    );
    if (c != null) onRequest(c);
  }

  @override
  Widget build(BuildContext context) {
    final String? web = business.websiteUrl;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: UstanomiTokens.bgElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: UstanomiTokens.accentAmber.withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(business.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          // Own line: next to a long brand mark it overflowed at 320 px.
          const Row(children: <Widget>[
            Icon(Icons.verified, size: 16, color: UstanomiTokens.accentAmber),
            SizedBox(width: 4),
            Text('Doğrulanmış işletme',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          if (business.brandMark != null)
            Text(business.legalName,
                style: const TextStyle(
                    fontSize: 12, color: UstanomiTokens.textMuted)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: <Widget>[
            for (final BusinessCategory c in business.categories)
              Chip(
                label: Text(c.label),
                // Default chip text was too dim on the elevated card.
                labelStyle: const TextStyle(
                    color: UstanomiTokens.textPrimary,
                    fontWeight: FontWeight.w600),
                backgroundColor: UstanomiTokens.bgSurface,
                side: const BorderSide(color: UstanomiTokens.borderSubtle),
                visualDensity: VisualDensity.compact,
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: <Widget>[
            const Icon(Icons.place_outlined,
                size: 16, color: UstanomiTokens.textMuted),
            const SizedBox(width: 4),
            Expanded(
              child: Text('Hizmet bölgesi: ${business.serviceArea}',
                  style: const TextStyle(fontSize: 13)),
            ),
          ]),
          if (web != null) ...<Widget>[
            const SizedBox(height: 6),
            Row(children: <Widget>[
              const Icon(Icons.storefront_outlined,
                  size: 16, color: UstanomiTokens.textMuted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(Uri.parse(web).host,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13)),
              ),
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: web));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Mağaza adresi kopyalandı.')));
                },
                child: const Text('Adresi kopyala'),
              ),
            ]),
            const Text(
                'Ürün, fiyat ve stok bilgisi yalnız işletmenin kendi '
                'sitesindedir; Ustanomi bunları göstermez.',
                style:
                    TextStyle(fontSize: 11, color: UstanomiTokens.textMuted)),
          ],
          if (canRequest && business.categories.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _pickAndRequest(context),
                icon: const Icon(Icons.build_outlined, size: 18),
                label: const Text('Servis talebi oluştur'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
                business.externalServiceLinked
                    ? 'Talebin işletmenin servis sistemine de iletilir.'
                    : 'Talep Ustanomi içinde oluşturulur ve bu işletmeye '
                        'özel gider. İşletmenin kendi servis sistemine '
                        'otomatik aktarılmaz.',
                style: const TextStyle(
                    fontSize: 11, color: UstanomiTokens.textMuted)),
          ],
        ],
      ),
    );
  }
}
