# S0 — Durum Denetimleri

## Paket 3 – Aşama 0: Ödeme kodu denetimi (CLAUDE.md §4 para invariant'ları)

Denetlenen: `api/checkout.php`, `api/payment_webhook.php`,
`api/admin/escrow.php`, `api/admin/disputes.php`,
`includes/payments/*.php`, `includes/pdo-security-bootstrap.php`,
`database/schema.sql` — PR #4 / `feat/p0-core`, commit `b9a52cb`'e kadar.

| # | İnvariant | Durum | Kanıt (dosya:satır) | Not |
|---|---|---|---|---|
| 1 | Tutar sunucuda hesaplanır | **SAĞLANIYOR** | `api/checkout.php:84-99` — `$totalKurus = (int)$offer['price_kurus']` DB'den `FOR UPDATE` ile okunan `pro_offers.price_kurus`'tan; istemciden tutar hiç okunmuyor | — |
| 2 | Her ödemede idempotency key | **KISMEN** | `api/checkout.php:22,41-60` — `idempotencyKey` ile `ledger_transactions` sorgusu, tek aşamalı (varsayılan) dalda tam çalışıyor | İki aşamalı dalda (`:170-189`) eksik, bkz. aşağı |
| 3 | İmzalı webhook + tekrar reddi | **SAĞLANIYOR (dolaylı)** | `api/payment_webhook.php:11-20` imza (`PaymentGateway::verifyWebhookSignature`); `:46,54` `FOR UPDATE` + `can_transition_escrow()` ikinci çağrıyı reddediyor | Klasik nonce/zaman damgası yok; test yok |
| 4 | Durum makinesi, geri dönüş yok | **SAĞLANIYOR** | `includes/pdo-security-bootstrap.php:308-318` `can_transition_escrow()`; `checkout.php`, `payment_webhook.php`, `admin/escrow.php:198`, `admin/disputes.php:128` hepsi bunu çağırıyor | Paket 1'den beri var, dokunulmadı |
| 5 | İade ≤ yakalanan tutar | **SAĞLANIYOR (aritmetikle)** | `api/admin/escrow.php:128-137` (`$refund` = `$total` ya da `0`, `$total = agreed_amount_cents`); `api/admin/disputes.php` (`$refund = $total - $proGross` veya `$total`) — her ikisi de `$total`'ı aşamaz | Doğrudan "refund ≤ captured" iddiasını tek başına test eden bir test yok (`KURUS_CONSERVATION_VIOLATION` dolaylı kanıtlıyor) |
| 6 | Ledger yalnız INSERT | **SAĞLANIYOR** | Repo genelinde `grep -n "UPDATE ledger_transactions\|INSERT INTO ledger_transactions"` → tek sonuç: `api/checkout.php:193` (INSERT); hiçbir UPDATE/DELETE yok | — |
| 7 | Para alt üye işyeri (sub-merchant) modeli | **TEST YOK / UYGULANAMAZ** | `database/schema.sql:98` `sub_merchants` tablosu var ama gerçek sağlayıcı kaydı yok; `checkout.php:21` `subMerchantId` sadece passthrough; `ledger_transactions.payment_gateway` (`schema.sql:179`) `ENUM('IYZICO_ESCROW','PAYTR_ESCROW')` — FakeGateway kullanılırken de her zaman `IYZICO_ESCROW` yazılıyor (`checkout.php:199`) | Gerçek para hiç hareket etmediği için kural şu an ihlal edilemez; enum'un "FakeGateway" izini tutmaması ayrı, küçük bir bulgu (Aşama G3) |
| 8 | 3DS mekanizması | **BİLGİ / KARAR GEREKİYOR** | `grep -n "3DS\|Browser\|deep link" CLAUDE.md` → **0 sonuç**, bu kural şu an `CLAUDE.md` §4'te yok. Yazılan kod `flutter_app/lib/features/payments/three_d_secure_screen.dart` — gömülü webview (`webview_flutter`), harici tarayıcı/deep-link değil | Flutter'da Capacitor Browser eşdeğeri yok; hangisi istendiği senin kararın (Aşama G5) |

### Kritik ek bulgu (G2): iade her zaman başarısız

`api/checkout.php` **hiçbir dalında** `escrow_transactions` tablosuna
yazmıyor (yalnız `api/payment_webhook.php:58-61` yazıyor, o da sadece
`requiresAction=true` dalında tetiklenir — bugün FakeGateway bu dalı hiç
çalıştırmıyor). `api/admin/escrow.php:211-215` ve
`api/admin/disputes.php:157-161` iade sırasında bu tablodan
`provider_reference` arıyor; satır bulunamazsa
`RuntimeException('REFUND_REFERENCE_MISSING')` fırlatılıp **işlem tamamen
geri alınır**.

**Sonuç: bugünkü (tek ulaşılabilir) checkout akışıyla oluşturulan hiçbir iş
için admin panelinden iade yapılamaz.** Bu, Paket 3'ün kendi hedefiyle
(`docs/ROADMAP.md:728`, iade) doğrudan çelişiyor — en yüksek öncelikli
eksik (plan: `docs/PAKET3_PLAN.md` Aşama G2).

**Durum: Kod yazıldı — yerelde doğrulandı. Production şeması doğrulanmadı,
uygulama bekliyor.** Düzeltme `api/checkout.php` +
`includes/payments/checkout_intent.php` (`escrow_transaction_row()`) ile
yazıldı. Yerel PHP 8.2.36 + MySQL 8.0.46 ortamında gerçek HTTP istekleriyle
(`tests/php_db/t1_checkout_refund_test.php`) doğrulandı: checkout → tek
HELD satırı → iki farklı admin ile (four-eyes) gerçek iade → `refund_reference`
dolu — hepsi PASS. Aynı test, G2 öncesi koda (git worktree, commit
`b54a69d`) karşı çalıştırıldığında beklenen şekilde KIRMIZI çıktı (HELD
satırı yok, iade başarısız). Enum migration'ı uygulanmadan koşulursa
("1265 Data truncated") gerçekten kırıldığı da canlı olarak gösterildi.
**Production'a hiç uygulanmadı** — `database/schema.sql`'in production'la
ilişkisi doğrulanmayan G6 bulgusu nedeniyle migration'lar production'da
uygulanmadan önce production şeması doğrulanmalı.

### Özet
- 4 madde tam sağlanıyor (1, 4, 5, 6 — aritmetik/mimari olarak).
- 2 madde dolaylı sağlanıyor ama test eksik (3, 2'nin bir kısmı).
- 1 madde test yok/henüz uygulanamaz (7, küçük bulgu G3 hariç).
- 1 madde CLAUDE.md'de hiç yok, kod farklı bir seçim yapmış — karar gerekiyor (8/G5).
- **1 kritik eksik: iade akışı kırık (G2)** — ayrı, en öncelikli madde.
