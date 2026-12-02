import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../messages/messages_repository.dart' show kNotificationsPath;

const String kNotifPrefsPath = '/settings/notifications';
const String kNotifPrefsTitle = 'Bildirim tercihleri';
const String kAlwaysOnNote =
    'Teklif, iş, ödeme ve hesap güvenliği bildirimleri her zaman gelir.';
const String kPrefsSaveFailed = 'Tercih kaydedilemedi, tekrar deneyin.';

/// Types the server lets a user mute (USTANOMI_NOTIF_MUTABLE), in its order.
const Map<String, String> kMutableNotifTypes = <String, String>{
  'NEW_MESSAGE': 'Yeni mesajlar',
  'NEW_COMMENT': 'Yorumlar',
  'NEW_FOLLOWER': 'Yeni takipçiler',
  'NEW_LEAD': 'Size uygun yeni talepler',
  'MENTION': 'Bahsetmeler (@)',
  'NEW_LIKE': 'Beğeniler',
};

/// notifications.php ?action=prefs / set_prefs: the muted types.
abstract interface class NotificationPrefsRepository {
  Future<List<String>> load();
  Future<List<String>> save(List<String> muted);
}

List<String> _known(Object? v) =>
    v is List ? kMutableNotifTypes.keys.where(v.contains).toList() : <String>[];

class ApiNotificationPrefsRepository implements NotificationPrefsRepository {
  ApiNotificationPrefsRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<String>> load() async {
    final Object? r = await _api
        .get(kNotificationsPath, query: <String, Object?>{'action': 'prefs'});
    return _known(r is Map ? r['muted'] : null);
  }

  @override
  Future<List<String>> save(List<String> muted) async {
    final Object? r = await _api.post(kNotificationsPath,
        <String, Object?>{'action': 'set_prefs', 'muted': muted});
    return _known(r is Map ? r['muted'] : null);
  }
}

/// Demo: kept in memory for this run.
class DemoNotificationPrefsRepository implements NotificationPrefsRepository {
  List<String> _muted = <String>[];

  @override
  Future<List<String>> load() async => List<String>.of(_muted);

  @override
  Future<List<String>> save(List<String> muted) async => _muted = _known(muted);
}

final Provider<NotificationPrefsRepository>
    notificationPrefsRepositoryProvider =
    Provider<NotificationPrefsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiNotificationPrefsRepository(api)
      : DemoNotificationPrefsRepository();
});

const String kSmsFallbackTitle = 'SMS ile bilgilendir';
const String kSmsFallbackNote =
    'Teklif, iş ve ödeme bildirimlerini 10 dakika içinde görmezseniz SMS göndeririz (günde en fazla 3).';

/// notifications.php prefs.smsFallback / set_sms_fallback: SMS for unread
/// offer, job and payment notifications (server: includes/sms-fallback.php).
abstract interface class SmsFallbackRepository {
  Future<bool> load();
  Future<bool> save(bool enabled);
}

class ApiSmsFallbackRepository implements SmsFallbackRepository {
  ApiSmsFallbackRepository(this._api);
  final ApiClient _api;

  @override
  Future<bool> load() async {
    final Object? r = await _api
        .get(kNotificationsPath, query: <String, Object?>{'action': 'prefs'});
    // On by default, also for a server that does not report it yet.
    return !(r is Map && r['smsFallback'] == false);
  }

  @override
  Future<bool> save(bool enabled) async {
    final Object? r = await _api.post(kNotificationsPath,
        <String, Object?>{'action': 'set_sms_fallback', 'enabled': enabled});
    return r is Map ? r['smsFallback'] == true : enabled;
  }
}

/// Demo: kept in memory for this run.
class DemoSmsFallbackRepository implements SmsFallbackRepository {
  bool _enabled = true;

  @override
  Future<bool> load() async => _enabled;

  @override
  Future<bool> save(bool enabled) async => _enabled = enabled;
}

final Provider<SmsFallbackRepository> smsFallbackRepositoryProvider =
    Provider<SmsFallbackRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiSmsFallbackRepository(api)
      : DemoSmsFallbackRepository();
});

/// Ayarlar > Bildirim tercihleri: one switch per mutable type.
class NotificationPrefsScreen extends ConsumerStatefulWidget {
  const NotificationPrefsScreen({super.key});

  @override
  ConsumerState<NotificationPrefsScreen> createState() =>
      _NotificationPrefsScreenState();
}

class _NotificationPrefsScreenState
    extends ConsumerState<NotificationPrefsScreen> {
  List<String>? _muted;
  bool _loadFailed = false;
  bool _saving = false;

  /// null until loaded (or when loading failed): the switch is then hidden.
  bool? _smsFallback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final List<String> m =
          await ref.read(notificationPrefsRepositoryProvider).load();
      if (mounted) setState(() => _muted = m);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
    try {
      final bool sms = await ref.read(smsFallbackRepositoryProvider).load();
      if (mounted) setState(() => _smsFallback = sms);
    } catch (_) {
      // Optional setting: the rest of the screen still works without it.
    }
  }

  Future<void> _toggleSms(bool on) async {
    final bool before = _smsFallback!;
    setState(() {
      _smsFallback = on;
      _saving = true;
    });
    try {
      final bool saved = await ref.read(smsFallbackRepositoryProvider).save(on);
      if (mounted) setState(() => _smsFallback = saved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _smsFallback = before);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(kPrefsSaveFailed)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggle(String type, bool on) async {
    final List<String> before = _muted!;
    final List<String> next = kMutableNotifTypes.keys
        .where((String t) => t == type ? !on : before.contains(t))
        .toList();
    setState(() {
      _muted = next;
      _saving = true;
    });
    try {
      final List<String> saved =
          await ref.read(notificationPrefsRepositoryProvider).save(next);
      if (mounted) setState(() => _muted = saved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _muted = before);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(kPrefsSaveFailed)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<String>? muted = _muted;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => backOrHome(context)),
        title: const Text(kNotifPrefsTitle),
        backgroundColor: UstanomiTokens.bgPrimary,
      ),
      body: muted == null
          ? Center(
              child: _loadFailed
                  ? const Text('Tercihler yüklenemedi.',
                      style: TextStyle(color: UstanomiTokens.textMuted))
                  : const CircularProgressIndicator())
          : ListView(children: <Widget>[
              for (final MapEntry<String, String> e
                  in kMutableNotifTypes.entries)
                SwitchListTile(
                  key: Key('notif-pref-${e.key}'),
                  title: Text(e.value),
                  value: !muted.contains(e.key),
                  onChanged: _saving ? null : (bool on) => _toggle(e.key, on),
                ),
              if (_smsFallback != null) ...<Widget>[
                const Divider(height: 24),
                SwitchListTile(
                  key: const Key('notif-pref-sms-fallback'),
                  title: const Text(kSmsFallbackTitle),
                  subtitle: const Text(kSmsFallbackNote),
                  value: _smsFallback!,
                  onChanged: _saving ? null : _toggleSms,
                ),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: Text(kAlwaysOnNote,
                    style: TextStyle(
                        color: UstanomiTokens.textMuted, fontSize: 12)),
              ),
            ]),
    );
  }
}
