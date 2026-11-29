# G2 — Production Uygulama Kontrol Listesi

**Bu belge sadece bir kontrol listesidir. Hiçbir adımı bu oturumda çalıştırılmadı/uygulanmadı.**
Kapsam: `api/checkout.php` + `includes/payments/checkout_intent.php` (HELD satırı yazımı) ve
iki migration dosyası (`database/migrations/2026_11_30_escrow_transactions_fake_provider.sql`,
`database/migrations/2026_11_30_escrow_transactions_unique_service_request.sql`).

## 0) Önkoşul — production şeması doğrulanmadan HİÇBİR ADIM atılmaz

`docs/ILERLEME.md` G6: bu kod tabanındaki `database/schema.sql`, gerçek MySQL 8.0.46'ya
olduğu gibi yüklenemiyor (hata 3823, `chk_payout_four_eyes` / `chk_dual_four_eyes`).
Bunun production'daki gerçek şemayla ilişkisi **doğrulanmadı**. Aşağıdakiler production'da
çalıştırılıp, sonuçları bu oturuma (veya karar vericiye) verilmeden migration'lara geçilmez:

```sql
SELECT VERSION();
SELECT @@sql_mode;
SHOW CREATE TABLE escrow_transactions\G
SELECT CONSTRAINT_NAME, CHECK_CLAUSE
  FROM information_schema.CHECK_CONSTRAINTS
  WHERE CONSTRAINT_SCHEMA = DATABASE();
```

**Karşılaştırma adımları (sonuçlar gelince):**
1. `SHOW CREATE TABLE escrow_transactions` çıktısındaki `provider` ENUM listesini
   `database/schema.sql`'deki ile satır satır karşılaştır — `'FAKE'` zaten var mı, yoksa
   migration'ın ekleyeceği değer mi net olsun.
2. `CHECK_CONSTRAINTS` sonucunda `chk_payout_four_eyes` / `chk_dual_four_eyes` production'da
   var mı yok mu bak. Varsa, bu oturumdaki MySQL 8.0.46 hatası (3823) production'da da
   oluşur mu (aynı MySQL sürümü/sql_mode) yoksa production bu kısıtları hiç işletmiyor mu
   (örn. farklı bir motor/sürüm) — bunu netleştirmeden "G6 production'ı etkilemiyor"
   sonucuna varılmaz.
3. `@@sql_mode`'da `STRICT_TRANS_TABLES` var mı — yoksa, bu oturumda E9 ile gösterilen
   "enum migration uygulanmadan INSERT reddedilir" garantisi production'da geçerli
   OLMAYABİLİR (sessiz veri kırpma riski) — bu durumda enum migration'ı daha da acil hale
   gelir.

## 1) Yedek
- Production'da `escrow_transactions`, `service_requests`, `ledger_transactions`
  tablolarının tam yedeği (mysqldump veya sağlayıcının snapshot aracı).
- Yedek dosyasının bütünlüğü (checksum) ve geri yüklenebilirliği ayrı bir ortamda
  test edilmeden production değişikliğine geçilmez.

## 2) Enum migration
- `database/migrations/2026_11_30_escrow_transactions_fake_provider.sql`
  (`provider` ENUM'una `'FAKE'` ekler) — **yalnızca** adım 0'daki karşılaştırma
  `'FAKE'` değerinin eksik olduğunu doğrularsa çalıştırılır.
- Çalıştırmadan önce: `SELECT COUNT(*) FROM escrow_transactions WHERE provider NOT IN
  ('PAYTR','IYZICO')` — beklenen sonuç 0 (henüz FAKE kullanılmadığı için).

## 3) Kod yayını
- `api/checkout.php` + `includes/payments/checkout_intent.php` değişikliği (G2 fix)
  yalnızca adım 2 tamamlandıktan SONRA yayına alınır (önce kod gidip migration
  gitmezse, checkout `provider='FAKE'` yazmaya çalışıp production'da 1265 hatası
  verir — bu oturumda E9 ile canlı gösterilen tam olarak bu senaryo).
- Yayın sırası: migration → kod. Asla tersi değil.

## 4) Uçtan uca elle test (production'da, gerçek para hareketi OLMADAN mümkünse bir
   test/sandbox hesapla, değilse en küçük tutarla ve geri alınabilir şekilde)
- [ ] Bir test/pilot checkout işlemi başlat, `escrow_transactions` tablosunda tek bir
      HELD satırı oluştuğunu doğrula (bu oturumdaki T1 testiyle birebir aynı sorgu:
      `SELECT * FROM escrow_transactions WHERE service_request_id = :id`).
