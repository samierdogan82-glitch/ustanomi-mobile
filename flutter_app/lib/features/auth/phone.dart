/// Normalizes Turkish mobile numbers to E.164 (`+905XXXXXXXXX`).
/// Accepts `05xx xxx xx xx`, `5xxxxxxxxx`, `905xx...`, `+90 5xx...`; returns null if invalid.
String? normalizeTrMobile(String input) {
  String d = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('90') && d.length == 12) d = d.substring(2);
  if (d.startsWith('0') && d.length == 11) d = d.substring(1);
  if (d.length != 10 || !d.startsWith('5')) return null;
  return '+90$d';
}

/// `+905321234567` -> `+90 532 *** ** 67` for on-screen confirmation.
String maskTrMobile(String e164) {
  if (e164.length != 13) return e164;
  return '+90 ${e164.substring(3, 6)} *** ** ${e164.substring(11)}';
}

bool isValidOtp(String code) => RegExp(r'^\d{6}$').hasMatch(code);
