# G3 · Test API kurulumu ve doğrulama · 17.12.2026
- Önceki DNS engeli kalktı. `test.ustanomi.com` → `185.40.84.181`, geçerli HTTPS, PHP 8.3.35 ve MariaDB 10.11.19.
- Taban `codex/g2-duzeltme` / `9ea07e4` + test profili yaması. 219 dosyalı paketin SHA-256 doğrulaması geçti · `d6a5bb253e1faf97ac756bafd1682f63cc73f37b3072e3f69dd0121dcc965dff`.
- `public_html/api` altında G3 kurulumunda 57 giriş, kod ve yüklemeler web kökü dışında `g3-9ea07e4-1712/` içinde. Sağlık dışında API yalnız test bağlantısı ve yerel sunucuya açık.
- [Profil denetimi](../../scripts/check-test-profile.php) sunucuda geçti. FakeGateway ve FakeSender etkin, SMS yedeği ve FCM kapalı. Ortam dosyaları 600.
- Boş `testu_ustanomi` ve yalnız bu DB’ye yetkili kullanıcı doğrulandı. `php scripts/migrate.php` sonrası 77 tablo, 74/74 geçiş kaydı.
- [HTTPS sağlık](https://test.ustanomi.com/api/health.php) 200, `ok`, `pendingMigrations=0`, `2027_01_12_lead_schedule.sql`. Git içermeyen pakette `commit=null`, `X-Ustanomi-Release=g3-9ea07e4-d6a5bb253e1f`.
- HTTPS CSRF, talent_feed ve admin/login.html 200. Oturumsuz yönetici 401. Geçici SUPPORT ile login → TOTP → me → logout 200. Hesap kapatıldı ve oturumlar iptal edildi.
- [Profil testi](../../tests/php/test_deployment_test.php) 22/22, ortam testi 15/15, `biome check .` son turda 41 dosyada geçti. Ortam dosyası testi 14/14 geçti.
- C-AYIR · Yerel dal `codex/g3-test-sunucu`. Push ve PR yok. G4 öncesi cihazın ağ erişimi doğrulanmalı.
