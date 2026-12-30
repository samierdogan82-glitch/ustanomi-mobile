import 'package:material_ui/material_ui.dart';

import '../../core/network/api_client.dart';

const String _path = '/api/service_support.php';

class ServiceSupport extends StatefulWidget {
  const ServiceSupport({super.key, required this.jobId, required this.api});
  final int jobId;
  final ApiClient api;

  @override
  State<ServiceSupport> createState() => _ServiceSupportState();
}

class _ServiceSupportState extends State<ServiceSupport> {
  late Future<Object?> _result;

  @override
  void initState() {
    super.initState();
    _result = _load();
  }

  Future<Object?> _load() =>
      widget.api.get(_path, query: <String, Object?>{'jobId': widget.jobId});

  Future<void> _report(String kind, String title, int previous) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('$title bildirimi'),
        content: Text('İş #${widget.jobId} için destek kaydı açılsın mı? '
            'Bu bildirim ödemeyi durdurmaz.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bildir')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _result = widget.api.post(_path, <String, Object?>{
        'jobId': widget.jobId,
        'kind': kind,
        'previousId': previous,
      });
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Destek · İş #${widget.jobId}',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              const Text(
                  'Acil durumlarda bu ekranı beklemeyin. Destek kaydı, ödeme itirazından ayrıdır.'),
              const SizedBox(height: 16),
              FutureBuilder<Object?>(
                future: _result,
                builder:
                    (BuildContext context, AsyncSnapshot<Object?> snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError || snapshot.data is! Map) {
                    return TextButton(
                      onPressed: () => setState(() => _result = _load()),
                      child:
                          const Text('Kayıtlar alınamadı. Yeniden kontrol et'),
                    );
                  }
                  final Map<String, Object?> data =
                      (snapshot.data! as Map).cast<String, Object?>();
                  final Map<String, List<Object?>> categories =
                      (data['categories']! as Map)
                          .cast<String, List<Object?>>();
                  final List<Map<String, Object?>> cases =
                      (data['cases']! as List).cast<Map<String, Object?>>();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('${data['warranty']}\n${data['terms']}'),
                      const Divider(height: 28),
                      for (final String kind in categories.keys)
                        _button(
                            kind, categories[kind]!.first! as String, cases),
                      for (final Map<String, Object?> row in cases)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              '#${row['id']} · ${categories[row['kind']]!.first}'),
                          subtitle: Text(row['resolved_at'] == null
                              ? 'Başvuru açık · ${row['opened_at']} UTC'
                              : '${categories[row['kind']]!.last} · ${row['resolved_at']} UTC'),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );

  Widget _button(String kind, String title, List<Map<String, Object?>> cases) {
    final Map<String, Object?>? last =
        cases.where((Map<String, Object?> c) => c['kind'] == kind).firstOrNull;
    final bool open = last != null && last['resolved_at'] == null;
    return OutlinedButton(
      onPressed: open
          ? null
          : () => _report(kind, title, int.parse('${last?['id'] ?? 0}')),
      child: Text(open ? '$title · Başvuru açık' : '$title bildir'),
    );
  }
}
