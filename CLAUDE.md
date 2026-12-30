# CLAUDE.md — Ustanomi Mobile

> Bu dosya repo kökünde durur; her oturumda otomatik okunur. Kısa tutulur, ayrıntı `docs/` altındadır.

## 1. Proje
- **Ustanomi** (`com.ustanomi.app`): usta/tadilat/B2B yapı malzemesi pazaryeri + sosyal katman (akış, profil, mesaj, hikâye). Hedef Google Play + App Store.
- **Sahibi:** Sami Bey. Türkçe konuş. Kısa yaz, selamlama/özet dolgu yok.
- **Mimari (değişmez):** ana uygulama `flutter_app/` (Flutter, Riverpod 3, go_router, Dio) · sunucu `api/` + `includes/` (PHP 8.2, PDO, prosedürel — framework yok) · MySQL · admin paneli `admin/` (ayrı oturum/RBAC). Kökteki `www/`, `android/`, `ios/` eski bir Capacitor uygulamasıdır — **istenmedikçe dokunma**, aktif geliştirme `flutter_app/`'tadır.
- **UST-150 Bağlayıcı Tasarım & Marka Kaynağı:** Mobil ve web ekranlarında `../Ustanomi/USTANOMI_GPT6.3_GELISTIRME/Ustanomi_150_Ekran/Ekran_Dizini.txt` ve ilgili `001–150` PNG'leri (cihaz çerçevesi ve sunum notları hariç, sırayla okunarak) bağlayıcıdır; logo/ikonlarda yalnız `../Ustanomi/USTANOMI_GPT6.3_GELISTIRME/Ustanomi_Marka/MARKA.md`, `ustanomi-logo.svg`, `ustanomi-logo-acik.svg` ve `ustanomi-simge-aday.svg` kullanılır (eski çatı/oynat simgesi yasaktır). Referans kaynaklara dokunulmaz, API/pilot sınırları korunur.
- **Klasörler:** `flutter_app/` istemci · `api/` + `includes/` sunucu · `admin/` panel · `database/` şema+migration · `docs/` planlar/denetim · `tests/php/` PHP testleri · `flutter_app/test/` Dart testleri · `scripts/` bakım betikleri.

## 2. Tamamlanmış — bozma, tekrar yazma
- **Paket 1 (P0 core):** OTP ile kalıcı giriş (`verify_otp.php`, session+CSRF), Explore canlı arama, usta (pro) modu ve teklif akışı, escrow iş tamamlama (`/jobs`), marka/ikon/splash, hukuki metinler (KVKK/gizlilik/koşullar), video kapakları, profil düzenleme.
- **Paket 3 (ödeme soyutlaması — iskelet):** `includes/payments/` altında `PaymentGateway` arayüzü + `FakeGateway` (varsayılan — **gerçek para hareket etmez**); `checkout.php` iki aşamalı dal (FakeGateway ile bugünkü tek aşamalı davranış değişmedi); `payment_webhook.php` imza doğrulaması gateway üzerinden; admin iade akışı `PaymentGateway::refund()` çağırıyor; Flutter `ThreeDSecureScreen` (webview_flutter). **Gerçek sağlayıcı (iyzico/PayTR) henüz yok** — bkz. `docs/PAKET3_PLAN.md`.
- **Paket 4 (SMS/OTP):** `includes/sms/` altında `SmsSender` arayüzü + `FakeSender` (varsayılan); telefon bazlı hız sınırı + deneme kilidi; mağaza-inceleme bypass'ı (`USTANOMI_REVIEW_PHONES`). **Gerçek SMS sağlayıcısı (Netgsm/İleti Merkezi) henüz yok.**

