import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_client.dart';
import '../features/auth/auth_controller.dart';
import '../features/feed/feed_screen.dart' show localSampleMediaProvider;
import '../features/upload/drafts_screen.dart' show kDraftsPath;
import '../features/upload/photo_upload_screen.dart' show kPhotoUploadRoute;
import 'theme.dart';

const String kCreateVideo = 'Video paylaş';
const String kCreatePhoto = 'Fotoğraf paylaş';
const String kCreateStory = 'Hikaye paylaş';
const String kCreateRequest = 'Hizmet talebi oluştur';

/// UST-150 Ekran 008 — Oluştur alt penceresi.
/// The centre "+" of the bottom bar: what can be created.
Future<void> showCreateSheet(BuildContext context) async {
  final ProviderContainer c = ProviderScope.containerOf(context);
  final AuthState auth = c.read(authControllerProvider);
  final bool localSample = c.read(localSampleMediaProvider);
  final bool showProStory = auth.isPro || localSample;
  final bool guest = c.read(apiClientProvider).isConfigured && !auth.isLoggedIn;
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors rootColors =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  final String? route = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    backgroundColor: rootColors.bgSurface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheet) {
      final UstanomiColors sc = rootColors;
      Widget item(IconData icon, String label, String sub, String to) =>
          ListTile(
            leading: Icon(icon, color: sc.amberText),
            title: Text(label,
                style: TextStyle(
                    fontWeight: FontWeight.w600, color: sc.textPrimary)),
            subtitle: Text(sub, style: TextStyle(color: sc.textMuted)),
            trailing: Icon(Icons.chevron_right_rounded, color: sc.textMuted),
            onTap: () => Navigator.of(sheet).pop(guest ? '/login' : to),
          );
      return Theme(
        data: rootTheme,
        child: DefaultTextStyle.merge(
          style: TextStyle(color: sc.textPrimary),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Oluştur',
                            style: Theme.of(sheet)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: sc.textPrimary,
                                )),
                        const SizedBox(height: 4),
                        Text('Bir ihtiyacını yaz veya işini göster.',
                            style: TextStyle(color: sc.textMuted)),
                      ],
                    ),
                  ),
                  item(Icons.build_outlined, kCreateRequest,
                      'Ustalardan ücretsiz teklif al', '/requests/new'),
                  Divider(height: 1, color: sc.borderSubtle),
                  item(Icons.videocam_outlined, kCreateVideo,
                      'İşini kısa bir kliple anlat', '/upload'),
                  Divider(height: 1, color: sc.borderSubtle),
                  item(Icons.photo_library_outlined, kCreatePhoto,
                      'Öncesini ve sonrasını göster', kPhotoUploadRoute),
                  if (showProStory) ...<Widget>[
                    Divider(height: 1, color: sc.borderSubtle),
                    item(Icons.add, kCreateStory, 'Usta hesabınla paylaş',
                        '/stories/new'),
                  ],
                  Divider(height: 1, color: sc.borderSubtle),
                  item(
                      Icons.description_outlined,
                      'Taslaklar',
                      localSample ? '2 kayıt' : 'Kayıtlı taslaklar',
                      kDraftsPath),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.of(sheet).pop(null),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: sc.cta,
                      foregroundColor: sc.onCta,
                      textStyle: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    child: const Text('Vazgeç'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  if (route != null && context.mounted) context.push(route);
}
