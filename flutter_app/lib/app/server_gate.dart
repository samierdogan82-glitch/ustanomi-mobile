import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_client.dart';
import '../features/legal/legal_texts.dart';
import 'floating_nav.dart';
import 'router.dart';
import 'theme.dart';

/// True in a release build. Tests override it to exercise the gate.
final Provider<bool> isReleaseBuildProvider =
    Provider<bool>((Ref ref) => kReleaseMode);

/// A release build without `USTANOMI_API_BASE` must never run on demo data:
/// a store build that silently shows fake pros would be a real incident.
/// Debug/profile builds and tests keep the demo repositories.
final Provider<bool> serverGateBlocksProvider = Provider<bool>((Ref ref) =>
    ref.watch(isReleaseBuildProvider) &&
    !ref.watch(apiClientProvider).isConfigured);

/// UST-150 Ekran 009 — Bağlantı kurulamadı.
/// Full-screen stop page shown instead of the app when the gate blocks.
class ServerNotConfiguredPage extends StatelessWidget {
  const ServerNotConfiguredPage({super.key});

  static const String title = 'Bağlantı kurulamadı';

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        title: const Text(title),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder: (_) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Text(
                    'Sunucu ayarı eksik sürümde örnek hesaplarla işlem yaptırılmaz.',
                    style: TextStyle(color: c.textMuted, height: 1.5),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              children: <Widget>[
                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.accentCoral.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.info_outline_rounded,
                        size: 36, color: c.accentCoral),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Hizmet şu an kullanılamıyor. Kayıtlı işlerin ve mesajların korunuyor.',
                  style: TextStyle(
                    fontSize: 16,
                    color: c.textMuted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      ListTile(
                        leading: Icon(Icons.info_outline_rounded,
                            color: c.textMuted),
                        title: const Text('Sunucu ayarları eksik'),
                        subtitle: const Text('Kod U-01'),
                      ),
                      Divider(height: 1, color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.chat_bubble_outline_rounded,
                            color: c.textMuted),
                        title: const Text('Destek seçenekleri'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await Clipboard.setData(
                              ClipboardData(text: kSupportEmail));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  'Destek e-posta adresi kopyalandı: $kSupportEmail')));
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content:
                            Text('Sunucu bağlantısı henüz yapılandırılmadı.')));
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  child: const Text('Yeniden dene'),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 0,
        onSelect: (_) {},
        onAction: () {},
        actionTooltip: 'Oluştur',
      ),
    );
  }
}