## 3. Çalışma yasaları
1. **Oku → ara → dokun.** Yazmadan önce Grep ile var mı bak. Varsa genişlet, ikinci kopya fonksiyon/dosya açma.
2. **Minimal diff.** Toplu refactor, yeniden biçimlendirme, sıfırdan yeniden yazma yok.
3. **Tek aktif görev.** Bir önceki görev commit+test ile bitmeden yenisine geçme.
4. **Kanıtsız iddia yok.** Çalıştırılmamış test PASS değildir; uygulanmamış migration uygulanmış, yapılmamış deploy canlı sayılmaz. PHP testleri yerelde `C:\Projeler\php-8.2\php.exe` ile çalıştırılabilir ("yerelde geçti" diye yazılır); son söz CI'dadır ("CI'da geçti").
5. **Onay kapıları:** canlı sunucu/DNS, migration'ın canlıya uygulanması, gerçek ödeme, gerçek kullanıcıya SMS/push, veri silme, mağaza gönderimi, `main`'e merge, yeni ücretli servis/bağımlılık hesabı → önce sor, bekle.
6. **Gizli bilgi:** API anahtarı, webhook secret, şifre, token sohbete/koda/commit'e yazılmaz; yalnız sunucudaki env dosyası (`ustanomi.env`, git dışı).
7. **Bağımlılık:** yalnız MIT/Apache-2.0/BSD, `docs/OPEN_SOURCE_RADAR.md`'de gerekçesiyle, ilgili özellik yapılırken. GPL yasak.
8. **Token tasarrufu:** yalnız istenen/ilgili dosyaları oku, aynı dosyayı tekrar okuma, uzun çıktıyı süz.
9. Kök neden bulunan bir hata/karışıklık varsa tek satırlık önleyici not bırak (bu dosyaya veya ilgili `docs/` sayfasına).
10. **Git:** `master`'a doğrudan push yok, her değişiklik PR ile; commit, push, PR ve birleştirme ayrı ayrı onaylanır; birleştirme yalnız merge commit (`--match-head-commit`), squash/rebase/force-push yok; başka oturumun çalışma kopyasında dal değiştirme/stash yok. Ayrıntı: `docs/PLAN.md` "Oturum düzeni".

## 4. Değişmez kurallar (invariant) — kod bunları ihlal edemez

**Para (çoğu zaten doğru; bozulmasın)**
- Tutarlar kuruş tam sayı; float yok.
- Tutar **sunucuda** hesaplanır; istemciden gelen fiyat güvenilmez.
- Para hiçbir an kendi hesabımıza girmez: yalnız ödeme sağlayıcısının pazaryeri/alt-üye-işyeri akışı (bugün `FakeGateway`, gerçek sağlayıcı seçilince `PaymentGateway` arkasında).
- Her ödeme isteğinde **idempotency key** (`checkout.php` zaten böyle); aynı anahtar ikinci kez → ilk sonucu döndür.
- Escrow durumu yalnız **imzası doğrulanmış webhook** ile `FUNDS_HELD_IN_POOL`'a geçer (`can_transition_escrow`); istemcinin "başarılı" demesi durum değiştirmez.
- Durum makinesi: `PENDING_PAYMENT → FUNDS_HELD_IN_POOL → WORK_IN_PROGRESS → CUSTOMER_APPROVED_RELEASED`, ayrıca `DISPUTED`, `REFUNDED` — geri dönüş yok (`can_transition_escrow` tablosu tek kaynak).
- İade tutarı ≤ tutulan tutar (`KURUS_CONSERVATION_VIOLATION` kontrolü).
- `ledger_transactions`, `escrow_transactions` yalnız INSERT/durum güncelleme; geçmiş satır silinmez.
- Dijital jeton/cüzdan henüz yok; eklenirse yalnız IAP/Play Billing üzerinden, varsayılan kapalı bir özellik bayrağıyla.

**Güvenlik**
- Anti-IDOR: her kayıt erişiminde sahiplik kontrolü; eşleşmezse tek tip hata/404 (mevcut `leads.php`, `escrow_jobs.php` deseni).
- Tüm girdi PHP tarafında doğrulanır (tip + sınır); SQL yalnız PDO prepared statement.
- Müşteri oturumu PHP session + CSRF token; admin ayrı oturum tablosu (`admin_sessions`) ve RBAC — ikisi asla birbirine karışmaz.
- Yüklenen medyada tür/boyut/MIME kontrolü (`finfo`, magic-byte).

