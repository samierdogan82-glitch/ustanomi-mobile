import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_client.dart';
import '../features/auth/auth_controller.dart';
import '../features/upload/photo_upload_screen.dart' show kPhotoUploadRoute;
import 'theme.dart';

const String kCreateVideo = 'Video paylaş';
const String kCreatePhoto = 'Fotoğraf paylaş';
const String kCreateStory = 'Hikaye paylaş';
const String kCreateRequest = 'Hizmet talebi oluştur';

/// The centre "+" of the bottom bar: what can be created. Stories are for pros
/// (api/stories.php); with a server, guests are sent to sign in first.
Future<void> showCreateSheet(BuildContext context) async {
  final ProviderContainer c = ProviderScope.containerOf(context);
  final AuthState auth = c.read(authControllerProvider);
  final bool guest = c.read(apiClientProvider).isConfigured && !auth.isLoggedIn;
  final String? route = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: UstanomiTokens.bgElevated,
    showDragHandle: true,
    // As tall as its items (four for a pro), scrolling on small screens.
    isScrollControlled: true,
    builder: (BuildContext sheet) {
      Widget item(IconData icon, String label, String sub, String to) =>
          ListTile(
            leading: Icon(icon, color: UstanomiTokens.accentAmber),
            title: Text(label),
            subtitle: Text(sub,
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            onTap: () => Navigator.of(sheet).pop(guest ? '/login' : to),
          );
      return SafeArea(
        child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          item(Icons.videocam_outlined, kCreateVideo,
              'İşini ya da yeteneğini kısa videoyla göster', '/upload'),
          item(
              Icons.photo_library_outlined,
              kCreatePhoto,
              'Önce / sonra fotoğraflarını kaydırmalı paylaş',
              kPhotoUploadRoute),
          if (auth.isPro)
            item(Icons.amp_stories_outlined, kCreateStory,
                '24 saat görünen kısa paylaşım', '/stories/new'),
          item(Icons.assignment_outlined, kCreateRequest,
              'İhtiyacını yaz, uzmanlardan teklif al', '/requests/new'),
          const SizedBox(height: 8),
        ])),
      );
    },
  );
  // The sheet only returns the choice; navigate with the outer context.
  if (route != null && context.mounted) context.push(route);
}
