/// Turkish national id (TCKN) checks; mirrors includes/kyc.php
/// validate_tckn_checksum so the form refuses typos before the request.
library;

/// Digits only (spaces and separators removed).
String normalizeTckn(String raw) => raw.replaceAll(RegExp(r'\D'), '');

/// Official 11-digit checksum: first digit non-zero, the 10th digit is
/// ((odd positions * 7) - even positions) mod 10 and the 11th is the sum of
/// the first ten mod 10.
bool isValidTckn(String raw) {
  final String s = normalizeTckn(raw);
  if (s.length != 11 || s.codeUnitAt(0) == 0x30) return false;
  final List<int> d = s.codeUnits.map((int c) => c - 0x30).toList();
  final int odd = d[0] + d[2] + d[4] + d[6] + d[8];
  final int even = d[1] + d[3] + d[5] + d[7];
  final int d10 = (((odd * 7) - even) % 10 + 10) % 10;
  int sum = 0;
  for (int i = 0; i < 10; i++) {
    sum += d[i];
  }
  return d[9] == d10 && d[10] == sum % 10;
}

/// Message for the identity step, null when [raw] passes.
String? tcknError(String raw) {
  final String s = normalizeTckn(raw);
  if (s.isEmpty) return 'T.C. Kimlik Numaranızı girin.';
  if (s.length != 11) return 'T.C. Kimlik No 11 haneli olmalı.';
  if (!isValidTckn(s)) return 'Geçersiz T.C. Kimlik Numarası.';
  return null;
}
