import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../auth/auth_controller.dart';
import 'upload_repository.dart';
import 'upload_screen.dart' show PickedVideo;

String _slash(String p) => p.replaceAll(r'\', '/');

/// An unpublished video kept on this device: the file, the form and the
/// trim / cover. Only visible to its owner (never sent to the server).
class VideoDraft {
  const VideoDraft({
    required this.id,
    required this.videoPath,
    required this.savedAt,
    this.posterPath,
    this.title = '',
    this.category = '',
    this.description = '',
    this.priceKurus = 0,
    this.duration = Duration.zero,
    this.sizeBytes = 0,
    this.edit,
  });

  final String id;
  final String videoPath;
  final String? posterPath;
  final String title;
  final String category;
  final String description;
  final int priceKurus;
  final Duration duration;
  final int sizeBytes;
  final ClipEdit? edit;
  final DateTime savedAt;

  PickedVideo get picked => PickedVideo(
      path: videoPath,
      sizeBytes: sizeBytes,
      duration: duration,
      posterPath: posterPath);

  VideoDraft copyWith({String? videoPath, String? posterPath}) => VideoDraft(
        id: id,
        videoPath: videoPath ?? this.videoPath,
        posterPath: posterPath ?? this.posterPath,
        title: title,
        category: category,
        description: description,
        priceKurus: priceKurus,
        duration: duration,
        sizeBytes: sizeBytes,
        edit: edit,
        savedAt: savedAt,
      );

  /// Full paths for this draft: relative ones are joined onto [base] (the
  /// owner's drafts folder); an absolute one that no longer exists (iOS gives
  /// the app a new container path after an update) is looked up by file name
  /// in the draft's own folder.
  VideoDraft resolveIn(String base) {
    String? full(String? p) {
      if (p == null || p.isEmpty) return p;
      final String n = _slash(p);
      final bool absolute =
          n.startsWith('/') || RegExp(r'^[A-Za-z]:/').hasMatch(n);
      if (!absolute) return '$base/$n';
      if (File(p).existsSync()) return p;
      return '$base/$id/${n.substring(n.lastIndexOf('/') + 1)}';
    }

    return copyWith(videoPath: full(videoPath), posterPath: full(posterPath));
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'videoPath': videoPath,
        'posterPath': posterPath,
        'title': title,
        'category': category,
        'description': description,
        'priceKurus': priceKurus,
        'durationMs': duration.inMilliseconds,
        'sizeBytes': sizeBytes,
        if (edit != null) ...<String, Object?>{
          'trimStartMs': edit!.start.inMilliseconds,
          'trimEndMs': edit!.end.inMilliseconds,
          'coverMs': edit!.coverAt?.inMilliseconds,
        },
        'savedAt': savedAt.toUtc().toIso8601String(),
      };

  factory VideoDraft.fromJson(Map<String, Object?> j) {
    int n(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
    final int? start = int.tryParse('${j['trimStartMs']}');
    final int? end = int.tryParse('${j['trimEndMs']}');
    final int? cover = int.tryParse('${j['coverMs']}');
    return VideoDraft(
      id: '${j['id'] ?? ''}',
      videoPath: '${j['videoPath'] ?? ''}',
      posterPath: j['posterPath'] as String?,
      title: '${j['title'] ?? ''}',
      category: '${j['category'] ?? ''}',
      description: '${j['description'] ?? ''}',
      priceKurus: n('priceKurus'),
      duration: Duration(milliseconds: n('durationMs')),
      sizeBytes: n('sizeBytes'),
      edit: start != null && end != null
          ? ClipEdit(
              start: Duration(milliseconds: start),
              end: Duration(milliseconds: end),
              coverAt: cover == null ? null : Duration(milliseconds: cover))
          : null,
      savedAt:
          DateTime.tryParse('${j['savedAt']}')?.toLocal() ?? DateTime.now(),
    );
  }
}

/// Where drafts live. Newest first.
abstract interface class DraftStore {
  Future<List<VideoDraft>> list();

  /// Saves (or replaces, same id) a draft; returns it as stored (its files
  /// copied into the store, so the OS cannot clear them from a cache).
  Future<VideoDraft> save(VideoDraft draft);
  Future<void> delete(String id);
}

/// Drafts under `<app documents>/drafts/<owner>/`: one folder per draft
/// holding the video and cover copies, plus `index.json` (paths relative to
/// the owner folder, so an app-container move cannot break them). Each
/// account has its own folder; drafts never cross accounts.
class FileDraftStore implements DraftStore {
  FileDraftStore(this._root, {this.userId});
  final Future<Directory> Function() _root;
  final int? userId;

  Future<Directory> _dir() async {
    final Directory d = Directory(
        '${(await _root()).path}/drafts/${userId == null ? 'guest' : 'u$userId'}');
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  Future<File> _index() async => File('${(await _dir()).path}/index.json');

  Future<List<VideoDraft>> _read() async {
    final File f = await _index();
    final String base = (await _dir()).path;
    if (!f.existsSync()) return <VideoDraft>[];
    try {
      final Object? j = jsonDecode(await f.readAsString());
      return j is List
          ? j
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> m) =>
                  VideoDraft.fromJson(m.cast<String, Object?>())
                      .resolveIn(base))
              .where((VideoDraft d) => File(d.videoPath).existsSync())
              .toList()
          : <VideoDraft>[];
    } on FormatException {
      return <VideoDraft>[];
    }
  }

  Future<void> _write(List<VideoDraft> drafts) async {
    final String base = _slash((await _dir()).path);
    String? rel(String? p) {
      if (p == null) return null;
      final String n = _slash(p);
      return n.startsWith('$base/') ? n.substring(base.length + 1) : p;
    }

    await (await _index()).writeAsString(jsonEncode(<Object?>[
      for (final VideoDraft d in drafts)
        d
            .copyWith(
                videoPath: rel(d.videoPath), posterPath: rel(d.posterPath))
            .toJson(),
    ]));
  }

  /// Copies [path] into [folder] unless it is already there.
  Future<String?> _keep(String? path, Directory folder, String name) async {
    if (path == null || !File(path).existsSync()) return path;
    if (_slash(File(path).parent.path) == _slash(folder.path)) return path;
    final String ext = path.contains('.') ? path.split('.').last : 'bin';
    final String dest = '${folder.path}/$name.$ext';
    // Never copy a file onto itself (that would truncate the source).
    if (_slash(path) == _slash(dest)) return path;
    return (await File(path).copy(dest)).path;
  }

  @override
  Future<List<VideoDraft>> list() async => (await _read())
    ..sort((VideoDraft a, VideoDraft b) => b.savedAt.compareTo(a.savedAt));

  @override
  Future<VideoDraft> save(VideoDraft draft) async {
    final Directory folder = Directory('${(await _dir()).path}/${draft.id}');
    if (!folder.existsSync()) await folder.create(recursive: true);
    final VideoDraft stored = draft.copyWith(
      videoPath: await _keep(draft.videoPath, folder, 'video'),
      posterPath: await _keep(draft.posterPath, folder,
          'cover_${DateTime.now().millisecondsSinceEpoch}'),
    );
    final List<VideoDraft> all = await _read()
      ..removeWhere((VideoDraft d) => d.id == draft.id)
      ..add(stored);
    await _write(all);
    return stored;
  }

  @override
  Future<void> delete(String id) async {
    final List<VideoDraft> all = await _read()
      ..removeWhere((VideoDraft d) => d.id == id);
    await _write(all);
    final Directory folder = Directory('${(await _dir()).path}/$id');
    if (folder.existsSync()) await folder.delete(recursive: true);
  }
}

/// Web (no file system) and tests: drafts for this run only.
class MemoryDraftStore implements DraftStore {
  final Map<String, VideoDraft> _all = <String, VideoDraft>{};

  @override
  Future<List<VideoDraft>> list() async => _all.values.toList()
    ..sort((VideoDraft a, VideoDraft b) => b.savedAt.compareTo(a.savedAt));

  @override
  Future<VideoDraft> save(VideoDraft draft) async => _all[draft.id] = draft;

  @override
  Future<void> delete(String id) async => _all.remove(id);
}

final Provider<DraftStore> draftStoreProvider = Provider<DraftStore>((Ref ref) {
  // One store per account: signing out or switching rebuilds it (and the
  // drafts list that watches it).
  final int? userId =
      ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
  return kIsWeb
      ? MemoryDraftStore()
      : FileDraftStore(getApplicationDocumentsDirectory, userId: userId);
});

/// The drafts list the UI shows; [save] / [delete] keep it current.
class DraftsController extends AsyncNotifier<List<VideoDraft>> {
  @override
  Future<List<VideoDraft>> build() => ref.watch(draftStoreProvider).list();

  Future<VideoDraft> save(VideoDraft draft) async {
    final VideoDraft stored = await ref.read(draftStoreProvider).save(draft);
    state =
        AsyncData<List<VideoDraft>>(await ref.read(draftStoreProvider).list());
    return stored;
  }

  Future<void> delete(String id) async {
    await ref.read(draftStoreProvider).delete(id);
    state =
        AsyncData<List<VideoDraft>>(await ref.read(draftStoreProvider).list());
  }
}

final AsyncNotifierProvider<DraftsController, List<VideoDraft>> draftsProvider =
    AsyncNotifierProvider<DraftsController, List<VideoDraft>>(
        DraftsController.new);

/// New draft id: time-based, unique enough on one device.
String newDraftId() => 'd${DateTime.now().microsecondsSinceEpoch}';
