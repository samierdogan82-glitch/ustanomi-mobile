import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'social_models.dart';

/// Verified business block on a pro profile: brand mark, legal name,
/// categories, service area, a service-request entry and the store address.
/// No prices or stock: those are only on the business's own site.
/// Shows the `036 Hizmet seçimi` modal bottom sheet for [business].
Future<BusinessCategory?> showBusinessServicePickerSheet(
  BuildContext context, {
  required BusinessProfile business,
}) {
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors c =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  int selectedIndex = 0;
  return showModalBottomSheet<BusinessCategory>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheet) => Theme(
      data: rootTheme,
      child: StatefulBuilder(
        builder: (BuildContext sheetCtx, StateSetter setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: MediaQuery.sizeOf(sheetCtx).height * 0.50,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('Hizmet seçimi',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 22,
                              color: c.textPrimary)),
                      const SizedBox(height: 6),
                      Text(business.displayName,
                          style: TextStyle(color: c.textMuted, fontSize: 14)),
                      const SizedBox(height: 22),
                      for (int i = 0;
                          i < business.categories.length;
                          i++) ...<Widget>[
                        if (i > 0) Divider(height: 1, color: c.borderSubtle),
                        InkWell(
                          onTap: () {
                            setSheetState(() => selectedIndex = i);
                            Navigator.of(sheet).pop(business.categories[i]);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  i == selectedIndex
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 24,
                                  color: i == selectedIndex
                                      ? const Color(0xFF1F6B4E)
                                      : c.textMuted,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(business.categories[i].label,
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: c.textPrimary)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: FilledButton(
                      key: const Key('service-picker-continue'),
                      onPressed: () => Navigator.of(sheet)
                          .pop(business.categories[selectedIndex]),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      child: const Text('Devam et'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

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
    final BusinessCategory? picked =
        await showBusinessServicePickerSheet(context, business: business);
    if (picked != null) onRequest(picked);
  }

  @override
  Widget build(BuildContext context) {
    final String? web = business.websiteUrl;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.bgElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.accentAmber.withAlpha(90)),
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
          Row(children: <Widget>[
            Icon(Icons.verified, size: 16, color: context.colors.amberText),
            const SizedBox(width: 4),
            const Text('Doğrulanmış işletme',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          if (business.brandMark != null)
            Text(business.legalName,
                style:
                    TextStyle(fontSize: 12, color: context.colors.textMuted)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: <Widget>[
            for (final BusinessCategory c in business.categories)
              Chip(
                label: Text(c.label),
                // Default chip text was too dim on the elevated card.
                labelStyle: TextStyle(
                    color: context.colors.textPrimary,
                    fontWeight: FontWeight.w600),
                backgroundColor: context.colors.bgSurface,
                side: BorderSide(color: context.colors.borderSubtle),
                visualDensity: VisualDensity.compact,
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: <Widget>[
            Icon(Icons.place_outlined,
                size: 16, color: context.colors.textMuted),
            const SizedBox(width: 4),
            Expanded(
              child: Text('Hizmet bölgesi: ${business.serviceArea}',
                  style: const TextStyle(fontSize: 13)),
            ),
          ]),
          if (web != null) ...<Widget>[
            const SizedBox(height: 6),
            Row(children: <Widget>[
              Icon(Icons.storefront_outlined,
                  size: 16, color: context.colors.textMuted),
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
            Text(
                'Ürün, fiyat ve stok bilgisi yalnız işletmenin kendi '
                'sitesindedir; Ustanomi bunları göstermez.',
                style:
                    TextStyle(fontSize: 11, color: context.colors.textMuted)),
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
                style:
                    TextStyle(fontSize: 11, color: context.colors.textMuted)),
          ],
        ],
      ),
    );
  }
}
