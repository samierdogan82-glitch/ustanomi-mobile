# Ustanomi T10 (`098–105` / `087` / `090`) İzole V3 Devir ve Doğrulama Kaydı

- **Tarih:** 2026-12-30
- **İzole Kök:** `c:\IS_MERKEZI\02_PROJELER\_izole_ustanomi_t10_v3`
- **Dal / Taban:** `iso/ust150-t10-v3` · Taban `201271ff0b4c51ade995bf91c34ef71c30c02c96` (`_izole_ustanomi_t10_v2` temiz git kopyası)

## 1. Kapsam ve Sahiplik Sınırı
- Bu kopya yalnız izole tek-yazarlıdır; `_izole_ustanomi_t10_v2` (`201271f`), `ustanomi-wt-unified-rc1` (`218` kirli öğe + pending/açık belgeler), `_izole_ustanomi_t10` (`f16b498`), `ustanomi-codex-ust150-m1`, `m2`, `m3`, `m4` (`f16b498`, `codex/ust150-m4-prova`), `ustanomi-wt-ag-001` ve `ustanomi-mobile` değiştirilmemiştir.
- GPT M4 devri (`ustanomi-codex-ust150-m4`): Taban `f16b498`, `01-k3-m1-m2-m3.patch` (`00948D485DF123688C64E4869CA93DC721192F72143F05599474A9F03731DA1E`, ağaç `aea536f72d51e7075d3f724ce7c3b763e52b4035`), `02-m4.patch` (`3DEA9BB2BFB7078AE122EBBDC8BB10B2918CD18175F779526C4025C9E6C6C79D`, ağaç `796ac43f87ff46ca7936be5aeabd5642a6351253`). Tek kesişen dosya `tests/e2e/isolated.py`: V3'te `t10_account_logout` (`D40B3629C03B6755FAACA21252EA7B16464259302634040F29F9CEBE94F746CB`), M4/M1'de `report_receipt` (`B68B930E95B4BBEC8BAA07B7E6BB51D88206FD2E1B88869429F23CBBCADBC057`, satır 277 `--scenario choices`); M4 OTP/PHP ve `isolated.py` çakışması burada değiştirilmedi.

## 2. V3 Değişen Dosyalar ve SHA-256 (`201271f..HEAD`)
| Dosya | Amaç | SHA-256 |
|---|---|---|
| `flutter_app/lib/features/profile/settings_preview_screens.dart` | `099/100/105` doğrudan rotada Home (`🏠`) yerine `← Geri` (`kSettingsPreviewPath` / `/login` fallback); `103/104` backdrop'ta `Dolap montajı` satırı hizası; `parseDeleteRequestReceipt105` katı ayrıştırıcısı; `104` `try/finally` hata kurtarma ve `103/104` çift-tıklama engeli | `0232E44CEAFE64C7BCCAEB327F09D9D0C19C600FBAEAFDCADD322FAB4DD1B81A` |
| `flutter_app/test/ust150_t10_098_105_test.dart` | `parseDeleteRequestReceipt105` olumsuz durumları (HTML/hata/boş kod/senkron 200), `ApiAccountRepository` `403/429/503-HTML` oturum koruma, `103/104` çift-tıklama + `ApiException` sıfırlama, `099/100/105` geri ok ve `/suspended` yönlendirme testleri | `7D006C51E620D4A867F5E7ED793F7D32E554BCFCFB168025E60FF328F07B4C62` |

## 3. Komutlar, Çıkış Kodları ve Son Test Sonuçları
- `php tests/php/settings_098_105_contract_test.php`: **`V3_PHP_CONTRACT_RC=0`** (`ALL PASS` — 18 kontrol).
- `flutter analyze --no-pub`: **`V3_ANALYZE_RC=0`** (`No issues found!`).
- `flutter test --no-pub --reporter=compact` (16 hedefli dosya): **`V3_FLUTTER_RC=0`** (`+126: All tests passed!`).
- `python -X utf8 tests/e2e/isolated.py --mysql-bin C:\Projeler\mysql-8.0.46-winx64\bin --php C:\Projeler\php-8.2\php.exe --scenario t10_account_logout`: **`V3_E2E_T10_RC=0`** (`ALL_T10_HTTP_E2E_PASS` — 23 HTTP/MySQL kontrolü).
- `scripts/ci-quality-gate.ps1 -Mode QUICK`: **`V3_CI_GATE_QUICK_RC=0`** (`FAIL=0 | MANDATORY_NON_PASS=0`).
- `scripts/ci-quality-gate.ps1 -Mode FULL`: **`V3_CI_GATE_FULL_RC=1`** (`PHP_SYNTAX` 250/0 PASS, **`PHP_UNIT_TESTS` 95/95 PASS**, `FEATURE_FLAGS_AND_ESCROW_LOCK` PASS, `SECRET_AND_BOM_SCAN` PASS, `MIGRATION_CONSISTENCY_STATIC` 82 PASS, `KONYA_PILOT_AND_81_IL_SOCIAL` PASS, `FLUTTER_ANALYZE` PASS; 2 açık başarısızlık: `FLUTTER_142_GOLDEN_API_GUARDS` `+146 -5` (`ui_catalog_test.dart` 5 açık-tema golden farkı, test/golden zayıflatılmadı) ve `ISOLATED_MYSQL_DB_AND_E2E` `[BLOCKED] ISOLATED_MYSQL_GATE_DISABLED RC=2`).
- Chrome CDP (`capture_098_105_v3.mjs`, `--profile --dart-define=USTANOMI_LOCAL_SAMPLE_MEDIA=true`): **`V3_CAPTURE_RC=0`** (`GUEST_GUARD_OK`, `NAV_089_TO_098_OK`, `NAV_087_TO_099_OK`, `LOGOUT_103_ENDS_SESSION_OK`, `NAV_090_TO_098_OK`, `DELETE_104_FAIL_CLOSED_OK`, `DELETE_105_FAIL_CLOSED_OK`, `BACK_105_TO_098_OK`, `CONSOLE_ERRORS: []`).

## 4. Açık Engeller, Kararlar ve Geri Dönüş
- **Kapı Kök Nedenleri:** `FULL` gate içindeki `ui_catalog_test.dart` 5 light golden (RC1 tema paletine göre onaylı yenileme bekliyor); `run-isolated-mysql-gate.ps1` `exit 2` (`ISOLATED_MYSQL_GATE_DISABLED`); canlı Özkula/OLS `uploads/documents/` doğrudan HTTP `403` statik doğrulaması `php -S` / `dev-router.php` ile kanıtlanamaz.
- **Açık Kararlar:** KVKK yer tutucuları (`legal_texts.dart`), `1095/30` gün yasal saklama metni ve `104–105` eşzamanlı (`api/delete_account.php` `200`, `requestCode` yok) vs asenkron (`requestCode` ile talep kuyruğu) kararı varsayılmadı; ürün/hukuk onayı bekliyor.
- **Geri Dönüş:** Diğer tüm çalışma ağaçları korunmuştur; V3 çalışmasını geri almak için yalnız `_izole_ustanomi_t10_v3` dizinini devre dışı bırakmak yeterlidir.
