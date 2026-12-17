# X09 · Sürümlü teklifler · 17 Aralık 2026
- `codex/x09` tabanı `codex/w07-yasal` (`d5b3dfc`). Flutter ve PHP, işçilik, malzeme, yol, vergi, toplam, kapsam dışı işler, geçerlilik ve tahmini/kesin fiyat ayrımını birlikte kullanır.
- Ödeme, kilit altındaki güncel kesin fiyatın `offerVersion` ve `totalKurus` değerlerini doğrular. Müşteri kararına kadar fark ayrı kalır. Sözleşme kaydı seçilen sürümü ve onaylı değişiklikleri saklar.
- `tests/e2e/isolated.py --mysql-bin <bin> --php <php> --scenario pilot` geçici MySQL 8.0.46 ve PHP 8.2 ile 261 PASS verdi. `tests/e2e/offer_versions_http.php` pilotun parçasıdır. Aynı düzende `payments` 66 PASS, `checkout_refund` 44 PASS verdi.
- T09 · İptal, süre sınırı, tahmin, eski sürüm ve yanlış tutarda HTTP 409. Kapalı taleplerde tahsilat yok. T10 · Aynı müşterinin eşzamanlı iki oturumu HTTP 200 ve 409 aldı. İkisi de aynı kazananı gördü. Tek etkin ödeme oluştu.
- T11 · Aynı sohbet iki kez açıldı. Mesaj ve v2 reddi 2.500 TL’yi korudu. +500 TL farkın v3 onayı 3.000 TL oldu. Eski sürüm engellendi. Tekrar denemesi aynı işlemi döndürdü. İki ayrı yöneticiyle sahte iade geçti.
- `flutter test --no-pub` 773/773 geçti. Değişen 12 Dart dosyasında analiz temiz. Fiyat dökümü uzadığı için küçük ekran testlerinde onay düğmesine kaydırıldı.
- PHP birim testleri 86/86 dosya geçti. `tests/php/offer_versions_test.php` 20/20, PHP sözdizimi 10/10, Node 75/75, `biome check .` 41 dosya, Git fark denetimi ve Gitleaks temiz.
- Geçişte `database/migrations/2027_01_13_offer_versions.sql`, API ve Flutter birlikte planlanmalı. Sürümsüz eski teklifler ödeme için yenilenmeli. Mevcut G4 APK’sı X09 içermiyor.
- Yalnız yerel test ve commit. Fiziksel cihazda profil geçişi denenmedi. Uzak sunucu, gerçek ödeme/SMS, push, PR ve birleştirme işlemi yapılmadı.