**Hukuk / mağaza**
- Başka platformun adı/logosu/özel terimi kullanılmaz.
- KVKK: zaman damgalı rıza kaydı; konum/kamera/rehber gibi hassas erişim varsayılan kapalı.
- İYS: pazarlama SMS/e-posta izni ayrı ve işaretsiz kutu; **OTP akışına İYS kontrolü eklenmez** (OTP pazarlama değildir).
- Sponsorlu içerik her zaman etiketli. 18 altına canlı yayın/hediye/ödeme/çekim kapalı (ileride eklenirse).
- UGC: raporla, engelle, filtre, admin kuyruğu. Hesap silme uygulama içinden erişilebilir.

## 5. Yol haritası
| Sıra | İş | Belge |
|---|---|---|
| 0 | Aşama sırası, durum tablosu, oturum başlangıç/bitiş düzeni | `docs/PLAN.md` |
| 1 | P0/P1/P2/P3 kapsamı, durum ve kanıt | `docs/ROADMAP.md` |
| 2 | Paket 3 (ödeme soyutlaması) aşama aşama uygulama planı | `docs/PAKET3_PLAN.md` |
| 3 | Açık kaynak bağımlılık kararları | `docs/OPEN_SOURCE_RADAR.md` |
| 4 | Dağıtım (CyberPanel) ve env değişkenleri | `docs/DEPLOY_CYBERPANEL.md` |

## 6. Doğrulama (her görev)
1. `flutter_app` içinde Bölüm "Ortam" env bloğu, sonra `dart format lib test tool && $F analyze && $F test --timeout 60s` temiz.
2. PHP: yeni/değişen davranış için `tests/php/*_test.php` yaz; yerelde `C:\Projeler\php-8.2\php.exe` ve `phpstan` (C:\Tools\php-tools) ile dene, CI'da (`.github/workflows/php-api.yml`) doğrulanır.
3. Para işine dokunan her değişiklikte zorunlu testler: idempotency (çift istek), sahte/değiştirilmiş webhook imzası, geçersiz durum geçişi, kuruş toplamı korunumu, iade tutarı sınırı.
4. `git status`/`git diff --stat` ile değişikliğin kapsamı; beklenmeyen dosya varsa dur.

## Ortam (Windows, kullanıcı adında "İ" var — ASCII yollar şart)
Her Flutter/Gradle komutundan önce:
```
export PUB_CACHE=C:/Projeler/.pub-cache TEMP=C:/Projeler/.tmp TMP=C:/Projeler/.tmp GRADLE_USER_HOME=C:/Projeler/.gradle-home JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:/Projeler/.tmp -Djava.io.tmpdir=C:/Projeler/.tmp -Duser.language=en -Duser.country=US"
F=/c/Projeler/flutter/bin/flutter   # Flutter 3.50.1, Dart 3.14
```
iOS yalnızca CI'da (macos-latest): `.github/workflows/flutter-app.yml`. Her push önceki CI çalışmasını iptal eder.

