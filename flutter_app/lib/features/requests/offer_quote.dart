/// Monetary amounts cross the API boundary only as integer kuruş.
int? parseOfferMoney(String raw) {
  final String s = raw.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(s)) return null;
  final List<String> parts = s.split('.');
  final int value = int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return value <= 1000000000 ? value : null;
}

class OfferQuote {
  const OfferQuote({
    required this.version,
    required this.status,
    required this.kind,
    required this.validUntil,
    required this.laborKurus,
    required this.materialKurus,
    required this.travelKurus,
    required this.taxKurus,
    required this.totalKurus,
    required this.exclusions,
    this.baseVersion = 0,
    this.changeNote = '',
    this.slotStart,
    this.slotEnd,
  });
  final int version, baseVersion, validUntil;
  final int laborKurus, materialKurus, travelKurus, taxKurus, totalKurus;
  final int? slotStart, slotEnd;
  final String status, kind, exclusions, changeNote;

  bool get expired =>
      validUntil <= DateTime.now().millisecondsSinceEpoch ~/ 1000;
  bool get valid =>
      version > 0 &&
      validUntil > 0 &&
      validUntil <= 253402300799 &&
      exclusions.trim().isNotEmpty &&
      (kind == 'FINAL' || kind == 'ESTIMATE') &&
      laborKurus >= 0 &&
      materialKurus >= 0 &&
      travelKurus >= 0 &&
      taxKurus >= 0 &&
      totalKurus >= 1000 &&
      totalKurus <= 1000000000 &&
      totalKurus == laborKurus + materialKurus + travelKurus + taxKurus;

  static OfferQuote? parse(Object? data) {
    if (data is! Map) return null;
    int number(String key) => data[key] is int ? data[key] as int : -1;
    String text(String key) => data[key] is String ? data[key] as String : '';
    int? slot(String key) =>
        number(key) > 0 && number(key) <= 253402300799 ? number(key) : null;
    final OfferQuote q = OfferQuote(
      version: number('version'),
      baseVersion: number('baseVersion'),
      validUntil: number('validUntil'),
      status: text('status'),
      kind: text('kind'),
      laborKurus: number('laborKurus'),
      materialKurus: number('materialKurus'),
      travelKurus: number('travelKurus'),
      taxKurus: number('taxKurus'),
      totalKurus: number('totalKurus'),
      exclusions: text('exclusions'),
      changeNote: text('changeNote'),
      slotStart: slot('slotStart'),
      slotEnd: slot('slotEnd'),
    );
    return q.valid ? q : null;
  }

  OfferQuote withStatus(String next) => OfferQuote(
      version: version,
      baseVersion: baseVersion,
      status: next,
      kind: kind,
      validUntil: validUntil,
      laborKurus: laborKurus,
      materialKurus: materialKurus,
      travelKurus: travelKurus,
      taxKurus: taxKurus,
      totalKurus: totalKurus,
      exclusions: exclusions,
      changeNote: changeNote,
      slotStart: slotStart,
      slotEnd: slotEnd);
}
