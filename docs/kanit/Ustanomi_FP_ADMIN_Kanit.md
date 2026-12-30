# FP-ADMIN · Dört Göz ve Muhasebe Düzeltmeleri Kanıtı · 19.12.2026

> **Dal:** `codex/finans-admin` (taban `codex/finans-para` @ `a9e2328`; `@Codex` WIP devri + `@Antigravity` tamamlama).
> **Sınır:** Yalnız yerel commit; push, PR, gerçek PayTR çağrısı ve uzak sunucu işlemi yapılmadı.

## 1. Kapatılan Maddeler
- **`FP-O5` (`activate_profile`):** `includes/finance-reviews.php` + `api/admin/finance.php` üzerinden dört gözlü etkinleştirme (`finance.payout_create` ister, farklı `finance.payout_approve` onaylar; `ACTIVE` / `PAYTR` / `BANK_FILE` yalnız bu yolla yazılır, taraf/mükerrer referans denetlenir).
- **`FP-O6` (`payout_bank_file`):** İlk indirme `first_download_by`, `first_download_at`, `last_download_by`, `download_count=1` yazar (`payout_batches`). İkinci indirmede aynı yönetici (`first_download_by` veya `last_download_by`) `403 FOUR_EYES_REQUIRED`, eksik/kısa gerekçe `422 REASON_REQUIRED`; farklı yönetici + gerekçeyle `download_count` artar ve denetim kaydına yazılır (`GET` ve CSRF'li `POST` destekli).
- **`FP-O7` (`record_settlement`, `void_settlement`):** `finance_reviews` üzerinden dört gözlü mutabakat ve iptal (eski satır `voided_by`/`voided_at` ile korunur, yeniden kayıt `uq_live_settlement` ile mümkün). `includes/settlement.php` geçici pilot KDV (`%20`) ve sağlayıcı kesinti (`140 bps`) üst sınırlarını denetler (`C01` / `FP-O12` teyidi bekleniyor).
- **`FP-O8` (`fee_change`):** `api/admin/settings.php` içinde `escrow_platform_fee_bps` için tek yönetici `set` `409 FOUR_EYES_REQUIRED` döner; `fee_change` iki ayrı `SUPER_ADMIN` ile onaylanır. İş komisyon oranları `job_fee_bps()` / `job_ledger_split()` üzerinden sözleşme kopyasından/defterden okunur.
- **`FP-O9`:** `admin_commission_report()` tam/kısmi iadeleri düşer; `ledger_close_job()` `ledger_transactions.escrow_status` alanını `IADE_EDILDI` / `USTAYA_AKTARILDI` olarak kapatır.
- **`FP-O10` (`mark_late_refunded`):** `admin_verify_late_refund()` (kilit dışı) sağlayıcı `refundStatus()` ile doğrulama yapmadan `LATE_PAID` kaydını `REFUNDED_TO_CUSTOMER` yapmaz (`409 LATE_REFUND_NOT_VERIFIED`); taraf kontrolü ve `ledger_close_job()` eklendi.
- **`FP-D3`:** `admin_dual_approvals.uq_dual_one_open` veritabanı kısıtı `2027_01_20_finans_admin.sql` ile eklendi; `api/admin/escrow.php` çakışmayı `409 APPROVAL_ALREADY_OPEN` olarak yakalar.
- **`FP-D6`:** `admin_money_keys` + `admin_bind_money_key()` aynı `Idempotency-Key` farklı yükle geldiğinde `409 IDEMPOTENCY_CONFLICT` döner.
- **`FP-D9`:** Müşteri `DISPUTED` açtığında bekleyen `ESCROW_RELEASE` talebi `REJECTED` yapılır ve `RELEASE_SUPERSEDED_BY_DISPUTE` denetim kaydı düşer.
- **`FP-D10` (`cancel_batch`):** `PENDING_APPROVAL` partiler `finance_reviews` üzerinden dört gözle iptal edilip `escrow_transactions.payout_batch_id` serbest bırakılır.
- **`FP-D11`:** [docs/FINANCE_CONTROLS.md](../FINANCE_CONTROLS.md) (bağlı kullanıcı politikası, önerilen iş/günlük tutar sınırları, `FP-O11`/`FP-O12` dış teyit kapıları).

## 2. Doğrulama Sonuçları (`MySQL 8.0.46`, `PHP 8.2`)
- **Şema sıfır kurulum vs yükseltme eşitliği (`2027_01_20_finans_admin.sql`):**
  - `BACKFILL: ['1\t2\t2', '1\tUSTAYA_AKTARILDI']` (eski `PAYOUT_BANK_FILE_EXPORTED` indirme sayısı + `FAKE-PAY-` defter bağı)
  - `COLS_MATCH= True`, `IDX_MATCH= True`, **`MIGRATION_PARITY=PASS`**.
- **Statik & Birim & Araçlar:**
  - `php -l`: **301/301 temiz**, `BOM_FAIL=0`
  - PHP birim testleri (`pdo_sqlite` + `gd` + `exif`): **93/93 PASS** (`payment_expiry_test.php` dahil)
  - Node (`tests/*.test.mjs`): **75/75 PASS** · Biome (`biome check .`): **41/41 temiz** · Gitleaks: **0 sızıntı**
- **`isolated.py` (geçici MySQL 8.0.46):**
  - `settlement`: **EXIT=0** (`130` PASS satırı — `FP-O5`, `FP-O6`, `FP-O7`, `FP-O8`, `FP-O9`, `FP-O10`, `FP-D3`, `FP-D6`, `FP-D9`, `FP-D10` dahil)
  - `payout_export`: **EXIT=0** (`32` PASS satırı — `download_count=1` dahil)
  - `payments`: **EXIT=0** (`100` PASS satırı)
  - `checkout_refund`: **EXIT=0** (`55` PASS satırı)
  - `n03_saklama`: **EXIT=0** (`39` PASS satırı)

## 3. Açık Dış Kapılar
- `FP-O11`: Banka dosyası akışının şirket hesabından mı yoksa PayTR üzerinden mi yapılacağı (PayTR `H7` + hukukçu yazılı teyidi).
- `FP-O12`: KDV `%20`, `%1` stopaj ve sağlayıcı kesinti tavanı (mali müşavir `C01` yazılı teyidi).
- Gerçek PayTR çağrısı, canlı migration ve push/PR ayrı onay bekler.