## flutter_app haritası
- `lib/app/` — `app.dart`, `router.dart` (go_router; 4 sekme + `/login`, `/requests/new`, `/requests/:leadId/offers`; `startQuoteFlow`), `theme.dart` (UstanomiTokens)
- `lib/core/ustanomi_domain.dart` — escrow (%88/%12), filtreler, para biçimi (kuruş tam sayı). Değiştirme, sadece kullan.
- `lib/core/network/` — `api_client.dart` (zarf açma, `USTANOMI_API_BASE`, `isOtpLocked`/`isAccountSuspended`), `session_interceptor.dart` (çerez + `X-CSRF-Token`)
- `lib/features/feed/` — dikey video akışı, `video_pool.dart` (3 controller)
- `lib/features/auth/` — OTP girişi (`send_otp.php`, `verify_otp.php`), `supportNeeded` kilit/limit hatalarında "Destek" aksiyonu
- `lib/features/payments/` — `ThreeDSecureScreen` (webview_flutter) + `isPaymentReturnUrl`; `requiresAction=true` gelince açılır (bugün FakeGateway ile hiç açılmaz)
- `lib/features/requests/` — talepler (`leads.php`), teklifler (`pro_offers.php`), kabul (`checkout.php`, `CheckoutResult.requiresAction`/`paymentUrl`)
- `lib/features/profile/` — çıkış, hesap silme (`delete_account.php`)
- `lib/features/social/` — beğeni/kaydet/takip/yorum (`social.php`), usta profili `/pro/:handle`
- `lib/features/messages/` — gelen kutusu, sohbet (`dm_chat_escrow.php`), bildirimler (`notifications.php`)
- `lib/features/explore/` — Keşfet: 3 sekme (Kategoriler / Uzmanlar / Hızlı erişim), canlı arama (`search_marketplace.php`), taksonomi alan→meslek→hizmet (`core/professions.dart`), bölge il/ilçe (`core/areas.dart`, `area_picker.dart`), filtre sayfası, `MarketplaceRepository`
- `lib/features/jobs/` — güvenli havuz işleri (`escrow_jobs.php`): usta başlatır, müşteri %88/%12 serbest bırakır veya itiraz eder; `/jobs`
- `lib/features/legal/` — KVKK/gizlilik/koşullar/hesap silme metinleri (`legal_texts.dart`, `kSupportEmail`); `legal/*.html` üretimi: `dart run tool/legal/gen_legal_html.dart`
- `lib/features/profile/profile_edit_screen.dart` — ad/şehir (+usta: kullanıcı adı, meslek) → `me.php` `update_profile`
- `lib/features/pro_onboarding/` — Müşteri → Usta geçişi `/become-pro` (3 adım: kimlik + TCKN `tckn.dart`, meslek/şehir/kullanıcı adı, belgeler `upload_document.php` `ID_CARD`/`CERTIFICATE` + KVKK/escrow onayı) → `me.php` `become_pro` (`includes/kyc.php`, `user_kyc_identities` PENDING_REVIEW, usta otomatik doğrulanmaz). Profilde müşteriye 'Usta olmak istiyorum' kartı, ustaya durum kartı (`kycStatus`: Bekliyor/Onaylı/Reddedildi + `rejectionReason`); admin kararı `api/admin/kyc.php` decide.
- `lib/features/pro_onboarding/payout_profile_screen.dart` — usta ödeme bilgisi `/profile/payout` (`pro_payout_profile.php`, IBAN AES-GCM `USTANOMI_PAYOUT_KEY`); teklif için zorunlu (`PAYOUT_PROFILE_REQUIRED`)
- `lib/features/reviews/` — iş sonrası puan/yorum (`reviews.php`, `job_reviews`): serbest bırakma sonrası yıldız sayfası, usta profilinde puan + cevap
- `lib/features/jobs/dispute_screen.dart` — uyuşmazlık merkezi `/jobs/:jobId/dispute` (`dispute_cases`, gerekçe + kanıt `DAMAGE_REPORT` + karar)
- Talepler: iptal/14 gün süre dolumu/1-5 fotoğraf (`includes/leads.php`, `LEAD_PHOTO`); videodan doğrudan talep `/requests/new?proUserId=&postId=` (`target_pro_user_id`, 'Sana özel')
- Checkout onayı: `on-bilgilendirme` + `mesafeli-sozlesme` (`includes/consent.php` `checkout_consent_errors`, `CONSENT_REQUIRED`); pazar yeri bildirimleri `includes/notifications.php` `marketplace_notification`
- Marka: `flutter test tool/brand/gen_brand_assets.dart` → `assets/brand`, sonra `dart run flutter_launcher_icons` ve `dart run flutter_native_splash:create`
- Video kapakları: yüklemede `video_thumbnail`; sunucu `poster` alanı ya da ffmpeg (`USTANOMI_FFMPEG`), geriye dönük `php scripts/make-posters.php`
- `lib/features/gifts/post_gifts.dart` — paylaşım hediyeleri: seviye (Bronz/Gümüş/Altın = beğeni veya iş eşiği, yalnız onaylı), `GiftSheet`, demo oyun cüzdanı; sunucu `includes/post_gifts.php` + `api/post_gift.php` (gönderim cüzdan gelene dek 503); canlı katalog `lib/features/live/live_gifts.dart`
- `lib/features/stories/` — 24 saatlik hikâyeler (`stories.php`): çubuk Keşfet'te, izleyici kök Navigator'da, `/stories/new`
- Tam ekran deneyimler ve alt pencereler **kök Navigator**'a açılır (`rootNavigator: true` / `useRootNavigator: true`), yoksa yüzen menü üstte kalır.
- Her repository'nin Api + Demo sürümü var; `USTANOMI_API_BASE` boşsa demo (OTP `123456`). Demo'da 555 ile başlayan numara doğrulanmış usta (MASTER) olarak girer; Talepler sekmesi usta paneline döner (`/requests/:leadId/offer`).
- `package:material_ui/material_ui.dart` kullan (`flutter/material.dart` deprecated). Riverpod 3. Türkçe büyük harf için `toUpperCase()` kullanma.

