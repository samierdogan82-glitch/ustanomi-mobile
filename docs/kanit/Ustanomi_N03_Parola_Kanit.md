# Ustanomi N03-PAROLA Kanıtı (Not 4)

- **Dal:** `ag/n03-parola` (taban `7f3a29c`)
- **Tarih:** 2026-12-18

## Yapılanlar
1. **Eski Parolalı Giriş Pilotta Kapatıldı (`api/auth_kyc.php`):**
   - `action=login` artık `register_kyc`, `forgot_password_request` ve `forgot_password_reset` ile birlikte `403 PILOT_OTP_ONLY` döndürür; şifre doğrulama (`password_verify`) ve oturum açma yolu kaldırıldı (uygulama yalnız SMS OTP / Apple ile giriş kullanır; yönetim paneli `api/admin/auth.php` kendi TOTP kapısından ayrı çalışır).
2. **`admin_login_target()` Sabit Takma Ad (`includes/admin-security.php`):**
   - `ADMIN_TOTP_KEY` boş olduğunda dahi `null` yerine 64 karakterlik HKDF/SHA-256 takma adı üretir (`APP_KEY`/`DB_PASS` veya domain-separated SHA-256), böylece e-posta başına deneme sayacı her ortamda kesintisiz çalışır.

## Doğrulama
- `php -l` (`api/auth_kyc.php`, `includes/admin-security.php`, `tests/php/n03_auth_test.php`, `tests/e2e/n03_auth_http.php`): temiz
- `php tests/php/n03_auth_test.php`: tüm kontroller PASS
- `isolated.py --scenario n03_auth`: OTP ve e-posta hesapları için `auth_kyc.php` `action=login` 403 `PILOT_OTP_ONLY`, admin sayacı PASS