- [ ] Aynı isteği idempotency key'i değiştirmeden tekrar gönder, hâlâ tek satır
      olduğunu doğrula (E1).
- [ ] Admin panelinden (gerçek iki farklı admin hesabıyla, four-eyes) bu işlemi iade
      et, `refund_reference` dolduğunu ve durumun `REFUNDED_TO_CUSTOMER` olduğunu
      doğrula.
- [ ] Yukarıdaki pilot işlemi temizle / muhasebeyle mutabakat sağla.

## 5) UNIQUE kısıtı — önce çift kontrolü, sonra UNIQUE
- Önce (migration'dan ÖNCE) sıfır-mükerrer kontrolü:
  ```sql
  SELECT service_request_id, COUNT(*) c
    FROM escrow_transactions
    GROUP BY service_request_id
    HAVING c > 1;
  ```
  Sonuç boş değilse **UNIQUE migration'ı çalıştırılmaz**, önce mükerrer kayıtlar
  elle incelenir (hangisi doğru HELD/RELEASED/REFUNDED satırı, hangisi hatalı).
- Sonuç boşsa: `database/migrations/2026_11_30_escrow_transactions_unique_service_request.sql`
  çalıştırılır.

## 6) Sahipsiz kayıt sayımı, sonra backfill
- Önce sayım (yalnızca SELECT, `scripts/backfill_escrow_transactions.sql`'in dry-run
  bölümü):
  ```sql
  SELECT sr.id, sr.escrow_status, sr.agreed_amount_cents
    FROM service_requests sr
    LEFT JOIN escrow_transactions et ON et.service_request_id = sr.id
    WHERE et.id IS NULL
      AND sr.escrow_status IN ('FUNDS_HELD_IN_POOL','WORK_IN_PROGRESS','DISPUTED',
                                'CUSTOMER_APPROVED_RELEASED','REFUNDED_TO_CUSTOMER');
  ```
- Sayı ve örnek satırlar sana gösterilip onay alınmadan `scripts/backfill_escrow_transactions.sql`'in
  yorum satırındaki gerçek INSERT çalıştırılmaz.

## 7) Geri alma planı (her adım için)
| Adım | Geri alma |
|---|---|
| 1) Yedek | Zaten geri alma aracı — bir şey bozulursa buraya dönülür |
| 2) Enum migration | `ALTER TABLE escrow_transactions MODIFY provider ENUM('PAYTR','IYZICO') NOT NULL` — **yalnızca** adım 3-6 hiç başlamadıysa güvenli; checkout kodu zaten `'FAKE'` yazmaya başladıysa önce adım 3'ü geri al |
| 3) Kod yayını | Önceki kod sürümüne rollback (deploy aracının geri alma mekanizması) — enum migration'ı geri almadan önce MUTLAKA bu adım geri alınır |
| 4) Elle test | Test işlemini admin panelinden iade et / muhasebeyle mutabakat |
| 5) UNIQUE migration | `ALTER TABLE escrow_transactions DROP INDEX uq_escrow_tx_service_request` |
| 6) Backfill | Backfill INSERT'in eklediği satırları `service_request_id IN (...)` ile hedefli DELETE (backfill script'inin inserted ID'lerini loglaması şart) |

## 8) Sıra bozulursa ne olur
- **Migration'sız kod** (3 → 2 sırası tersine çevrilirse): checkout `provider='FAKE'`
  yazmaya çalışır, production'da `sql_mode` strict ise 1265 hatası ile **tüm
  checkout'lar başarısız olur** (bu oturumda E9 ile tam olarak bu gösterildi);
  strict değilse veri sessizce kırpılabilir (en kötü durum). Acil rollback: adım 3'ü
  geri al.
- **UNIQUE'siz backfill** (6 → 5 sırası tersine çevrilirse): backfill'in kendisi
  mükerrer satır eklemez (script zaten `LEFT JOIN ... WHERE et.id IS NULL` ile
  sahipsiz olanları hedefler) ama UNIQUE kısıtı olmadan gelecekteki bir hata
  (ör. çift tetiklenen bir webhook) ikinci bir satır yazabilir — UNIQUE'i
  mümkün olduğunca erken uygulamak risk azaltır.
- **Önkoşul atlanırsa** (0 hiç yapılmadan 2'ye geçilirse): G6'nın production'ı
  etkileyip etkilemediği bilinmez; en kötü ihtimalle migration production'da da
  hata 3823 ile başarısız olur (zararsız, migration hiç uygulanmamış olur) **ama**
  en kötü ihtimalde değilse (production şeması farklıysa) öngörülemeyen bir hataya
  yol açabilir — bu yüzden 0. adım atlanamaz.
