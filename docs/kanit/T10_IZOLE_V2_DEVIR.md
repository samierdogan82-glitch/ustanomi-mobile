# Ustanomi T10 (`098–105` / `087` / `090`) İzole Devir ve Doğrulama Kaydı

- **Tarih:** 2026-12-30
- **İzole Kök:** `c:\IS_MERKEZI\02_PROJELER\_izole_ustanomi_t10_v2`
- **Dal / Taban / Kod Commit:** `iso/ust150-t10-v2` · Taban `66c5c0c1d79911f701a3503e12b8fb80b0aa6988` (`_izole_ustanomi_t10` @ `f16b498`) · Kod `4657ef06699320188eca76d95faedcb6fa101b0f`

## 1. Kapsam ve Sahiplik Sınırı
- Bu kopya yalnız izole tek-yazarlıdır; `ustanomi-wt-unified-rc1` (`218` kirli öğe), `_izole_ustanomi_t10`, `ustanomi-codex-ust150-m1`, `ustanomi-codex-ust150-m2`, `ustanomi-codex-ust150-m3`, `ustanomi-wt-ag-001` ve `ustanomi-mobile` değiştirilmemiştir.
- GPT entegrasyonu (`K3`, `M1`, `M2`, `M3`) ile T10 core (`098–105`, `087/090`, `router.dart`) arasında dosya çakışması yoktur; yalnızca `tests/e2e/isolated.py` içindeki `--scenario` listesine `t10_account_logout` seçeneği eklenmiştir (1 satır, birleştirmede M1 `report_receipt` ile trivial birleşir).

## 2. Değişen Dosyalar ve SHA-256 (`66c5c0c..4657ef0`)
| Dosya | Amaç | SHA-256 |
|---|---|---|
| `flutter_app/lib/features/jobs/settlement_preview_screens.dart` | `payment_copy_test` obsolete `havuz` metni düzeltmesi | `EB71B95B29B35072C819AAB5CDEE12BD0AD9EFB739A74271B419A4CD730566A0` |
| `flutter_app/lib/features/onboarding/onboarding.dart` | `payment_copy_test` PayTR metin hizalaması | `DFF1A3155CBDB5FC73B283AA399F51BDACC2D0E305AC140EFAA28BE6EEF7FB3E` |
| `flutter_app/lib/features/requests/offers_screen.dart` | `checkout_agreement_test` eksik yasal metin cümlelerinin geri yüklenmesi | `F7DEE6691B79124B8A3C327BC416BB2B0E582EC0A9D156683DFCC60A7B53AD41` |
| `flutter_app/test/ust150_t10_098_105_test.dart` | Dio `ApiAccountRepository`/`ApiAuthRepository` sözleşme testi + `104` HTTP hata/sahte-ID koruması | `0EAB6327D6FCB62D514373170AB8402317170228C31FD7EA0B82C7B0E1CCBE14` |
| `tests/e2e/isolated.py` | `--scenario t10_account_logout` eklenmesi | `D40B3629C03B6755FAACA21252EA7B16464259302634040F29F9CEBE94F746CB` |
| `tests/e2e/t10_account_logout_http.php` | Gerçek MySQL 8.0.46 + PHP HTTP `delete_account` ve çoklu cihaz `logout` E2E | `0B292D07806A6360F7E09038590575170C3F5C8A52DF89826CEF394FDA53A2EA` |

## 3. Komutlar, Çıkış Kodları ve Geçen/Kalan Testler
- `python -X utf8 tests/e2e/isolated.py --mysql-bin C:\Projeler\mysql-8.0.46-winx64\bin --php C:\Projeler\php-8.2\php.exe --scenario t10_account_logout`: **`RC=0`** (`ALL_T10_HTTP_E2E_PASS` — 405/401/403 CSRF/403 honeypot/403 ADMIN, 409 emanet & ödenmemiş hakediş, Device A çıkış sonrası `GET /api/me` 401 & token A 401 iken token B rotasyonunun 200 kalması, silme sonrası senkron 200 `HS-*` olmadan dönüş, tüm oturumların iptali, tekrar denemede 403/401).
- `flutter analyze --no-pub ...`: **`V2_ANALYZE_RC=0`** (0 sorun).
- `flutter test --no-pub --reporter=compact` (12 hedefli dosya): **`V2_FLUTTER_RC=0`** (`+95: All tests passed!`).
- `scripts/ci-quality-gate.ps1 -Mode QUICK`: **`V2_CI_GATE_QUICK_RC=0`**.
- `scripts/ci-quality-gate.ps1 -Mode FULL`: **`V2_CI_GATE_FULL_RC=1`** (`PHP_SYNTAX` 250/0, **`PHP_UNIT_TESTS` 95/95 PASS** (`checkout_agreement_test.php` ve `payment_copy_test.php` geçti), `FLUTTER_ANALYZE` PASS; kalan 2 başarısızlık: `FLUTTER_142_GOLDEN_API_GUARDS` `+146 -5` (`ui_catalog_test.dart` 5 light golden farkı, test/golden zayıflatılmadı) ve `ISOLATED_MYSQL_DB_AND_E2E` `[BLOCKED] ISOLATED_MYSQL_GATE_DISABLED RC=2`).
- Chrome CDP (`capture_098_105_v2.mjs`, `web_t10_v2`): **`V2_CAPTURE_RC=0`** (`GUEST_GUARD_OK`, `NAV_089_TO_098_OK`, `NAV_087_TO_099_OK`, `LOGOUT_103_ENDS_SESSION_OK`, `NAV_090_TO_098_OK`, `DELETE_104_FAIL_CLOSED_OK`, `DELETE_105_FAIL_CLOSED_OK`, `CONSOLE_ERRORS: []`).

## 4. Açık Engeller, Riskler ve Geri Dönüş
- **Açık Engeller:**
  1. `ui_catalog_test.dart` 5 light golden farkı (`#FDF8F0`/`#F7B11A` RC1 tema değişikliği kaynaklı — onaylı yeni golden gerekir).
  2. `scripts/run-isolated-mysql-gate.ps1` `exit 2` ile kilitli (`FULL` kapısını kırmızı tutar).
  3. OLS `/uploads/documents/` statik HTTP `403`, gerçek cihaz / VoiceOver / TalkBack, canlı API akışı ve KVKK/hukuk açıkları (`kLegalCompany` vb. yer tutucular, `1095/30` gün metin eklemesi, `104–105` senkron vs asenkron karar) açıktır.
- **Geri Dönüş:** Ana depo ve diğer kopyalar değişmediğinden geri almak için yalnız `_izole_ustanomi_t10_v2` dizinini devre dışı bırakmak yeterlidir; şema veya canlı veri değiştirilmedi.
