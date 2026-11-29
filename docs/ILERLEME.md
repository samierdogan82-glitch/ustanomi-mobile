# İlerleme

**Özet: 6 madde açık (G1-G6), 0 kapandı. G2 yerelde doğrulandı (production uygulaması bekliyor), kritik açık: G6.**

## Paket 3 — ödeme denetim bulguları

| Madde | Durum | Kanıt | Kalan iş |
|---|---|---|---|
| G1 — iki aşamalı dalda idempotency eksik | Açık | `api/checkout.php:170-189` | Kapsam dışı (bu turda dokunulmadı) |
| **G2 — checkout.php HELD satırı yazmıyor** | **Kod yazıldı — yerelde doğrulandı. Production şeması doğrulanmadı, uygulama bekliyor.** | bu rapor + `docs/s0-durum.md` | Production'da migration + canlı doğrulama (uygulanmadı) |
| G3 — FakeGateway ile ledger'da hep "IYZICO_ESCROW" | Açık | `api/checkout.php:199` | Karar bekliyor |
| G4 — webhook replay test edilmemiş | Açık | `api/payment_webhook.php:46,54` | Kod değişikliği yok, sadece test |
| **G6 — `database/schema.sql` MySQL 8.0.46'da yüklenmiyor** | **Açık, Öncelik: Yüksek** | `chk_payout_four_eyes`, `chk_dual_four_eyes` — MySQL hata 3823 (`ON UPDATE CASCADE`'li sütun CHECK'te kullanılamıyor). **Production şemasıyla ilişkisi doğrulanmadı** — production'da bu kısıtların hiç uygulanmamış/farklı olma ihtimali var, senin vereceğin bilgiye kadar varsayım yok. | Düzeltme kararı (CHECK'i kaldır / FK aksiyonunu değiştir) sana ait; G2'nin migration'ları **production şeması doğrulanmadan uygulanmamalı** |
| G5 — 3DS mekanizması kararı | Açık, karar gerekiyor | `CLAUDE.md`'de kural yok | Senin kararın |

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

| Görünüm | Durum | Kanıt |
|---|---|---|
| `view-dashboard` | Doğrulanmadı (bu turda incelenmedi) | — |
| `view-users` | Doğrulanmadı | — |
| `view-kyc` | Kısmen (backend var) | `api/admin/kyc.php` |
| `view-escrow` | **Kısmen — iade aksiyonu bu denetimde kırık bulundu (G2)** | `api/admin/escrow.php:211-215`, `docs/s0-durum.md` |
| `view-disputes` | **Kısmen — aynı G2 kırığı** | `api/admin/disputes.php:157-161` |
| `view-tenders` | Doğrulanmadı | — |
| `view-live` | Doğrulanmadı (ROADMAP'te "yok" olarak geçiyor) | `docs/ROADMAP.md` canlı yayın maddesi |
| `view-moderation` | Doğrulanmadı | — |
| `view-finance` | Doğrulanmadı | — |
| `view-settings` | Doğrulanmadı | — |
| `view-audit` | Kısmen (backend var) | `includes/admin-security.php` audit log |
| `view-admins` | Doğrulanmadı | — |

**Not:** Admin panel görünümlerinin çoğu bu G2 denetiminin kapsamı dışında kaldığı için "Doğrulanmadı" olarak işaretlendi — tahminle "Çalışıyor" denmedi. Ayrı bir S0 turu istenirse tek tek doğrulanabilir.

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
