import 'package:material_ui/material_ui.dart';

import '../core/professions.dart';

/// Two-step profession choice: a cluster row (Ev, Oto & Lojistik, Dijital, …),
/// then that cluster's professions. Keeps forms short with ~30 professions.
class ProfessionPicker extends StatefulWidget {
  const ProfessionPicker(
      {super.key,
      required this.value,
      required this.onChanged,
      this.enabled = true});

  final String? value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  State<ProfessionPicker> createState() => _ProfessionPickerState();
}

class _ProfessionPickerState extends State<ProfessionPicker> {
  late String _cluster = _clusterFor(widget.value);

  static String _clusterFor(String? profession) =>
      profession == null || profession.isEmpty
          ? kProfessionClusters.first.code
          : clusterOfProfession(profession);

  @override
  void didUpdateWidget(ProfessionPicker old) {
    super.didUpdateWidget(old);
    final String? v = widget.value;
    if (v != null && v != old.value) _cluster = _clusterFor(v);
  }

  @override
  Widget build(BuildContext context) {
    final ProfessionCluster cluster = kProfessionClusters
        .firstWhere((ProfessionCluster c) => c.code == _cluster);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: <Widget>[
            for (final ProfessionCluster c in kProfessionClusters)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: ValueKey<String>('cluster-${c.code}'),
                  label: Text(c.label),
                  selected: c.code == _cluster,
                  onSelected: widget.enabled
                      ? (_) => setState(() => _cluster = c.code)
                      : null,
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
          for (final String p in cluster.professions)
            FilterChip(
              label: Text(p),
              selected: widget.value == p,
              onSelected: widget.enabled ? (_) => widget.onChanged(p) : null,
            ),
        ]),
      ],
    );
  }
}
