# Ustanomi N03-DESTEK Kanıtı (Not 1)

- **Dal:** `ag/n03-destek` (taban `d8a0c5e`)
- **Tarih:** 2026-12-18

## Yapılanlar
1. **Uygulama (`flutter_app`):**
   - `kErrorPhoneReviewRequired = 'PHONE_REVIEW_REQUIRED'` ve `ApiException.needsOtpSupport` eklendi.
   - `ApiAuthRepository.verifyOtp` artık sunucudan dönen `errorCode` değerini `ApiException`'a aktarıyor; `OtpLoginScreen` üzerinde `PHONE_REVIEW_REQUIRED` alındığında `Destek: kvkk@ustanomi.com` (`kSupportEmail`) bağlantısı açılıyor.
2. **Admin Paneli (`api/admin/users.php`, `admin/admin-live-data.js`, `admin/admin-app.js`):**
   - `GET action=phone_review_queue` ve `list?status=phone_review` ile doğrulanmamış/pasif `+905...` kayıtları (`is_phone_placeholder`, `has_otp_audit`) listeleniyor.
   - `POST action=resolve_phone_review` (`users.phone_review`, yalnız `SUPER_ADMIN` + CSRF + gerekçe zorunlu) ile iki denetimli çözüm eklendi: `verify_owner` (aktif hesapta `phone_otp_verified=1`, refresh iptali, `USER_PHONE_REVIEW_VERIFIED` + `OTP_USER_CREATED` audit) ve `release_phone` (numarayı `''` yapar, refresh iptali, `USER_PHONE_RELEASED` audit).
3. **Onarım ve Prosedür (`scripts/repair-otp-verified.php`, `docs/PHONE_REVIEW_RUNBOOK.md`):**
   - Yalnız `@phone.ustanomi.invalid` + `OTP_LOGIN`/`OTP_USER_CREATED` izi bulunan aktif hesaplar için varsayılanı dry-run (yalnız iç ID basar), `--apply --reason="..."` ile kilitleyip `OTP_VERIFIED_REPAIRED` yazan CLI betiği ve destek prosedürü eklendi.

## Doğrulama
- `php -l` (`api/admin/users.php`, `scripts/repair-otp-verified.php`, `tests/e2e/n03_auth_http.php`): temiz
- `php tests/php/n03_auth_test.php`: tüm kontroller PASS
- `node --test tests/admin-live-data.test.mjs`: 13/13 PASS
- `biome check .`: 41/41 temiz
- `flutter test --no-pub test/otp_login_screen_test.dart test/auth_test.dart`: 15/15 PASS
- `isolated.py --scenario n03_auth`: tüm N03 + N03-DESTEK HTTP/DB assertions PASS (`phone_review_queue`, `release_phone` + gerçek OTP girişi, `verify_owner` + çift audit)
