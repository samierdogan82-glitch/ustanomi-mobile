import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';

const String kAvatarUploadPath = String.fromEnvironment('USTANOMI_AVATAR_PATH',
    defaultValue: '/api/avatar_upload.php');

/// Picks one gallery photo (path) or null when cancelled; overridable in tests.
typedef AvatarPicker = Future<String?> Function();

final Provider<AvatarPicker> avatarPickerProvider =
    Provider<AvatarPicker>((Ref ref) => () async {
          final XFile? f = await ImagePicker().pickImage(
              source: ImageSource.gallery, maxWidth: 1600, imageQuality: 90);
          return f?.path;
        });

/// api/avatar_upload.php: the server re-encodes the photo (no EXIF/GPS).
abstract interface class AvatarRepository {
  /// The new public URL (or a local path in demo mode).
  Future<String?> upload(String filePath);
  Future<void> remove();
}

class ApiAvatarRepository implements AvatarRepository {
  ApiAvatarRepository(this._api);
  final ApiClient _api;

  @override
  Future<String?> upload(String filePath) async {
    final Object? r = await _api.upload(kAvatarUploadPath,
        fileField: 'avatar',
        filePath: filePath,
        fields: const <String, Object?>{});
    final Object? url = r is Map ? r['avatarUrl'] : null;
    return url is String && url.isNotEmpty ? url : null;
  }

  @override
  Future<void> remove() =>
      _api.post(kAvatarUploadPath, <String, Object?>{'action': 'remove'});
}

/// Demo: keeps the picked file on the device, nothing is uploaded.
class DemoAvatarRepository implements AvatarRepository {
  @override
  Future<String?> upload(String filePath) async => filePath;

  @override
  Future<void> remove() async {}
}

final Provider<AvatarRepository> avatarRepositoryProvider =
    Provider<AvatarRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiAvatarRepository(api) : DemoAvatarRepository();
});

/// Round profile photo; without one, the first letter of [name], or the
/// person icon when there is no name either.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.url, this.radius = 40, this.name});
  final String? url;
  final double radius;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final String? u = url;
    ImageProvider<Object>? image;
    if (u != null && u.isNotEmpty) {
      if (u.startsWith('http')) {
        image = NetworkImage(u);
      } else if (!kIsWeb) {
        image = FileImage(File(u)); // demo mode: the picked file
      }
    }
    final String initial = (name ?? '').trim();
    return CircleAvatar(
      radius: radius,
      backgroundColor: context.colors.bgElevated,
      foregroundImage: image,
      onForegroundImageError: image == null ? null : (_, __) {},
      child: initial.isEmpty
          ? Icon(Icons.person, size: radius, color: context.colors.textMuted)
          : Text(String.fromCharCode(initial.runes.first),
              style: TextStyle(
                  fontSize: radius * 0.8,
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary)),
    );
  }
}
