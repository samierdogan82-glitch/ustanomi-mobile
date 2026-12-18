/// Normalizes Turkish mobile numbers to E.164 (`+905XXXXXXXXX`).
/// Accepts `05xx xxx xx xx`, `5xxxxxxxxx`, `905xx...`, `+90 5xx...`; returns null if invalid.
String? normalizeTrMobile(String input) {
  if (input.length > 40) return null;
  final String compact = input.replaceAll(RegExp(r'[ ().-]'), '');
  final RegExpMatch? match =
      RegExp(r'^(?:\+?90|0)?(5[0-9]{9})$').firstMatch(compact);
  return match == null ? null : '+90${match[1]}';
}

/// `+905321234567` -> `+90 532 *** ** 67` for on-screen confirmation.
String maskTrMobile(String e164) {
  if (normalizeTrMobile(e164) != e164) return '***';
  return '+90 ${e164.substring(3, 6)} *** ** ${e164.substring(11)}';
}

bool isValidOtp(String code) => RegExp(r'^\d{6}$').hasMatch(code);
