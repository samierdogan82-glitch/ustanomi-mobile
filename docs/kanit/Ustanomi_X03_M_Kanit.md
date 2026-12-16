# X03-M · Ödeme dili ve onay sürümü · 17.12.2026
- Randevu ekranları, bildirimler, sohbet ve iletişim maskesi, profil ve IBAN uyarısı güncellendi. Ödeme hesapları ve `HAVUZ_HESAPTA` protokol değeri korunuyor.
- [Dart kaynağı](../../flutter_app/lib/features/legal/legal_texts.dart) ve üretilen HTML’lerde “Ödeme, iş onaylanana kadar PayTR'de bekler.” kullanıldı. Hukukçu teyidine kadar taslak.
- PHP ve Flutter sürümü `2026-12-17`. Önceki `2026-12-15.2` yeni onay için geçersiz. Eski kayıtlar güncellenmedi. G3’te PHP sürüm denetimi de geçti.
- [Ödeme dili testi](../../tests/php/payment_copy_test.php) 263 dosyayı denetledi. PHP 8.2.36 ve PDO SQLite ile 85/85 test dosyası geçti. Onay 48/48, ödeme onayı 26/26, mesajlaşma 27/27.
- `flutter test --no-pub` 765/765, commit öncesi 7 dosyalık tekrar 56/56 geçti. SessionStore başlatma ve çevrimdışı bildirim uyarıları çıktı. Değişen 9 dosyada `dart analyze` temiz.
- `node --test tests/*.test.mjs` 75/75, `biome check .` 41 dosya ve `git diff --check` geçti. G3 son sağlık kontrolü 200, bekleyen geçiş 0.
- Kapsam dışı eski ifadeler · `admin/admin-app.js`, `admin/admin-domain.js`, `admin/index.html`, `www/capacitor-bridge.js`, `www/index.html`. Mağaza metinleri değiştirilmedi.
- Altı HTML belgesi `flutter_app/tool/legal/gen_legal_html.dart` ile üretildi. Değişen dosya ve satırlar [ortak günlükte](../../../Ustanomi_Ortak_Calisma.md) kayıtlı.
- Test sürümü `g3-9ea07e4-d6a5bb253e1f-w03-x03m`. C-AYIR · Yerel dal `codex/x03-metin`. Gerçek ödeme/SMS, canlı dağıtım, push ve PR yok.
