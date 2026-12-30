import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/media_auth.dart';

enum PosterSource { network, asset, file, none }

/// Where a poster comes from: `http(s)` URLs are fetched, `assets/` are bundled
/// local brand/sample assets, anything else is a local file path; empty = none.
PosterSource posterSourceKind(String? url) {
  if (url == null || url.trim().isEmpty) return PosterSource.none;
  if (url.startsWith('assets/')) return PosterSource.asset;
  final Uri? u = Uri.tryParse(url);
  if (u != null && (u.scheme == 'http' || u.scheme == 'https')) {
    return PosterSource.network;
  }
  return kIsWeb ? PosterSource.none : PosterSource.file;
}

/// Cover image behind a video (feed while buffering, profile grid tiles).
/// Falls back to [fallback] (or a dark surface) when missing or broken.
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallback,
  });

  final String? url;
  final BoxFit fit;
  final Alignment alignment;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final Widget empty =
        fallback ?? const ColoredBox(color: UstanomiTokens.bgSurface);
    Widget onError(BuildContext _, Object __, StackTrace? ___) => empty;
    return switch (posterSourceKind(url)) {
      PosterSource.none => empty,
      PosterSource.network => Image.network(url!,
          headers: MediaAuth.headersFor(url!),
          fit: fit,
          alignment: alignment,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: onError),
      PosterSource.asset => Image.asset(url!,
          fit: fit, alignment: alignment, errorBuilder: onError),
      PosterSource.file => Image.file(File(url!),
          fit: fit,
          alignment: alignment,
          gaplessPlayback: true,
          errorBuilder: onError),
    };
  }
}
