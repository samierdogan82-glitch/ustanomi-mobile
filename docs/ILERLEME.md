# İlerleme

**Özet: 8 madde açık (G1-G8), 0 kapandı. G2 yerelde doğrulandı (production uygulaması bekliyor), kritik açık: G6. Admin panelinin 12 görünümünün 10'u bu turda doğrulandı (view-kyc, view-audit hariç).**

## Kalan eksikler — tek tablo (özellik | durum | kanıt | öncelik)

| Özellik | Durum | Kanıt | Öncelik |
|---|---|---|---|
| **G6 — `database/schema.sql` MySQL 8.0.46'da yüklenmiyor** | Açık | `chk_payout_four_eyes`, `chk_dual_four_eyes` — MySQL hata 3823; production şemasıyla ilişkisi doğrulanmadı | **Kritik** (G2'nin production migration'larını bloke ediyor) |
| **G7 — Dashboard "Günlük/Haftalık Ciro" iade edilmiş işleri de sayıyor** | Açık, düzeltme onayı bekleniyor | `api/admin/dashboard.php:19-20` — `SUM(amount_cents)` sorgusu `escrow_transactions.status`'a hiç bakmıyor; yerel DB'de canlı doğrulandı: tek satır `REFUNDED_TO_CUSTOMER, amount_cents=165000` iken Günlük/Haftalık Ciro hâlâ 1.650,00 ₺ gösteriyor (bkz. `docs/ekran/01-admin-dashboard.jpg`) | **Yüksek** (finans raporu yanlış, para güvenliği değil) |
| **G8 — admin escrow tablosunda "Durum" sütunu metni kırpılıyor** | Açık, düzeltme onayı bekleniyor | `admin/admin-app.js:792` — `{ title: "Durum", field: "escrowStatus", width: 175 }`; en uzun değer `CUSTOMER_APPROVED_RELEASED` (26 karakter) 175px'e sığmıyor, `admin/vendor/tabulator_simple.min.css`'deki varsayılan `.tabulator-cell{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}` kuralı metni kesiyor; proje CSS'inde (`admin/admin.css`) bu sütun için override yok | Düşük (görsel/okunabilirlik, veri bütünlüğünü etkilemiyor) |
| Canlı sunucu `api/*.php` sunmuyor | Doğrulanan açık konu | `CLAUDE.md` "Açık konu" | **Kritik — mağaza engeli** |
| Sub-merchant gerçek kaydı | Yok | `docs/ROADMAP.md:733` | Yüksek |
| G1 — iki aşamalı checkout dalında idempotency eksik | Açık | `api/checkout.php:170-189` | Yüksek |
| G2 — checkout.php HELD satırı yazmıyordu | **Kod yazıldı — yerelde doğrulandı. Production şeması doğrulanmadı, uygulama bekliyor.** | bu rapor + `docs/s0-durum.md` + `tests/php_db/t1_checkout_refund_test.php` | Yüksek (production'a uygulanana kadar) |
| E4/E5 — iade ≤ yakalanan tutar | Sağlanıyor (aritmetik + `escrow.php:194` invariant kontrolü) — **yalnızca kod okumasıyla doğrulandı, canlı HTTP testi yok** (client'tan tutar girişi alan bir uç nokta bulunamadı) | `api/admin/escrow.php:128,133,137,194` | Orta (test eksikliği, davranış riski değil) |
| Mağaza veri güvenliği formu/izin metinleri | Kısmen | `docs/ROADMAP.md:1201` | Orta — mağaza engeli |
| G3 — FakeGateway ile ledger'da hep "IYZICO_ESCROW" | Açık | `api/checkout.php:199` | Orta, karar bekliyor |
| G4 — webhook replay test edilmemiş | Açık | `api/payment_webhook.php:46,54` | Orta |
| G5 — 3DS mekanizması kararı | Açık, karar gerekiyor | `CLAUDE.md`'de kural yok | Düşük, senin kararın |

## Paket 3 — ödeme denetim bulguları (ayrıntılı)

| Madde | Durum | Kanıt | Kalan iş |
|---|---|---|---|
| G1 — iki aşamalı dalda idempotency eksik | Açık | `api/checkout.php:170-189` | Kapsam dışı (bu turda dokunulmadı) |
| **G2 — checkout.php HELD satırı yazmıyor** | **Kod yazıldı — yerelde doğrulandı. Production şeması doğrulanmadı, uygulama bekliyor.** | bu rapor + `docs/s0-durum.md` | Production'da migration + canlı doğrulama (uygulanmadı) |
| G3 — FakeGateway ile ledger'da hep "IYZICO_ESCROW" | Açık | `api/checkout.php:199` | Karar bekliyor |
| G4 — webhook replay test edilmemiş | Açık | `api/payment_webhook.php:46,54` | Kod değişikliği yok, sadece test |
| **G6 — `database/schema.sql` MySQL 8.0.46'da yüklenmiyor** | **Açık, Öncelik: Yüksek** | `chk_payout_four_eyes`, `chk_dual_four_eyes` — MySQL hata 3823 (`ON UPDATE CASCADE`'li sütun CHECK'te kullanılamıyor). **Production şemasıyla ilişkisi doğrulanmadı** — production'da bu kısıtların hiç uygulanmamış/farklı olma ihtimali var, senin vereceğin bilgiye kadar varsayım yok. | Düzeltme kararı (CHECK'i kaldır / FK aksiyonunu değiştir) sana ait; G2'nin migration'ları **production şeması doğrulanmadan uygulanmamalı** |
| G5 — 3DS mekanizması kararı | Açık, karar gerekiyor | `CLAUDE.md`'de kural yok | Senin kararın |
| G7 — Dashboard ciro iade edilmiş işleri sayıyor | Açık, düzeltme onayı bekleniyor | `api/admin/dashboard.php:19-20` | Düzeltme: `WHERE status != 'REFUNDED_TO_CUSTOMER'` (veya `status NOT IN (...)`) eklemek — onay bekliyor |
| G8 — escrow tablosu "Durum" sütunu kırpılıyor | Açık, düzeltme onayı bekleniyor | `admin/admin-app.js:792` | Düzeltme: sütun genişliğini artırmak (ör. 220-240px) veya `formatter`/tooltip eklemek — onay bekliyor |

## Tüm Flutter ekranları (23 adet, `lib/features/*/`)

| Ekran | Durum | Kanıt |
|---|---|---|
| `auth/otp_login_screen.dart` | Çalışıyor | `test/otp_login_screen_test.dart`, `test/auth_test.dart` |
| `auth/suspended_screen.dart` | Çalışıyor | `test/suspension_test.dart` |
| `explore/explore_screen.dart` | Çalışıyor | `test/explore_test.dart` |
| `feed/feed_screen.dart` | Çalışıyor | `test/feed_test.dart`, `test/feed_page_test.dart` |
| `jobs/jobs_screen.dart` | Çalışıyor | `test/jobs_test.dart`, `test/pro_mode_test.dart` |
| `jobs/dispute_screen.dart` | Çalışıyor | `test/dispute_test.dart` |
| `legal/legal_screen.dart` | Çalışıyor | `test/legal_test.dart` |
| `messages/chat_screen.dart` | Çalışıyor | `test/messaging_test.dart`, `test/deleted_user_chat_test.dart` |
| `messages/inbox_screen.dart` | Çalışıyor | `test/messaging_test.dart` |
| `messages/notifications_screen.dart` | Çalışıyor | `test/notification_links_test.dart` |
| `payments/three_d_secure_screen.dart` | **Yazıldı, hiç tetiklenmiyor** (FakeGateway `requiresAction` hep false) | `test/payment_return_test.dart` (yalnız statik+saf fonksiyon; widget render testi yok — platform kaydı gerekir) |
| `pro_onboarding/become_pro_screen.dart` | Çalışıyor | `test/become_pro_test.dart` |
| `pro_onboarding/payout_profile_screen.dart` | Çalışıyor | `test/payout_profile_test.dart` |
| `profile/profile_screen.dart` | Çalışıyor | `test/profile_test.dart`, `test/own_posts_test.dart` |
| `profile/profile_edit_screen.dart` | Çalışıyor | `test/profile_edit_test.dart` |
| `requests/offers_screen.dart` | Çalışıyor (tek aşamalı); iki aşamalı dal hiç çalışmıyor | `test/offers_test.dart` |
| `requests/pro_offer_screen.dart` | Çalışıyor | `test/pro_mode_test.dart` |
| `requests/request_form_screen.dart` | Çalışıyor | `test/requests_test.dart`, `test/lead_lifecycle_test.dart` |
| `requests/requests_screen.dart` | Çalışıyor | `test/requests_test.dart` |
| `social/blocked_users_screen.dart` | Çalışıyor | `test/block_test.dart` |
| `social/pro_profile_screen.dart` | Çalışıyor | `test/social_test.dart`, `test/direct_hire_test.dart` |
| `stories/story_upload_screen.dart` | Çalışıyor | `test/stories_test.dart` |
| `stories/story_viewer_screen.dart` | Çalışıyor | `test/stories_test.dart` |
| `upload/upload_screen.dart` | Çalışıyor | `test/upload_test.dart`, `test/poster_test.dart` |

"Çalışıyor" burada **widget testi geçiyor** anlamındadır (demo/FakeGateway/FakeSender ile); gerçek sunucu/gerçek sağlayıcıyla uçtan uca doğrulanmadı (`docs/CLAUDE.md` "Açık konu": canlı sunucu bu depodaki `api/*.php` yollarını sunmuyor).

## Admin panel görünümleri (12 adet, `admin/index.html` `view-*`)

Adım 4'te (bu turda), yerel PHP+MySQL ortamında, gerçek SUPER_ADMIN oturumu ile (TOTP), `admin/admin-live-data.js:180-284`'teki `LIVE_SOURCES` haritasına göre her görünüm kendi `api/admin/*.php` uç noktasından canlı veri çekerken ekran görüntüsü alınarak incelendi. Daha önce "Doğrulanmadı" olan 8 görünüm bu turda doğrulandı.

| Görünüm | Durum | Kanıt |
|---|---|---|
| `view-dashboard` | **Çalışıyor** | `api/admin/dashboard.php`, `docs/ekran/01-admin-dashboard.jpg` (gerçek T1 cirosu: 1.650,00 ₺) |
| `view-users` | **Çalışıyor** | `api/admin/users.php`, `docs/ekran/02-admin-users.jpg` (T1 testinin müşteri+usta kayıtları görünüyor) |
| `view-kyc` | Kısmen (backend var) | `api/admin/kyc.php` |
| `view-escrow` | **Çalışıyor** — iade aksiyonu G2 ile düzeltildi, bu turda HELD satırları ve bekleyen çift-imza onayı canlı gösterildi | `api/admin/escrow.php`, `docs/ekran/09-admin-escrow-held-and-pending-refund.jpg` |
| `view-disputes` | **Çalışıyor** | `api/admin/disputes.php:29-52`, `docs/ekran/10-admin-disputes.jpg` (doğrudan test DB fixture'ı — bkz. not) |
| `view-tenders` | **Çalışıyor** (veri yok, boş liste doğru render ediliyor) | `api/admin/tenders.php`, `docs/ekran/03-admin-tenders.jpg` |
| `view-live` | **Çalışıyor** (veri yok, boş liste doğru render ediliyor; ROADMAP'te ayrı olarak "yayın özelliği yok" notu var) | `api/admin/live.php`, `docs/ekran/04-admin-live.jpg`, `docs/ROADMAP.md` canlı yayın maddesi |
| `view-moderation` | **Çalışıyor** (veri yok) | `api/admin/moderation.php`, `docs/ekran/05-admin-moderation.jpg` |
| `view-finance` | **Çalışıyor** (veri yok — T1'in işi zaten iade edildiği için hak ediş listesinde yok) | `api/admin/finance.php`, `docs/ekran/06-admin-finance.jpg` |
| `view-settings` | **Çalışıyor** | `api/admin/settings.php`, `docs/ekran/07-admin-settings.jpg` (gerçek komisyon oranları + 18 hediye kataloğu) |
| `view-audit` | Kısmen (backend var) | `includes/admin-security.php` audit log |
| `view-admins` | **Çalışıyor** | `api/admin/admins.php`, `docs/ekran/08-admin-admins.jpg` |

**Not (view-disputes):** Ekran görüntüsündeki uyuşmazlık kaydı, gerçek two-stage `transition_escrow` akışıyla (müşteri/usta oturumu) değil, doğrudan yerel test DB'sine yazılan bir fixture ile üretildi (`service_requests.escrow_status='DISPUTED'` + `dispute_cases`) — sadece görünürlük/ekran kanıtı için, G2 davranış testi değil. Gerçek akış `api/escrow_jobs.php:222-310`'da (`transition_escrow`, `WORK_IN_PROGRESS`→`DISPUTED`) tanımlı ama bu turda HTTP üzerinden tetiklenmedi.
**Not (`view-kyc`, `view-audit`):** Bu iki görünüm bu turda da incelenmedi (kapsam dışı bırakıldı); backend dosyaları var ama ekran görüntüsü alınmadı.

## Mağaza gönderimine engel olan kalemler (ROADMAP.md'den, bu turda doğrulanan+zaten bilinenler)

| Özellik | Durum | Kanıt | Öncelik |
|---|---|---|---|
| Admin iade → gerçek işlev | G2 ile düzeltiliyor ama gerçek sağlayıcı yok | bu rapor | Mağaza öncesi şart değil, ciro için şart |
| Sub-merchant gerçek kaydı | Yok | `docs/ROADMAP.md:733` | Yüksek |
| Mağaza veri güvenliği formu/izin metinleri | Kısmen | `docs/ROADMAP.md:1201` | **Mağaza engeli** |
| Canlı sunucu `api/*.php` sunmuyor | Doğrulanan açık konu | `CLAUDE.md` "Açık konu" | **Mağaza engeli (en kritik)** |

Tam liste (300+ madde) `docs/ROADMAP.md`'de; burada yalnızca bu denetimle kesişen/en kritik kalemler var.

## Arayüz / ekran görüntüsü

**Bu turda da alınmadı** — G2 tamamen sunucu tarafında (PHP), Flutter arayüzünde fark yok; admin panelinin `view-escrow`/`view-disputes` ekranları da arka plandaki PHP cevabı değiştiği için görsel olarak değişmiyor (hata mesajı aynı yerde kalır, sadece artık oluşmaz).

Kendi bilgisayarında görmek istersen:
1. **Flutter (demo mod, backend gerekmez):**
   ```powershell
   cd flutter_app
   # CLAUDE.md "Ortam" bloğundaki export'ları çalıştır
   flutter run -d windows
   ```
   Talepler → bir teklif seç → "Teklifi kabul et" → şu an tek aşamalı (FakeGateway) akış çalışır, 3DS ekranı hiç açılmaz (beklenen).
2. **Admin panel:** `admin/index.html` statik bir SPA; bir API sunucusuna (bu depodaki PHP, canlıda yok) bağlı çalışıyor — sunucu olmadan sadece boş kabuk görünür, veri gelmez. Yerel bir PHP+MySQL kurulursa (Adım 4a'daki kurulum planı) `php -S localhost:8080` ile `api/` ve `admin/` aynı anda servis edilip tarayıcıda açılabilir.
