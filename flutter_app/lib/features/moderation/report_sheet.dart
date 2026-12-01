import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'report_repository.dart';

/// Opens the report sheet; shows the result as a snackbar.
///
/// [successMessage] replaces the server's confirmation text when given.
Future<void> showReportSheet(
  BuildContext context, {
  required String targetType,
  required String targetId,
  String? successMessage,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: UstanomiTokens.bgSurface,
    builder: (BuildContext context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ReportSheet(
          targetType: targetType,
          targetId: targetId,
          successMessage: successMessage),
    ),
  );
}

class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({
    super.key,
    required this.targetType,
    required this.targetId,
    this.successMessage,
  });

  final String targetType;
  final String targetId;
  final String? successMessage;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  String? _reason;
  final TextEditingController _details = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  bool get _canSend =>
      _reason != null &&
      !_busy &&
      (_reason != 'OTHER' || _details.text.trim().length >= 5);

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final String msg = await ref.read(reportRepositoryProvider).report(
            targetType: widget.targetType,
            targetId: widget.targetId,
            reasonCode: _reason!,
            details: _details.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger
          .showSnackBar(SnackBar(content: Text(widget.successMessage ?? msg)));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Neden şikâyet ediyorsunuz?',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Şikâyetiniz gizli tutulur.',
                style:
                    TextStyle(color: UstanomiTokens.textMuted, fontSize: 13)),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (String? v) => setState(() => _reason = v),
              child: Column(children: <Widget>[
                for (final MapEntry<String, String> r in kReportReasons.entries)
                  RadioListTile<String>(
                    value: r.key,
                    title: Text(r.value),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
              ]),
            ),
            if (_reason == 'OTHER')
              TextField(
                controller: _details,
                autofocus: true,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Kısaca açıklayın',
                  border: OutlineInputBorder(),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: const TextStyle(color: UstanomiTokens.accentCoral)),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _canSend ? _send : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: UstanomiTokens.accentCoral,
                foregroundColor: Colors.white,
              ),
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white))
                  : const Text('Şikâyet et'),
            ),
          ],
        ),
      ),
    );
  }
}
