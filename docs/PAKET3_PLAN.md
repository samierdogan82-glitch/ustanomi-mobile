# Paket 3 — Ödeme Sağlayıcısı Soyutlaması: Denetim ve Tamamlama Planı

Bu plan artık "sıfırdan geliştirme" değil: PaymentGateway/FakeGateway/iki
aşamalı checkout/webhook/refund/3DS kodu **zaten yazılmış** (PR #4,
commit'ler `2d23298`..`b54a69d`, `docs/ROADMAP.md:726-728`). Aşama 0, bu
kodu `CLAUDE.md` §4 para invariant'larına göre denetledi — sonuç
`docs/s0-durum.md` "Paket 3 – Aşama 0" bölümünde. Aşağıdaki aşamalar
**yalnızca o denetimde EKSİK/İHLAL çıkan maddeleri** kapatır; var olan,
sağlanan koda dokunulmaz, yeniden yazılmaz.

## Genel kurallar (değişmedi)
- Minimal diff; tek aktif görev; çalıştırılmamış test PASS yazılmaz.
- Canlı sunucuya/DB'ye dokunulmaz; migration uygulanması ayrı onaylı adım.
- Her aşama sonunda commit + test + rapor + **"Devam edeyim mi?"** onayı.
- Gizli anahtar/secret sohbete yazılmaz.

---

## Aşama 0 — Denetim (tamamlandı)
`docs/s0-durum.md`'deki tabloya bakın. Kısa özet: 2 bulgu **EKSİK/İHLAL**
(G2 kritik), 2 bulgu **sağlanıyor ama test/sağlamlaştırma eksik**, 1 bulgu
**karar gerektiriyor** (kod değişikliği değil).

---

## Aşama G2 (öncelik: kritik) — checkout.php escrow_transactions HELD satırı yazmıyor → iade her zaman başarısız
- **Bulgu:** `api/checkout.php` hiçbir dalında `escrow_transactions`'a yazmıyor
  (sadece `api/payment_webhook.php` yazıyor, o da yalnız `requiresAction=true`
  dalında tetiklenir — bugün hiç tetiklenmiyor). `api/admin/escrow.php:211-215`
  ve `api/admin/disputes.php:157-161` iade için bu tablodan
  `provider_reference` arıyor; bulamayınca `REFUND_REFERENCE_MISSING` fırlatıp
  **tüm işlem rollback olur**. Yani bugün oluşturulan her işte admin panelinden
  iade denemesi her zaman başarısız olur.
- **Değişen dosyalar:** `api/checkout.php` (FakeGateway/immediate dalında
  `escrow_transactions`'a `HELD` satırı + `$intent->providerReference` ekle).
- **Test:** `tests/php/checkout_intent_test.php`'ye statik kontrol
  (checkout.php'nin `INSERT INTO escrow_transactions` içerdiği) + varsa yeni
  pure-function test.
- **Bitti ölçütü:** admin iade kodu artık her zaman bir `provider_reference`
  bulabiliyor (statik kanıt); mevcut testler bozulmadı; 1 commit.

**Prompt:**
```
Paket 3 Aşama G2 (kritik): api/checkout.php'nin FakeGateway/immediate
dalında (requiresAction=false) escrow_transactions tablosuna provider,
provider_reference, amount_cents, status='HELD' satırı eklemediğini
doğruladım — bu yüzden admin/escrow.php ve admin/disputes.php'deki iade
REFUND_REFERENCE_MISSING ile her zaman başarısız oluyor. checkout.php'ye bu
INSERT'i ekle (provider alanı için ledger_transactions.payment_gateway
enum'u ile tutarlı bir değer kullan ya da enum'u genişlet — kısa bir not
bırak, karar gerekiyorsa sor). Test ekle. Tek commit, minimal diff, mevcut
testler bozulmasın. Bitince dur.
```

### G2 — Kararlar (onaylandı)
- `provider` alanı: **E2** — `escrow_transactions.provider` ENUM'una `'FAKE'`
  eklenir (migration, aşağıda).
- `webhook_verified`: checkout.php'nin yazdığı satırda **0** (gerçekten bir
  webhook'tan gelmedi).
- `service_request_id` UNIQUE: **ayrı migration**, G2 kod değişikliğinden
  ayrı commit, uygulaması ayrı onaya bağlı.
- Test ortamı: **A** (yerel PHP 8.2 + MySQL 8) seçildi; kurulum planı
  `docs/PHP_MYSQL_LOCAL_SETUP_PLAN.md`'de, **henüz kurulmadı**.

### G2 — Uygulama sırası (runbook)
1. **Enum migration** — `database/migrations/2026_11_30_escrow_transactions_fake_provider.sql`.
   **Önce bu, koddan önce.** Sıra bozulup kod önce yayınlanırsa: her
   checkout isteği `INSERT ... provider='FAKE'` adımında geçersiz ENUM
   değeriyle başarısız olur → `catch(Throwable)` → rollback → **istemciye
   409, checkout tamamen durur** (tek aşamalı yol başka hiçbir şey
   yapamadığı için bu, uygulamanın ödeme kabul etme yeteneğini tamamen
   keser).
2. **Kod** — `api/checkout.php` + `includes/payments/checkout_intent.php`
   (`escrow_transaction_row()`) + testler.
3. **UNIQUE migration** (opsiyonel, ayrı onay) —
   `database/migrations/2026_11_30_escrow_transactions_unique_service_request.sql`.
   Önce sıfır-çift kontrolü (`SELECT ... HAVING c > 1`) 0 dönmeli.
4. **Backfill** (opsiyonel, ayrı onay) — `scripts/backfill_escrow_transactions.sql`.
   Adım 1'den sonra, Adım 2-3'ten bağımsız sırada çalıştırılabilir (sadece
   enum'un var olmasına bağlı).

Hiçbiri bu oturumda uygulanmadı/çalıştırılmadı.

## Aşama G1 (öncelik: yüksek) — iki aşamalı dalda (requiresAction=true) idempotency eksik
- **Bulgu:** `checkout.php:170-189` (requiresAction=true) ledger'a hiç
  yazmıyor; idempotency kontrolü (`checkout.php:41-48`) yalnız
  `ledger_transactions`'a bakıyor. Bu dalda bir retry, offer zaten
  `ACCEPTED` olduğu için "teklif artık geçerli değil" hatası döner — aynı
  başarılı sonucu tekrar vermiyor. **FakeGateway bu dalı hiç çalıştırmadığı
  için bugün risksiz**, ama gerçek sağlayıcı (requiresAction=true döner
  döner) öncesi düzeltilmeli.
- **Değişen dosyalar:** `api/checkout.php` (idempotency kontrolünü
  `service_requests`/ayrı bir idempotency tablosuna da bakacak şekilde
  genişlet, ya da aynı transactionId ile tekrar isteği tanı).
- **Test:** pure-function test + statik kontrol.
- **Bitti ölçütü:** requiresAction=true dalında retry aynı `paymentUrl`/
  `jobId`'yi döndürüyor (kanıtla), mevcut davranış değişmedi, 1 commit.

**Prompt:**
```
Paket 3 Aşama G1: api/checkout.php'nin requiresAction=true dalında
idempotency'nin tam olmadığını doğruladım (ledger'a hiç yazılmıyor, retry
teklif-artık-geçersiz hatası alıyor). Bu dalı idempotent yap — aynı
idempotencyKey/transactionId ile ikinci istek, offer durumunu tekrar
değiştirmeden ilk cevabı döndürsün. FakeGateway bu dalı çalıştırmadığı için
davranış bugün değişmeyecek. Test ekle. Tek commit. Bitince dur.
```

## Aşama G4 (öncelik: orta, sağlamlaştırma) — webhook replay koruması testi
- **Bulgu:** Replay koruması dolaylı (satır kilidi `FOR UPDATE` +
  `can_transition_escrow`), klasik nonce/zaman damgası yok; bu yeterli ama
  **test edilmemiş**.
- **Değişen dosyalar:** yok (davranış zaten doğru) — yalnız test.
- **Test:** `tests/php/payment_gateway_test.php` veya yeni dosyada: aynı
  `service_request_id` için art arda iki webhook çağrısını simüle eden bir
  pure-function/saf senaryo (ör. `can_transition_escrow` ikinci çağrıda
  false döndüğünü doğrulayan test).
- **Bitti ölçütü:** test CI'da PASS, 1 commit (sadece test).

**Prompt:**
```
Paket 3 Aşama G4: api/payment_webhook.php'nin replay korumasının
(FOR UPDATE + can_transition_escrow, satır 46-56) ikinci bir webhook
çağrısını reddettiğini kanıtlayan bir test yaz. Kod değişikliği yok,
sadece test. Tek commit. Bitince dur.
```

## Aşama G3 (öncelik: düşük, opsiyonel) — FakeGateway izlenebilirliği
- **Bulgu:** `ledger_transactions.payment_gateway` ENUM('IYZICO_ESCROW',
  'PAYTR_ESCROW') — FakeGateway kullanılırken de her zaman `IYZICO_ESCROW`
  yazılıyor (`checkout.php:199`), bu yanıltıcı bir iz bırakır (gerçek para
  hareket etmediği hâlde "iyzico" görünür).
- **Karar gerekiyor:** enum'a bir test/nötr değer eklensin mi (migration),
  yoksa olduğu gibi mi kalsın (iskelet olduğu için önemsiz)? Bu kararı sen
  ver; istersen bu aşama atlanır.
- **Değişen dosyalar (yapılırsa):** migration + `database/schema.sql` +
  `checkout.php`.

## Aşama G5 (karar gerekiyor, kod değişikliği değil) — 3DS mekanizması
- **Bulgu:** `CLAUDE.md` §4 şu an bir "3DS mekanizması" kuralı
  **içermiyor** (kontrol edildi: dosyada "3DS"/"Browser"/"deep link"
  geçmiyor). Yazılmış kod `flutter_app/lib/features/payments/
  three_d_secure_screen.dart`'ta **gömülü webview** (`webview_flutter`)
  kullanıyor; Capacitor tabanlı "harici tarayıcı + deep link" bu projede
  (Flutter) zaten uygulanabilir bir seçenek değil (Capacitor Browser
  eklentisi yok).
- **Senin kararın:** gömülü webview kabul mü, yoksa `url_launcher` ile
  harici tarayıcıya çıkıp deep-link ile geri dönme tercih mi edilsin?
  Her iki durumda da bugün hiç çalışmıyor (FakeGateway `requiresAction`
  hiç `true` döndürmüyor) — acil değil, gerçek sağlayıcı seçilmeden karar
  verilmese de olur.

---

## Bölüm 3: Benim yapacaklarım — durum

> **Gizli anahtarları sohbete yazma** — sadece sunucudaki env dosyasına.

1. Sağlayıcı seçimi (iyzico/PayTR) — **yapılmadı**.
2. Hesap açma — **yapılmadı**.
3. Test (sandbox) anahtarları alma — **yapılmadı**.
4. Sunucuda env değişkenleri ekleme — **yapılmadı** (`USTANOMI_PAYMENT_PROVIDER`
   hâlâ tanımsız → kod `FakeGateway` kullanıyor, bu doğru/güvenli varsayılan).
5. Veritabanı yedeği — **henüz gerekmedi** (uygulanan migration yok).
6. Migration uygulama — **henüz gerekmedi**.
7. Canlıya alma — **henüz gerekmedi**.

Hiçbiri henüz yapılmadı; Aşama G1-G5 tamamlanıp sağlayıcı seçilmeden bu
liste değişmez.

---

## Bölüm 4: Onay noktaları
Her aşama raporu **"Devam edeyim mi?"** ile biter; cevap gelmeden sıradaki
aşamaya geçilmez. G5 kod değişikliği gerektirmiyor, sadece senin kararını
bekliyor.

---

## Bölüm 5: Risk listesi (güncellendi)

| Risk | Kontrol yöntemi | Durum |
|---|---|---|
| Çift tahsilat (idempotency) | `idempotency_key` testleri | Tek aşamalı dalda OK; iki aşamalı dalda **eksik** (G1) |
| Webhook sahteciliği | `verifyWebhookSignature` testi | OK |
| Webhook tekrar oynatma | satır kilidi + durum makinesi | OK ama test yok (G4) |
| Kuruş yuvarlama hatası | `KURUS_CONSERVATION_VIOLATION` | OK |
| İade tutarı sağlayıcıyla uyuşmuyor | `refund()` dönüşünü yazmadan karşılaştır | OK (aritmetikle) |
| **İade hiç çalışmıyor** (provider_reference yok) | `tests/php_db/t1_checkout_refund_test.php`, gerçek HTTP+DB, kırmızı→yeşil kanıtlı | **Kod yazıldı — yerelde doğrulandı. Production şeması doğrulanmadı, uygulama bekliyor.** |
| Sandbox anahtarı canlıda kullanılıyor | env etiketi + checklist | Henüz uygulanabilir değil (sağlayıcı yok) |
| 3DS sayfası kapatılırsa durum belirsiz | `retrieveStatus` ile senkronizasyon | Tasarımda var, hiç test edilmedi (gerçek sağlayıcı yok) |
| Migration canlıda yedeksiz uygulanıyor | Bölüm 3 madde 5-6 zorunlu sıra | Henüz gerekmedi |