## Sunucu (api/ + includes/) haritası
- `includes/pdo-security-bootstrap.php` — oturum, CSRF, `db()`, `json_response()`, `log_security_audit()`, `can_transition_escrow()`, rate limit şemsiyesi.
- `includes/payments/` — `PaymentGateway`/`FakeGateway`/`gateway_factory.php`/`checkout_intent.php` (Paket 3, bkz. Bölüm 2).
- `includes/sms/` — `SmsSender`/`FakeSender`/`NetgsmSender`/`IletiMerkeziSender` (iskelet)/`sender_factory.php`/`otp_rate_limit.php` (Paket 4).
- `includes/escrow-jobs.php` — `checkout_job_row()`, `escrow_actions_for()`, dispute saf yardımcıları. Pure function, DB'siz test edilir.
- `includes/otp-login.php` — telefon normalizasyonu, mağaza-inceleme bypass'ı (`review_otp_for`, env boşsa kimseyi eşlemez).
- `api/admin/` — ayrı admin oturumu/RBAC; `escrow.php` (dual-approval), `disputes.php` (karar motoru), `kyc.php`.

## Açık konu
Canlı sunucu (`https://ustanomi-web-production.up.railway.app`, `/api/health` çalışıyor) bu depodaki `api/*.php` yollarını sunmuyor; gerçek uç noktalar bilinmiyor.

## Kütüphane ve skill kuralları
- Yeni bağımlılık eklemeden önce `docs/OPEN_SOURCE_RADAR.md`'ye bak: sadece 🟢 olanlar, ilgili özellik yapılırken, testle eklenir.
- Proje skill'leri `.claude/skills/` altında: riverpod, flutter-errors, testing, accessibility (MIT, okunarak eklendi). Yeni skill eklemeden önce tamamını oku.
- Saatler: PHP + MySQL UTC; istemci `parseServerTime()` ile yerel saate çevirir.
- Kalan işler ve öncelikler: `docs/REMAINING.md` (her oturumda buradan devam et, biteni işaretle).
- Sunucu: CyberPanel/OpenLiteSpeed, `docs/DEPLOY_CYBERPANEL.md`; deploy `scripts/server-deploy.sh`.

## 7. Rapor formatı (yalnız bu)
```
GÖREV:
DOKUNULAN DOSYALAR: dosya (+/-)
YENİDEN KULLANILAN MEVCUT KOD:
KOMUTLAR VE ÇIKTI ÖZETİ:
TEST: geçen / kalan (CI'da mı, yerelde mi)
RİSKLER:
ONAY GEREKEN:
SONRAKİ TEK GÖREV:
```

## 8. Şu anki aktif görev
`CHECKPOINT.md` henüz yok — varsa oradaki `active_task` geçerlidir. Yoksa aktif görev, o oturumda kullanıcının son verdiği talimattır; görev bitince bu dosyayı güncellemeye gerek yoktur, sadece gerçek bir kök-neden/ders varsa Bölüm 3 madde 9'a not düşülür.
