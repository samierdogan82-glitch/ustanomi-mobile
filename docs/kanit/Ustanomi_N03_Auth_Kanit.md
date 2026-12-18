# N03-AUTH ve N03-LOG · 18 Aralık 2026 · yerel kanıt
- `codex/n03-auth` tabanı `codex/x09` (`247e448`). Y1 ve Y2 için pilotta `register_kyc`, `forgot_password_request` ve `forgot_password_reset` HTTP 403 döndürüyor. OTP hesabı eski parolayla açılamıyor.
- O10 · PHP ve Flutter yalnız Türkiye cep numarasını kabul edip `+905XXXXXXXXX` biçimine getiriyor. Numarasız kimlikler korunuyor. Tekillik kullanıcı tablosunda da uygulanıyor.
- `database/migrations/2027_01_14_n03_auth.sql` yazmalar durdurularak uygulanmalı. Geçersiz veya çakışan numara geçişi durdurur. Otomatik birleştirme yok. Eski OTP hesabı için oluşturma kaydı ve telefon e-postası eşleşmeli, kanıtsız eşleşmeler destek incelemesine gider.
- B7 · Geçiş, sıfırlaması tamamlanmış hesapların tüm açık `auth_sessions` kayıtlarını iptal eder ve kullanılmamış kodları geçersiz kılar. İki eski oturumun iptali ve ilgisiz oturumun korunması sınandı.
- L1–L3 · Kullanıcı giriş hatasında e-posta yok. Yönetici deneme sayacı ve audit aynı HMAC değerini kullanıyor. Ham hata ve SMS sağlayıcı metni kaldırıldı. Talep, teklif ve revizyonlarda kayıt ve okuma maskesi sınandı.
- L4–L5 · Flutter yalnız hata türünü ve uygulama kaynak konumlarını gönderiyor. Düz telefon oturuma yazılmıyor, eski alan ilk erişimde siliniyor. Geçmiş audit kayıtları değiştirilmedi.
- `tests/e2e/isolated.py --mysql-bin <bin> --php <php> --scenario <ad>` ile geçici MySQL 8.0.46 ve PHP 8.2 üzerinde `n03_auth` 51, `pilot` 267, `checkout_refund` 44, `payout_export` 28 PASS. Gerçek SMS ve ödeme yok.
- PHP 87/87 test dosyası (`tests/php/n03_auth_test.php` 35 PASS), Flutter `test --no-pub` 775/775, Node 75/75 geçti. Dart analizi 11, PHP sözdizimi 57 ve Biome 41 dosyada temiz.
- Yalnız yerel test ve commit. Uzak veritabanı geçişi, cihazda sürüm testi, push, PR ve sunucu dağıtımı yapılmadı.
