# Eksik listesinin kodla doğrulanması (3 Aralık 2026)

`docs/EKSIKLER.md`'deki 251 madde, `master` (`0f77165`) üzerinde beş salt-okuma denetimiyle kodla karşılaştırıldı.
Bu belge o denetimlerin ham sonucudur: her madde için durum ve kanıt (`dosya:satır`).

**Nasıl okunmalı**
- Durumlar: KAPALI (sorun artık yok), KISMI (bir kısmı kaldı), ACIK (sorun duruyor), DOGRULANAMADI (koddan anlaşılamadı).
- Denetimler kodu okudu; test, derleme ya da sunucu çalıştırılmadı (panel bölümünde yalnız Node testleri ve Biome çalıştırıldı).
- Satır numaraları `0f77165` içindir; sonraki değişikliklerde kayar.
- Bir madde düzeltilmeden önce yine kodda doğrulanır; bu belge kanıt değil, yol göstericidir.

**Özet**

| Bölüm | Madde | KAPALI | KISMI | ACIK | DOGRULANAMADI |
|---|---|---|---|---|---|
| 0. Kritik (K1–K19) | 19 | 11 | 8 | 0 | 0 |
| 1.1–1.2 Genel, giriş | 38 | 18 | 11 | 8 | 1 |
| 1.3–1.5, 1.7 Akış, yükleme, hikâye, Keşfet | 53 | 32 | 9 | 12 | 0 |
| 1.6, 1.8–1.11 Sosyal, talep, ödeme, mesaj, profil | 73 | 33 | 16 | 24 | 0 |
| 2–3 Yönetim paneli, testler | 68 | 11 | 15 | 41 | 1 |
| **Toplam** | **251** | **105** | **59** | **85** | **2** |

**Ayrıca elle doğrulananlar** (denetimden sonra kod tekrar okunarak)

| Bulgu | Kanıt | Sonuç |
|---|---|---|
| Ödenmiş ama başlamamış işte uygulama itiraz formu açmıyor; sunucu izin veriyor | `flutter_app/lib/features/jobs/dispute_screen.dart:93`, `includes/escrow-jobs.php:66` | doğru |
| `transition_escrow` açık yönetici onayına bakmıyor (K10) | `api/escrow_jobs.php` içinde `admin_job_has_open_approval` çağrısı yok | doğru |
| `linked_user_id` boş yöneticide taraf denetimi atlanıyor (K11) | `includes/admin-security.php` `admin_assert_not_party` | doğru |
| Çift imza testi CI'da kendini atlıyor | `tests/php_db/dispute_four_eyes_test.php:18-22` (yalnız yerel e2e veritabanında çalışır) | doğru |
| `uploads/.htaccess` BOM ile başlıyor | ilk üç bayt `EF BB BF` | doğru; sunucudaki etkisi denenmedi |
| Panel listeleri sunucudan en çok 50 satır alıyor | `includes/admin-security.php` `admin_pagination` varsayılanı 50; panel `limit`/`page` göndermiyor | doğru |
| Çift imza kuyruğunda yalnız "Onayla" var, "Reddet" yok | `admin/admin-app.js` çift imza tablosu; sunucu `decision: reject` destekliyor | doğru |
| İtirazda kanıt sınırı iki tarafın toplamından sayılıyor | `flutter_app/lib/features/jobs/dispute_screen.dart` `remaining = kDisputeEvidenceMax - d.evidence.length` | doğru |
| Yasal metinlerde şirket bilgisi yer tutucu | `flutter_app/lib/features/legal/legal_texts.dart:8-9` | doğru |
| "Hesap ekle" vazgeçilince kullanıcı çıkış yapmış kalıyor | `auth_controller.dart` `addAccount` oturumu kapatıyor; geri dönüş yok | doğru |
| Hesap silindikten sonra var olmayan `/` adresine gidiliyordu | gerçek uygulama testiyle yeniden üretildi | düzeltildi (#86) |

Sonuçlardan çıkan iş listeleri `docs/PLAN.md` Aşama 1'dedir.

---


## Bölüm 0 — Kritik maddeler (K1–K19)

### EKSIKLER.md bölüm 0 (KRİTİK, K1–K19) — güncel kod denetimi

Depo: `C:\Projeler\ustanomi-merge`, HEAD `0f77165` (main, 3 Aralık 2026). Salt-okunur denetim; hiçbir test çalıştırılmadı, kanıtlar kod okumasıdır.
Sonuç: 11 KAPALI, 8 KISMI, 0 AÇIK, 0 DOĞRULANAMADI. Listenin "K1–K19 tamamı düzeltildi" notu **doğru değil**.

| Madde | Durum | Kanıt (dosya:satır) | Kalan / not (en çok 25 kelime) | Önem (K/Y/O/D) | Efor (küçük/orta/büyük) | Para ya da şema mı (evet/hayır) |
|---|---|---|---|---|---|---|
| K1 | KAPALI | `includes/escrow-jobs.php:84-86,89-98`; `api/escrow_jobs.php:345-363`; test `tests/php/escrow_jobs_test.php:64-67` | FUNDS_HELD/REFUNDED/PENDING hedefleri her rol için NOT_FROM_APP; taraf kontrolü tüm geçişlerde. Ödeme yalnız `paytr_callback.php:167-172`. | — | — | — |
| K2 | KAPALI | `api/escrow_jobs.php:273-279` (410); işi yalnız `api/checkout.php:180-198` açar (sunucu fiyatı, atanmış usta) | Özel test yok (410 yanıtı test edilmiyor). | — | — | — |
| K3 | KAPALI | `includes/admin-money.php:140,174-184`; `api/admin/finance.php:19-38`; `includes/payout_batch.php:27-35`; test `tests/php/payout_batch_test.php:85-89`, `tests/php_db/dispute_four_eyes_test.php:139` | Hakediş, karar satırındaki pay ile hesaplanıyor. Komisyon raporu (`finance.php:49-59`) hâlâ brüt ledger'dan; iadeyi düşmüyor (yalnız rapor). | — | — | — |
| K4 | KAPALI | `api/pro_showcase.php:131-153,177-181`; `includes/social.php:111-121`; test `tests/php/handle_ownership_test.php:32,48` | Mevcut profil yalnız `user_id` ile güncelleniyor; yeni profil boş handle ister. | — | — | — |
| K5 | KAPALI | `api/talent_feed.php:199-201,213`; `api/talent_video_upload.php:181`; `api/talent_photo_upload.php:108`; test `tests/php/handle_ownership_test.php:38-46` | Handle sunucudan, sayaçlar 0, saatte 10 sınır. | — | — | — |
| K6 | KAPALI | `.htaccess:31`; `uploads/documents/.htaccess:8`; `api/media.php:36-62`; `includes/media-stream.php:73-87`; test `tests/php/private_media_test.php:21-43` | KYC yalnız admin panelinden. Canlı sunucunun `.htaccess` uyguladığı koddan doğrulanamaz. `uploads/.htaccess` BOM'lu (not 3). | — | — | — |
| K7 | KAPALI | `.htaccess:31`; `api/media.php:65-80`; `includes/messaging.php:167-174`; silme: `includes/account-deletion.php:156-160,179-186,265` | Gönderilmemiş sohbet yüklemelerinin dosyası kalıyor (satır siliniyor, `account-deletion.php:105`); web'den erişilemez. | — | — | — |
| K8 | KISMI | Kapanan: `api/social.php:654-659`, `api/stories.php:534-546`, `includes/account-deletion.php:266`. Kalan: `includes/media-quarantine.php:38-55`, `api/admin/moderation.php:67-84`, `scripts/` | Süresi dolan hikâye için temizlik işi yok; HLS klasörü (`uploads/hls`) ve moderatörün kaldırdığı içerik karantinaya alınmıyor; `_removed` hiç temizlenmiyor. | Y | orta | hayır |
| K9 | KISMI | Kapanan: `api/admin/disputes.php:161-235`, `includes/admin-money.php:58-60,67-72`, `api/admin/escrow.php:176-179`; test `tests/php/admin_money_test.php:24,32`. Kalan: `includes/escrow-jobs.php:52-58,92`; `api/escrow_jobs.php:370-379` | Panel yolları kapalı. `users.role=ADMIN` hesap uygulama API'sinden DISPUTED/WORK_IN_PROGRESS işi tek başına serbest bırakabiliyor (çift imzasız). | O | küçük | evet |
| K10 | KISMI | Kapanan: `includes/admin-money.php:118-128,137-154`. Kalan: `includes/admin-money.php:153,163-173`; `api/escrow_jobs.php:345-368` | Çifte iade kapalı. Onay EXECUTING iken uygulama işi ilerletebiliyor; adım 3 durumu yeniden kontrol etmiyor: iade + hakediş birlikte mümkün. | Y | orta | evet |
| K11 | KISMI | Eklenen: `includes/admin-security.php:164-179`, `api/admin/admins.php:102-103`; test `tests/php/admin_hardening_test.php:18-20`. Kalan: `includes/admin-security.php:215-218`; `api/admin/admins.php:41,56-65` | `linked_user_id` boşsa taraf kontrolü hâlâ atlanıyor (alan isteğe bağlı). Tek SUPER_ADMIN iki FINANCE açıp 24 saat bekleyerek çift imzayı geçebilir. | Y | orta | evet |
| K12 | KAPALI | `admin/admin-app.js:1584-1595` (`crypto.randomUUID()`); `includes/admin-security.php:188-194` | Her çağrıda yeni anahtar: çift tıklama koruması anahtardan değil sunucudaki durum kontrolünden geliyor. Test yok. | — | — | — |
| K13 | KISMI | Kapanan: `api/escrow_jobs.php:208-219`, `includes/escrow-jobs.php:87-98`, `api/checkout.php:21`, `flutter_app/lib/features/jobs/jobs_screen.dart:88`; test `escrow_jobs_test.php:72`. Kalan: `flutter_app/lib/features/jobs/dispute_screen.dart:59-60,93` | Rol hâlâ hemen MASTER (`api/me.php:204`) ama işler tarafa göre. İtiraz ekranı hesap rolüne bakıyor: ustalaşan müşteri itiraz formunu göremiyor. | O | küçük | hayır |
| K14 | KISMI | Kapanan: `includes/account-deletion.php:85,97-107,148-186,265`; test `tests/php/account_deletion_test.php:48-91`. Kalan: `account-deletion.php:66,98`; `database/schema.sql:1370,1378,1393,1404` | Listedekiler temizleniyor. Kalan: yorum metni yalnız DELETED işaretli; izleme geçmişi/ilgi profili tabloları ve `MEB_MYK_CERTIFICATE` belgeleri silinmiyor. | O | küçük | hayır |
| K15 | KISMI | Sunucu: `includes/pdo-security-bootstrap.php:325`, `includes/escrow-jobs.php:66`, `api/escrow_jobs.php:284-307`, `scripts/escrow-auto-release.php`; test `tests/e2e/job_completion_http.php:121-170`. Kalan: `flutter_app/lib/features/jobs/dispute_screen.dart:93` | Uygulamada "İtiraz" düğmesi var ama form yalnız WORK_IN_PROGRESS'te açılıyor: başlanmamış işe itiraz edilemiyor. Usta hiç başlamazsa zaman aşımı yok. | Y | küçük | hayır (yalnız arayüz; zaman aşımı eklenirse evet) |
| K16 | KAPALI | `api/checkout.php:208-240`; `includes/payments/paytr_callback.php:206-226,272-313`; `scripts/expire-pending-payments.php`; test `tests/php/paytr_callback_test.php:32`, `tests/php/payment_expiry_test.php:66-77` | Terk edilen ödeme 2 saat sonra cron ile açılıyor; cron kurulmazsa talep kilitli kalır (`docs/DEPLOY_CYBERPANEL.md:148-149`). | — | — | — |
| K17 | KAPALI | `api/checkout.php:25-28,47-53` | Anahtar `u<kullanıcı>:` önekiyle kullanıcıya bağlı; başkasının işlemi eşleşemez. Bu davranışa özel test yok. | — | — | — |
| K18 | KISMI | Kapanan: `api/pro_payout_profile.php:77-86,88-116`; test `tests/php/payout_change_test.php:22-24`. Kalan: `api/pro_payout_profile.php:78`; `includes/payout.php:178-186` | Parası yoldayken değişiklik reddediliyor, bildirim var. Unvan KYC adıyla karşılaştırılmıyor; VKN girilince KYC eşleşmesi hiç yapılmıyor. | O | orta | evet |
| K19 | KAPALI | `scripts/dev-router.php:38-46` (`#i`); `.htaccess:28,31` (`NC`); commit `9e85f41` HEAD'in atası | Yalnız yerel geliştirme sunucusu. | — | — | — |

### En önemli açıklar

1. **K10 (KISMI)** — Onay EXECUTING durumundayken (sağlayıcı çağrısı sürerken ya da adım 3 hata verip takılı kaldığında) usta işi başlatıp müşteri onaylarsa escrow kaydı RELEASED_TO_MASTER olur; müşteri iadesini almış, usta da tam hakedişe girmiş olur (çifte ödeme).
2. **K11 (KISMI)** — Tek bir SUPER_ADMIN, parolasını ve TOTP'sini kendi belirlediği iki FINANCE hesabı açıp 24 saat bekleyerek iade/serbest bırakma/hakediş çift imzasını tek başına tamamlayabilir; `linked_user_id` boş bırakılan yönetici kendi işine karar verebilir.
3. **K15 (KISMI)** — Müşteri ödeyip usta işe başlamazsa uygulamadaki "İtiraz" düğmesi "Bu iş için açık bir itiraz yok" ekranına düşer; ödeme ekranındaki "itiraz açabilirsiniz" vaadi uygulamadan yerine getirilemez, para destek müdahalesine kadar havuzda kalır.
4. **K8 (KISMI)** — Moderatörün kaldırdığı gönderi/hikâye, süresi dolan hikâye ve silinen videonun HLS kopyası eski açık adresinden indirilebilir kalır; şikâyetle kaldırılan içerik fiilen yayında kalmış olur.
5. **K9 (KISMI)** — Veritabanında `users.role = ADMIN` verilen bir uygulama hesabı, itirazdaki bir işin parasını panel, çift imza ve gerekçe olmadan ustaya serbest bırakabilir; itiraz "müşteri geri çekti" notuyla kapanır.

### Notlar: listenin yanlış anlattığı yerler ve liste dışı gözlemler

1. Bölüm başındaki "K1–K19 tamamı düzeltildi" notu yanlış: 8 maddede kalan iş var (K8, K9, K10, K11, K13, K14, K15, K18).
2. K13'ün tarifi güncel kodu anlatmıyor: `become_pro` rolü hâlâ KYC beklemeden MASTER yapıyor (`api/me.php:204`), ama para kilitlenmiyor; çünkü iş listesi ve geçiş yetkisi artık hesap rolüne değil işteki tarafa bakıyor. Kalan sorun yalnız itiraz ekranında.
3. K15'te sunucu tarafı tamam, eksik Flutter ekranında: `job_models.dart:183` düğmeyi gösteriyor, `dispute_screen.dart:93` formu açmıyor. Sunucu testi (`job_completion_http.php:127`) geçse de kullanıcı bu yolu uygulamadan kullanamaz.
4. K16'da liste "diğer teklifler REJECTED kalıyor" diyor; güncel kodda 3DS yolunda diğer teklifler ödeme onaylanana kadar hiç reddedilmiyor (`checkout.php:208-240`, `paytr_callback.php:198-199`).
5. Liste dışı: `uploads/.htaccess` UTF-8 BOM ile başlıyor (ilk baytlar `EF BB BF`). Apache'de bu dosya "Invalid command" ile `/uploads/` altındaki her isteği 500 yapabilir; OpenLiteSpeed yönerge satırlarını yok saydığı için orada etkisiz olması beklenir. Canlıda doğrulanmalı.
6. Liste dışı: `api/payment_webhook.php:32-77` gövdedeki tutarı işin `agreed_amount_cents` değeriyle karşılaştırmıyor ve PENDING satırı yerine ikinci bir HELD satırı ekliyor. Yalnız `ALLOW_FAKE_GATEWAY=1` iken imza doğrulanabildiği için canlıda (PayTR) ulaşılamaz; PayTR yolu `api/payment_webhook_paytr.php` üzerinden ve tutar kontrollü (`paytr_callback.php:82-86`).
7. K10 ek ayrıntı: iade başarılı olduktan sonra `refund_reference` yazımı (`admin-money.php:153`) transaction dışında; bu tek sorgu başarısız olursa onay referanssız EXECUTING kalır, hiçbir uç bunu tamamlayamaz veya geri alamaz (elle veritabanı düzeltmesi gerekir). İkinci iade yine engellidir.
8. Cron'lar (`escrow-auto-release.php`, `expire-pending-payments.php`) yalnız belgede tarif edilmiş (`docs/DEPLOY_CYBERPANEL.md:137-149`); sunucuda kurulu olup olmadığı koddan doğrulanamaz. K15 ve K16'nın kapalı kısımları bunlara bağlı.


## Bölüm 1.1–1.2 — Genel uygulama, giriş, hesap, KVKK

### Denetim 1a — EKSIKLER.md 1.1 (Genel) ve 1.2 (Giriş / hesap / KVKK)

Depo: `C:\Projeler\ustanomi-merge` (main, `87b036b`). Salt-okunur kod okuması; hiçbir test, derleme ya da sunucu çalıştırılmadı.
Yollar: `lib/…`, `test/…`, `android/…`, `ios/…` -> `flutter_app/` altında; `api/…`, `includes/…`, `tests/php/…`, `www/…` -> depo kökünde.
Önem: K kritik, Y yüksek, O orta, D düşük. KAPALI satırlarında önem/efor "—".

| Madde | Durum | Kanıt (dosya:satır) | Kalan / not (en çok 25 kelime) | Önem (K/Y/O/D) | Efor (küçük/orta/büyük) | Para, şema ya da yeni bağımlılık mı (evet/hayır) |
|---|---|---|---|---|---|---|
| 1.1 Geri okları 6 ekranda çalışmıyor | KAPALI | `lib/app/nav.dart:10-17,19-25`; `lib/features/profile/profile_edit_screen.dart:103,145`; test: `test/back_button_test.dart` | 27 kullanımın tamamı `leading: backOrHome(context)`; `onPressed` içinde çağrı kalmadı. Kayıt sonrası `goBackOrHome` kapatıyor. | — | — | — |
| 1.1 Sunucu metinleri HTML-kaçışlı | KAPALI | `lib/core/network/api_client.dart:322-323,308-312`; `lib/core/network/html_unescape.dart:21,45`; test: `test/html_unescape_test.dart` | Her yanıt ve hata mesajı tek kez çözülüyor. | — | — | — |
| 1.1 3DS ödeme adresi kaçırılıyor | KAPALI | `api/checkout.php:235-236`; test: `test/html_unescape_test.dart:10` | `paymentUrl` artık `e()` içinden geçmiyor; istemci de `&amp;` çözüyor. | — | — | — |
| 1.1 Çıkış/hesap değişiminde önceki hesabın verisi kalıyor | KISMI | `lib/app/app.dart:173-182`; `lib/app/account_scope.dart:27-62`; test: `test/account_scope_test.dart`. Kalan: `lib/features/reviews/reviews_repository.dart:290`, `lib/features/feed/feed_feedback.dart:99` | Listedeki tüm veriler sıfırlanıyor. `myReviewsProvider` ve `notInterestedPostsProvider` sıfırlama listesinde yok; önceki hesabın değerlendirme/gizleme durumu kalabilir. | D | küçük | hayır |
| 1.1 CSRF token tazelenmiyor | KAPALI | `lib/core/network/api_client.dart:159-173,243-246`; test: `test/api_client_csrf_test.dart` | 403 `CSRF_VALIDATION_FAILED` sonrası yeni token alınıp bir kez yeniden deneniyor; yüklemeler dahil. | — | — | — |
| 1.1 Yasal metin sürümü gömülü, "güncelle" yönlendirmesi yok | KAPALI | `includes/consent.php:39,53-56,303-304`; `includes/profile.php:148`; `lib/features/auth/auth_repository.dart:67-68`; `lib/features/legal/consent_widgets.dart:159-179`; test: `test/consent_test.dart` | "Uygulamayı güncelleyin" metni var. Mağazaya götüren düğme yok (url_launcher yok); eski sürümün bloklanması tasarım gereği sürüyor. | — | — | — |
| 1.1 Push bildirimi yok | KISMI | `lib/features/push/push_transport.dart:31-43,108-118`; `lib/features/push/push_controller.dart:54-79`; `lib/main.dart:25-28`; `lib/app/app.dart:97-116`; `api/notifications.php:145`; `lib/features/messages/inbox_badges.dart:15` | Uygulama tarafı yazılmış (liste "yok" diyor, yanlış). `USTANOMI_FCM_*` tanımları hiçbir CI iş akışında yok; derlemelerde push kapalı. Cihazda teslim doğrulanamadı. | Y | küçük | evet (Firebase projesi, Apple APNs anahtarı) |
| 1.1 Riverpod 10 kez sessiz tekrar | KAPALI | `lib/main.dart:27`; `lib/core/network/retry_policy.dart:6-13`; test: `test/route_guard_test.dart` | 4xx hiç tekrarlanmıyor; ağ/5xx en çok 2 kez. | — | — | — |
| 1.1 Ham hata metinleri | KAPALI | `lib/core/network/api_client.dart:26-28`; `lib/features/requests/requests_screen.dart:71,411`; `lib/features/jobs/jobs_screen.dart:59`; `lib/features/requests/offers_screen.dart:112`; `lib/features/requests/pro_offer_screen.dart:147`; `lib/features/explore/explore_screen.dart:333`; test: `test/route_guard_test.dart` | Sayılan beş ekran `userMessage()` kullanıyor; `lib/` içinde ekrana basılan `$e` kalmadı. | — | — | — |
| 1.1 Oturum düşmesi (401) ele alınmıyor | KAPALI | `lib/core/network/api_client.dart:212-230,282-293`; `lib/features/auth/auth_controller.dart:478-484`; `lib/app/app.dart:127-140,183-188`; test: `test/session_refresh_test.dart` | 401'de önce refresh token denenir; olmazsa misafire düşer ve "Oturumun süresi doldu" bildirimi çıkar. | — | — | — |
| 1.1 PHP oturum ömrü ayarlanmamış | KAPALI | `includes/pdo-security-bootstrap.php:33-47`; `api/session_refresh.php`; test: `tests/php/session_lifetime_test.php` | 30 gün + 30 günlük refresh token. Paylaşımlı barındırmada gerçek oturum temizliği sunucusuz doğrulanamadı. | — | — | — |
| 1.1 Route koruması yok | KAPALI | `lib/app/router.dart:66-100,124-130`; test: `test/route_guard_test.dart` | Misafir `/login?from=…` sayfasına gidiyor, girişten sonra geri dönüyor. | — | — | — |
| 1.1 Açılışta misafir görünümü yanıp sönüyor | KAPALI | `lib/app/app.dart:47,67-70,202-217`; `lib/app/router.dart:94`; test: `test/route_guard_test.dart` (restoring) | Oturum geri yüklenene kadar (en çok 2,5 sn) marka açılış ekranı gösteriliyor. | — | — | — |
| 1.1 Derin bağlantı yok | KISMI | `android/app/src/main/AndroidManifest.xml:36-41`; `ios/Runner/Runner.entitlements`; `www/.well-known/apple-app-site-association:6`; `lib/features/feed/feed_screen.dart:534-537`; `lib/features/profile/profile_screen.dart:208`; test: `test/deep_links_test.dart` | Yalnız `/pro/<kullanıcı>` bağlı. iOS Team ID yer tutucu (`USTANOMI26`). Paylaşım metinlerinde hiç bağlantı yok; video için bağlantı/rota yok. | O | orta | evet (Apple Developer hesabı, Play imza anahtarı) |
| 1.1 Türkçe Material yerelleştirmesi yok | KAPALI | `lib/app/app.dart:27-32,196-198,225-227`; `pubspec.lock:329` (material_ui üzerinden) | `tr_TR` yerel ayarı ve delegeler üç `MaterialApp`'te de var. Bunu doğrulayan test yok. | — | — | — |
| 1.1 Çevrimdışı algılama yok | KISMI | `lib/core/network/api_client.dart:297-306`; `lib/core/network/retry_policy.dart:6-12`; `pubspec.yaml:9-32` | Metinler ayrıldı, liste yüklemeleri 2 kez yeniden deneniyor. Bağlantı algılama paketi ve çevrimdışı şeridi yok; gönderme işlemlerinde tekrar yok. | D | orta | evet (connectivity paketi) |
| 1.1 Çökme raporlama yok | KAPALI | `lib/core/crash/crash_reporter.dart:104-115`; `lib/main.dart:16-20,31-34`; `api/client_log.php`; test: `test/crash_reporter_test.dart`, `tests/php/crash_reports_test.php` | Liste yanlış: Sentry yok ama kendi uç noktasına raporlama var (debug derlemede kapalı). | — | — | — |
| 1.1 Yatay yön açık | KAPALI | `ios/Runner/Info.plist:56-59`; `android/app/src/main/AndroidManifest.xml:13`; `lib/main.dart:22-23` | iPhone ve Android dikeye kilitli. iPad plist'i hâlâ dört yönü sayıyor (satır 60-66). | — | — | — |
| 1.1 Görsel disk önbelleği ve cacheWidth yok | ACIK | `lib/features/feed/poster_image.dart:43-48`; `pubspec.yaml:9-32` | `Image.network` tam çözünürlükte, yalnız bellek önbelleği; önbellek paketi yok. | D | küçük | evet (önbellek paketi) |
| 1.1 Türkçe harf (i/İ, ı/I) | KISMI | Düzeltilen: `lib/core/areas.dart:289-290`. Kalan: `lib/features/auth/account_sheets.dart:99`; `lib/features/jobs/jobs_screen.dart:419`; `lib/features/requests/offers_screen.dart:350`; `lib/features/stories/close_friends_screen.dart:79-81`; `lib/core/ustanomi_domain.dart:546-552` | `trLower` yalnız keşfet aramasında. Avatar baş harfi ve yakın arkadaş araması hâlâ düz `toUpperCase/toLowerCase`. | D | küçük | hayır |
| 1.1 Yalnız koyu tema; büyük yazıda taşma | KISMI | `lib/app/theme_mode.dart:12-19`; `lib/app/app.dart:54-56`; `lib/features/settings/settings_screen.dart:63-66`; `lib/app/floating_nav.dart:39,114` | Açık tema ve "Görünüm" ayarı var (liste eski). Alt çubuk etiketi ölçeklenmiyor; diğer ekranlarda büyük yazı taşması cihazsız doğrulanamadı, testi yok. | D | orta | hayır |
| 1.1 Ayarlar "Sunucu" satırı API adresini gösteriyor | ACIK | `lib/features/settings/settings_screen.dart:73-77` | `kApiBase` herkese görünüyor. | D | küçük | hayır |
| 1.1 Android namespace / iOS CFBundleName / şifreleme beyanı / allowBackup | ACIK | `android/app/build.gradle.kts:22,32`; `ios/Runner/Info.plist:17-18`; `android/app/src/main/AndroidManifest.xml:5-8` | Dördü de aynı. namespace farkı hata değil (yalnız kozmetik); `ITSAppUsesNonExemptEncryption` ve `allowBackup` hiç tanımlı değil. | D | küçük | hayır |
| 1.1 Kamera/mikrofon izinleri manifestte yok | DOGRULANAMADI | `android/app/src/main/AndroidManifest.xml:2-4` | Manifestte yalnız INTERNET ve POST_NOTIFICATIONS var. Eklentinin izni birleştirip birleştirmediği derleme çıktısı olmadan görülemiyor (eklenti kaynağı önbellekte yok). | D | küçük | hayır |
| 1.1 Web demosu (yükleme, yerel dosya, 3DS) | ACIK | `lib/core/network/api_client.dart:189-191`; `lib/features/payments/three_d_secure_screen.dart:35`; `lib/features/feed/poster_image.dart:20` | `MultipartFile.fromFile` ve webview web'de çalışmaz; 12 dosya `dart:io` içe aktarıyor. Video üstü dokunuş kısmı doğrulanmadı. | D | büyük | hayır |
| 1.2 `userId` yoksa `id:0` sahte kullanıcı | KAPALI | `lib/features/auth/auth_controller.dart:378-384` | Kullanıcı yoksa ya da id<=0 ise kayıt yapılmıyor, hata gösteriliyor. Bu dalı sınayan test yok. | — | — | — |
| 1.2 "Hesap ekle" vazgeçince çıkış yapmış kalıyor | ACIK | `lib/features/auth/auth_controller.dart:198-204`; `lib/features/auth/account_sheets.dart:59-62`; `lib/features/settings/settings_screen.dart:78-81`; `test/account_switch_test.dart:66-67` | Eski hesap listede saklanıyor ama misafirken "Hesap değiştir" görünmüyor; kullanıcı yeniden SMS ile girmek zorunda. | O | küçük | hayır |
| 1.2 Başka numarayla OTP: eski hesapta kalma | KAPALI | `api/verify_otp.php:87-131` | Oturum telefonun sahibine ait değilse yeni oturum açılıyor; onay doğru hesaba yazılıyor. Bu dalı sınayan PHP testi yok. | — | — | — |
| 1.2 Misafir "Teklif al": hedef usta/kategori kayboluyor | ACIK | `lib/app/router.dart:470-473`; `lib/features/auth/auth_controller.dart:335`; `api/verify_otp.php:149,161,163` | Yalnız başlık taşınıyor; kategori "Genel Tadilat", şehir "İstanbul", aciliyet sabit; talep seçilen ustaya gitmiyor. | O | orta | hayır |
| 1.2 OTP telefon sınırı fail-open; IP başına 5/5 dk | KISMI | Kapanan: `api/send_otp.php:52-60`. Kalan: `api/send_otp.php:16`; `includes/rate-limit.php:14-26` | DB hatasında artık 503 ile kapalı. IP başına 5/5 dk sürüyor; ortak IP'de kilitlenme sunucusuz doğrulanamadı. | D | küçük | hayır |
| 1.2 Hesap silme: yeniden doğrulama, PENDING_PAYMENT, 409, diyalog metni | KISMI | Kapanan: `includes/account-deletion.php:205-214`; `api/delete_account.php:49-53`. Kalan: `api/delete_account.php:18-22`; `lib/features/settings/settings_screen.dart:187`; `includes/account-deletion.php:107`; `tests/php/account_deletion_test.php:86` | OTP/yeniden doğrulama hâlâ yok. Diyalog "talepleriniz silinir" diyor; taleplerde yalnız telefon anonimleştiriliyor. | O | orta | hayır |
| 1.2 KVKK "verilerimi indir" yok | ACIK | `lib/features/settings/settings_screen.dart:39-95` (menüde yok); `api/` içinde dışa aktarma uç noktası yok (arama sonuçsuz) | Kullanıcı verisinin kopyasını uygulamadan alamıyor. | O | orta | hayır |
| 1.2 Yasal metinler uygulamaya sabit | KISMI | Kapanan: `includes/consent.php:44-47,116-119`; `api/me.php:74-77`; `lib/features/legal/consent_widgets.dart:159-183`. Kalan: `lib/features/legal/legal_texts.dart:8-10,51` | Eski metni kabul etme kapandı (sunucu reddediyor). Metinler hâlâ gömülü: her değişiklik mağaza sürümü ister. | D | orta | hayır |
| 1.2 Silme sonrası Ayarlar'da kalma; yükleniyor/çift dokunma | KISMI | `lib/features/settings/settings_screen.dart:113-123`; `lib/app/router.dart:131-331` | Artık `go('/')` çağrılıyor ama `/` rotası ve `errorBuilder` yok: go_router "Page Not Found" ekranı beklenir (çalıştırılmadı). Yükleniyor göstergesi yok. | Y | küçük | hayır |
| 1.2 Çıkış CSRF istiyor; hata yutuluyor; `resetSession` | KISMI | Kapanan: `lib/features/auth/auth_controller.dart:467-472`; `lib/core/network/api_client.dart:159-173`. Kalan: `api/me.php:57`; `lib/features/auth/auth_repository.dart:432-435` | `resetSession` her durumda çalışıyor, CSRF yenilenip deneniyor. Ağ yokken sunucu oturumu ve refresh token süresi dolana dek açık kalıyor. | D | küçük | hayır |
| 1.2 Onay ekranında yalnız ApiException yakalanıyor | KAPALI | `lib/features/legal/consent_widgets.dart:133-147` | `on Object` dalı eklendi; ekran kilitlenmiyor. | — | — | — |
| 1.2 Yasal metin tarihi ile sürüm tutarsız | KAPALI | `lib/features/legal/legal_texts.dart:11,22`; `includes/consent.php:19` | İkisi de 29 Kasım 2026. | — | — | — |
| 1.2 Giriş yanıtında handle/avatar/KYC yok | ACIK | `api/verify_otp.php:136-146,170-177`; `lib/features/auth/auth_repository.dart:373-378`; `lib/features/profile/profile_screen.dart:204` | Yanıtta yalnız id, rol, ad var; `refreshUser` yalnız Profil sekmesi açılınca çağrılıyor. | D | küçük | hayır |

Sayım: KAPALI 18, KISMI 11, ACIK 8, DOGRULANAMADI 1 (toplam 38).

### En önemli açıklar

1. **1.1 Push bildirimi (KISMI, Y):** Derlemelerde Firebase tanımı olmadığı için uygulama kapalıyken kullanıcıya mesaj, teklif ya da iş durumu bildirimi gelmez; yalnız uygulama açıkken 30 saniyede bir rozet yenilenir.
2. **1.2 Hesap silme sonrası yönlendirme (KISMI, Y):** Hesabını silen kullanıcı tanımlı olmayan `/` adresine gönderildiği için büyük olasılıkla İngilizce "Page Not Found" ekranında kalır ("Home" düğmesi de aynı adrese gider); mağaza incelemesinde hesap silme adımı bu ekranı görür. Çalıştırılarak doğrulanmadı.
3. **1.2 Hesap silme koşulları (KISMI, O):** Açık telefonu eline alan biri SMS kodu girmeden tek onay kutusuyla hesabı kalıcı silebilir; ayrıca diyalog "talepleriniz silinir" dediği hâlde talepler (başlık, şehir, ayrıntı) sunucuda kalır.
4. **1.2 Misafir "Teklif al" (ACIK, O):** Bir ustanın videosundan teklif isteyen misafirin talebi o ustaya değil herkese açık, "Genel Tadilat / İstanbul / Bu Hafta İçinde" olarak açılır.
5. **1.2 "Hesap ekle" (ACIK, O):** Hesap eklemeye başlayıp vazgeçen kullanıcı çıkış yapmış kalır ve eski hesabına dönmek için yeniden SMS kodu almak zorundadır.

### Listenin yanlış ya da eskimiş olduğu yerler

- Push: "uygulama tarafı yok" yanlış; kod tamam, eksik olan derleme tanımları ve Firebase/APNs hesabı.
- Çökme raporlama: "yok" yanlış; `api/client_log.php`'ye raporlayan kendi çözümü var.
- "Yalnız koyu tema": açık tema ve Görünüm ayarı var (varsayılan koyu).
- Derin bağlantı: "yok" değil, `/pro/` için var; öte yandan liste "paylaşılan link" diyor ama paylaşım metinlerinde hiç bağlantı yok.
- Hesap silme: "her hata 409 / ham hata mesajı" ve "PENDING_PAYMENT engellemiyor" artık geçerli değil.
- "Hesap ekle önce oturumu kapatıyor": sunucu oturumu kapanmıyor, hesap cihazda saklanıyor; yalnız yerel olarak çıkılıyor (sonuç yine de listedeki gibi).
- namespace ile applicationId farkı bir hata değil.

### Liste dışı gözlem

- `lib/features/legal/legal_texts.dart:8-10`: yasal metinlerde `[Şirket Unvanı]`, `[Şirket Adresi]`, `[kvkk@ustanomi.com]` yer tutucuları duruyor; kullanıcıya bu hâliyle gösteriliyor.


## Bölüm 1.3–1.5 ve 1.7 — Akış, yükleme, hikâye, Keşfet

### 1b — Akış, yükleme, hikâye, keşfet (EKSIKLER.md 1.3 / 1.4 / 1.5 / 1.7)

Depo: `C:\Projeler\ustanomi-merge` (main, 87b036b). Salt okunur inceleme; test çalıştırılmadı, "test" sütunundaki dosyalar yalnızca okundu.
Kısaltma: `F/` = `flutter_app/lib/features/`, `T/` = `flutter_app/test/`, `P/` = `tests/php/`. "Önem" listedeki harftir; harfi olmayan ✅ maddelerde KAPALI ise `-`.

| Madde | Durum | Kanıt (dosya:satır) | Kalan / not (en çok 25 kelime) | Önem (K/Y/O/D) | Efor (küçük/orta/büyük) | Para, şema ya da yeni bağımlılık mı (evet/hayır) |
| --- | --- | --- | --- | --- | --- | --- |
| 1.3-1 ✅ Liste değişince oynatıcılar yeniden kuruluyor | KAPALI | `F/feed/video_pool.dart:48-105` (denetleyici id ile taşınıyor), `F/feed/feed_screen.dart:261-269`; test `T/video_pool_test.dart:23,38,66` | Yok. | Y | - | hayır |
| 1.3-2 ✅ Sunucu videoyu dönüştürmüyor, faststart/HLS yok | KAPALI | `includes/video-upload.php:458-525` (plan, libx264, `+faststart`), `api/talent_video_upload.php:150-158,219-226`; HLS `includes/video-hls.php:31-33,143-151`, `scripts/transcode-hls.php`, `api/talent_feed.php:155`, `F/feed/video_pool.dart:12-22,164-172`; test `P/video_delivery_test.php:31-53`, `P/video_hls_test.php:22-41`, `T/video_pool_test.dart:110-153` | Kodda kapalı. ffmpeg yoksa özgün dosya kalır (`video-upload.php:491-494`); HLS varsayılan kapalı (`USTANOMI_HLS=1`). Canlı ortam doğrulanamadı. | Y | - | hayır |
| 1.3-3 ✅ Sunucu süreyi ölçmüyor, istemciye güveniyor | KAPALI | `includes/video-upload.php:532-548`, `api/talent_video_upload.php:141-149`, `api/stories.php:627-635`; test `P/video_delivery_test.php:62-68` | ffprobe yoksa istemci değeri kullanılır (boşsa ret, `video-upload.php:541-547`). Canlıda ffprobe varlığı doğrulanamadı. | Y | - | hayır |
| 1.3-4 Akış yanıtında ad, şehir, puan, rozet, yorum sayısı yok | KAPALI | `api/talent_feed.php:34-45,157-161`; okuma `F/feed/feed_models.dart:127-142` | Alanlar geliyor. Puansız yazarda hâlâ "0.0" yazıyor (`feed_screen.dart:633-636`). Bu alanlar için test yok. | O | - | hayır |
| 1.3-5 Metin gönderileri sayfada dönüyor, boş sayfa | KAPALI | `api/talent_feed.php:47-49`; test `P/social_guards_test.php:55`; istemci süzgeci duruyor `F/feed/feed_repository.dart:76` | Yok. | O | - | hayır |
| 1.3-6 Yeni gönderi yenilemede iki kez görünüyor | KAPALI | `F/feed/feed_repository.dart:308-316` (sunucu listeleyince yerel kopya çekiliyor), sunucu id'si `F/upload/upload_repository.dart:223-224`; sayfalar arası `feed_repository.dart:249-257` | Bu davranışı doğrulayan test bulunamadı. | O | - | hayır |
| 1.3-7 Misafir beğeni/kaydet: giriş yerine hata | KAPALI | `F/feed/feed_screen.dart:360-365,368,519,529`; ana sayfa kartı `F/home/post_card.dart:45-48` | Test bulunamadı. | O | - | hayır |
| 1.3-8 "Teklif al" usta hesabına ve kendi gönderisine çıkıyor | KISMI | Kendi gönderisinde gizli `F/feed/feed_screen.dart:647-649`; sunucu artık her hesaba izin veriyor `api/leads.php:10,259-260`; kalan ret `includes/leads.php:151-158` | Müşteri ya da doğrulanmamış yazarın gönderisinde buton çıkıyor; sunucu TARGET_NOT_PRO / TARGET_PRO_NOT_VERIFIED ile reddediyor. | O | küçük | hayır |
| 1.3-9 Video hatasında yeniden dene yok | KAPALI | `F/feed/feed_screen.dart:444-463`, `F/feed/video_pool.dart:107-113`; test `T/video_pool_test.dart:55` | Yok. | O | - | hayır |
| 1.3-10 Silinen video tekrar yüklenemiyor | KAPALI | `api/talent_video_upload.php:100-107`, silme durumu `api/social.php:655`; test `P/social_guards_test.php:47` | Yok. | O | - | hayır |
| 1.3-11 `work_with_you` kontrolsüz | KAPALI | Uç kapatıldı (410) `api/talent_feed.php:351-361`; uygulamada çağrı yok (grep); yerine `includes/leads.php:142-164`; test `P/social_guards_test.php:53` | Yok. | O | - | hayır |
| 1.3-12 Feed OFFSET sayfalaması gönderi atlıyor | KISMI | Kişisel akışta oturum anlık görüntüsü `api/talent_feed.php:85-133`; diğer yol hâlâ OFFSET `api/talent_feed.php:135`, `includes/feed.php:21-45`; tekrar süzme `F/feed/feed_repository.dart:249-257` | Misafir, "Takip" ve kişiselleştirmesi kapalı akışta OFFSET sürüyor; sıra değişirse gönderi atlanabilir. | D | orta | hayır |
| 1.3-13 Elle duraklatılan video dönünce oynuyor; diğer sesleri kısmıyor | KISMI | Kapanan kısım `F/feed/video_pool.dart:177-204` (`_userPaused`); açık kısım `F/feed/video_pool.dart:152` (`mixWithOthers: true`) | Başka uygulamanın sesi kısılmıyor. `_userPaused` için test yok. | D | küçük | hayır |
| 1.3-14 Paylaşım yalnız metin, bağlantı yok | ACIK | `F/feed/feed_screen.dart:534-538`, `F/home/post_card.dart:63` | Paylaşılan metinde gönderi ya da profil bağlantısı yok. | D | küçük | hayır |
| 1.3-15 Oynat/duraklat ekran okuyucuda yok; küçük dokunma hedefleri | KISMI | Kapanan `F/feed/feed_screen.dart:415-422`; açık: takip rozeti 30 px `feed_screen.dart:714-727`, ray düğmesi 34 px ikon, en küçük boyut yok `feed_screen.dart:869-893` | Dokunma hedefleri 48 px altında. Semantics etiketi için test yok. | D | küçük | hayır |
| 1.4-1 Yüklemede iptal, arka plan, devam, çıkış uyarısı yok | ACIK | `cancelToken` parametresi `flutter_app/lib/core/network/api_client.dart:183,196`; verilmiyor `F/upload/upload_repository.dart:190-200,211-220`; iptal düğmesi yok `F/upload/upload_screen.dart:555-563`; `features/upload` içinde PopScope yok | Dört parça da açık. Arka plan yükleme paketi `pubspec.yaml` içinde yok. | O | büyük | evet (arka plan yükleme paketi) |
| 1.4-2 `TRIM_UNAVAILABLE` ayrı ele alınmıyor | ACIK | Sunucu `api/talent_video_upload.php:62-68`; uygulamada kod geçmiyor (grep), yalnız mesaj `F/upload/upload_screen.dart:420-421`; 60 sn sınırı `F/upload/upload_repository.dart:76-78` | Sunucu mesajı "kırpmadan paylaş" diyor, 60 sn üstü video yine paylaşılamıyor. Yalnız ffmpeg'siz sunucuda görülür. | O | küçük | hayır |
| 1.4-3 Fotoğraf gönderisinde idempotency yok | KAPALI | `api/talent_photo_upload.php:43-55,116,122`, `F/upload/photo_upload_screen.dart:74-79`, `F/upload/upload_repository.dart:145`, `database/migrations/2026_12_18_photo_post_idempotency.sql`; test `P/social_guards_test.php:40-43` | Eşzamanlı iki istek yarışında benzersiz anahtar ihlali 500 döner (`talent_photo_upload.php:137-143`). | O | - | hayır |
| 1.4-4 10×12 MB fotoğrafın hepsi bellekte | ACIK | Sırayla işleniyor `api/talent_photo_upload.php:63-70`; piksel boyutu denetimi yok `includes/photo-posts.php:64-88`; çözme `includes/avatar.php:20` | Liste tarifi kısmen yanlış: fotoğraflar tek tek çözülüyor. Risk tek dev boyutlu görselde; memory_limit bilinmiyor. | O | küçük | hayır |
| 1.4-5 ffmpeg çağrılarında zaman aşımı yok | KAPALI | `includes/video-upload.php:262,330,377-392,450,505`, `includes/video-hls.php:151`; test `P/video_delivery_test.php:55-58`, `P/social_guards_test.php:50` | Sunucuda `timeout` aracı yoksa komut sarmalanmaz (`video-upload.php:391`). | O | - | hayır |
| 1.4-6 Kamera arka planda bırakılmıyor; kayıtta geri tuşu | ACIK | Yaşam döngüsü gözlemcisi yok `F/upload/recorder_screen.dart:124-148`; yalnız "Kapat" kilitli `recorder_screen.dart:327`; PopScope yok | İki parça da açık. | O | küçük | hayır |
| 1.4-7 Taslaklar: mutlak yol, hesap ayrımı, eski kapaklar, atomik yazım | ACIK | Mutlak yol `F/upload/drafts.dart:62,85,139`; tek klasör `drafts.dart:122` ve `flutter_app/lib/app/account_scope.dart:25-26`; kapak birikimi `drafts.dart:170-171`; yazım `drafts.dart:147-150` | Dört parça da açık. | O | orta | hayır |
| 1.4-8 Fotoğraf gönderisinde kamera, sıralama, taslak yok; fazlası sessizce atılıyor | ACIK | `F/upload/photo_upload_screen.dart:20-25,55-61` | Yalnız galeri; sıralama ve taslak yok; `take(max)` uyarısız kırpıyor. | D | orta | hayır |
| 1.4-9 Kapak üretilirken "Tamam" kapağı kaybettiriyor; önizleme oynuyor | ACIK | `F/upload/clip_edit_screen.dart:126-146,161` ("Tamam" kilitlenmiyor); alttaki önizleme durdurulmuyor `F/upload/upload_screen.dart:379-386` | Yüklenen poster sunucudaki `coverMs` karesini de eziyor (`talent_video_upload.php:164-177`). | D | küçük | hayır |
| 1.4-10 Aynı dosyanın eşzamanlı iki yüklemesinde 500 | ACIK | Önce bak sonra ekle `api/talent_video_upload.php:97-99`; her hata 500 `talent_video_upload.php:209-215`; benzersiz anahtar `database/schema.sql:257` | Benzersiz anahtar ihlali ayrıca yakalanmıyor. | D | küçük | hayır |
| 1.4-11 ffmpeg ve istemci kapağı yoksa grid siyah | KISMI | Poster boş kalabiliyor `api/talent_video_upload.php:160-178`; kutu artık renkli geçiş ve oynat ikonu `F/social/video_grid.dart:83-110` | Kutu siyah değil ama kapak görseli yok; `scripts/make-posters.php` de ffmpeg ister. | D | küçük | hayır |
| 1.4-12 Taslaklar ekranında yeniden dene yok | ACIK | `F/upload/drafts_screen.dart:75-77` | Hata dalında yalnız metin var. | D | küçük | hayır |
| 1.5-1 ✅ "Hikâye ekle" yalnız profesyonellere | KAPALI | `F/stories/stories_bar.dart:33-37`, `api/stories.php:325,555-556`, şerit kapsamı `stories.php:82-86`; test `T/stories_test.dart:187-222` | Liste tarifi eskidi: artık giriş yapan her hesap ekliyor (bilinçli değişiklik); misafirde kutu yok. | - | - | hayır |
| 1.5-2 ✅ İskelet halkalar ve "Tekrar dene" | KAPALI | `F/stories/stories_bar.dart:27-32,177-231`; test `T/stories_test.dart:331-354` | Yok. | - | - | hayır |
| 1.5-3 ✅ `expiresAt`, süresi dolan atılıyor | KAPALI | `F/stories/stories_models.dart:156-162,386`, `F/stories/stories_bar.dart:23-24`; test `T/stories_test.dart:294,358` | Yok. | - | - | hayır |
| 1.5-4 ✅ Video hatası ekranı, görsel önbelleği, buffer'da duran çubuk | KAPALI | `F/stories/story_viewer_screen.dart:111-123,164-169,172-180,592-597` | Üç davranış için widget testi yok. | - | - | hayır |
| 1.5-5 ✅ Soru yanıtları ve görüntüleyenlerde hata dalı | KAPALI | `F/stories/story_viewer_screen.dart:208-215,355-362` | Test yok. | - | - | hayır |
| 1.5-6 ✅ Görüntüleyenler; DM yanıtı/tepki/sessize alma/paylaşma yok | KISMI | Kapanan `api/stories.php:264-287`, `includes/stories.php:78-79`, `F/stories/story_viewer_screen.dart:197-257,763-789`; test `P/stories_test.php:67`; kalan: başlıkta yalnız dört düğme `story_viewer_screen.dart:763-806`, eylem listesi `stories.php:7-28` | Hikâyeye yanıt, tepki, sessize alma ve paylaşma yok. | D | büyük | evet (şema) |
| 1.5-7 ✅ Akış en yeni 500 kayıt | KAPALI | `api/stories.php:171-176`; test `P/stories_test.php:60` | Yok. | - | - | hayır |
| 1.5-8 ✅ `story_media.php` oturum kilidini bırakıyor | KAPALI | `api/story_media.php:51`, `includes/media-stream.php:20-32` | ETag yok ve `no-store`: her izlemede yeniden indirilir (listede de belirtilmiş). | - | - | hayır |
| 1.5-9 ✅ Anlık görüntü aynı işlemde; sınırlar; tekrar anahtarı önce | KAPALI | `api/stories.php:479,535,559-563,647-673`; test `P/stories_test.php:61,62,66` | Yok. | - | - | hayır |
| 1.5-10 ✅ Akış başlığı kaçışlı, uygulama bir kez çözer | KAPALI | `includes/stories.php:77`, `flutter_app/lib/core/network/api_client.dart:323`; test `P/stories_test.php:70` | Yok. | - | - | hayır |
| 1.5-11 ✅ Sonraki görsel önceden yükleniyor; erişimi kalkan mesaj görür | KAPALI | `F/stories/story_viewer_screen.dart:126-131,183,627-630` | Erişimi kalkan videoda "Video oynatılamadı" çıkar. Test yok. | - | - | hayır |
| 1.5-12 Soru yanıtı bildirimi `NEW_COMMENT` tipinde | ACIK | `api/stories.php:529-530`; ENUM'da ayrı tip yok `database/schema.sql:1287` | Değişmedi. | D | küçük | evet (şema) |
| 1.5-13 ✅ Ekran okuyucuya "Önceki/Sonraki hikâye" düğmeleri | KISMI | Etiketler `F/stories/story_viewer_screen.dart:466-488`; IgnorePointer semantik eylemleri engelliyor: SDK `packages/flutter/lib/src/rendering/proxy_box.dart:3755-3759`, `semantics/semantics.dart:157-159,3464`; dış dokunuş hep geri `story_viewer_screen.dart:433-439` | Etiket okunur ama dokunma eylemi büyük olasılıkla çalışmaz (statik inceleme, cihazda doğrulanmalı). Test yok. | O | küçük | hayır |
| 1.5-14 ✅ Misafir `view` isteği atmıyor | KAPALI | `F/stories/story_viewer_screen.dart:186-194`; test `T/stories_test.dart:294` | Yok. | - | - | hayır |
| 1.7-1 ✅ Taksonomi 3 kademe, sunucu `profession=` / `service=` | KAPALI | `flutter_app/lib/core/professions.dart:31,139`, `api/search_marketplace.php:18-19,73-76,142-146`; test `T/explore_taxonomy_test.dart:110,131,282` | Küme sayısı artık 7 ("Sanat & Yaratıcılık" eklendi). | - | - | hayır |
| 1.7-2 ✅ Bölge: 81 il, ilçeler, "Tüm Türkiye", `district=` | KAPALI | `flutter_app/lib/core/areas.dart:17,131,208,270`, `api/search_marketplace.php:20-21,77-84`, `api/me.php:138`, `database/migrations/2026_12_21_profile_district.sql`; konum paketi yok (`pubspec.yaml`); test `T/explore_taxonomy_test.dart:42,58,339` | Yok. | - | - | hayır |
| 1.7-3 ✅ Sekmeler ve hızlı erişim koleksiyonları | KAPALI | `F/explore/explore_screen.dart:29-46,982`, `F/explore/marketplace_repository.dart:418-500`; test `T/explore_test.dart:318`, `T/explore_taxonomy_test.dart:390,531` | Tarif eskidi: sıra Uzmanlar/Kategoriler/Hızlı erişim, açılış "Uzmanlar"; adlar "Deneyimli uzmanlar", "Yeni katılanlar". | - | - | hayır |
| 1.7-4 ✅ Kategoriler sekmesi sosyal düzen | KAPALI | `F/explore/explore_screen.dart:58,507,510,542,568,571,605`; test `T/explore_taxonomy_test.dart:590,623` | Yok. | - | - | hayır |
| 1.7-5 ✅ Ek filtreler ve "En çok beğenilen" | KAPALI | `api/search_marketplace.php:29-34,110-130`, `includes/marketplace.php:27,113,303-316`, `api/me.php:138`, `database/migrations/2026_12_22_profile_work_mode_warranty.sql`; test `T/explore_taxonomy_test.dart:462-547` | Yok. | - | - | hayır |
| 1.7-6 ✅ Filtreler, çipler, sıralama, sonuç başlığı, boş durum | KAPALI | `api/search_marketplace.php:22-27,85-109,131-135`, `includes/marketplace.php:179-189,259-267,361`, `F/explore/explore_screen.dart:1230,1377,1436-1442`; test `T/explore_taxonomy_test.dart:410,426`, `T/explore_test.dart:482,515` | Sıralama artık 8 seçenek (`marketplace_repository.dart:14-23`). | - | - | hayır |
| 1.7-7 ✅ Arama meslek/il/ilçede; `%` `_` kaçışı; sahte varsayılanlar yok | KAPALI | `includes/marketplace.php:144-147,158-171`, `api/search_marketplace.php:167-169,186-187`, ekran okuyucu etiketi `F/explore/explore_screen.dart:1994-2003`; test `P/marketplace_test.php` | Yok. | - | - | hayır |
| 1.7-8 ✅ "Sanat & Yaratıcılık", yeni meslekler, "uzman" dili | KAPALI | `flutter_app/lib/core/professions.dart:91,113,126,127,269`, `database/migrations/2026_12_23_cluster_arts_creative.sql`; keşfet ve ana sayfada "usta" geçmiyor (grep) | Yok. | - | - | hayır |
| 1.7-9 ✅ Renkler ve kapak fotoğrafı | KAPALI | `flutter_app/lib/app/theme.dart:284`, `api/search_marketplace.php:174`, `F/explore/marketplace_repository.dart:567` | Yalnız koddan doğrulandı; görsel sonuç cihazda görülmedi. | - | - | hayır |
| 1.7-10 ✅ Paylaşım hediyeleri (seviyeli) | KISMI | Seviye `includes/post_gifts.php`, `api/talent_feed.php:166`, `F/gifts/post_gifts.dart`; gönderim kapalı `api/post_gift.php:63-67`; arayüz bayrakla gizli `F/gifts/post_gifts.dart:49,258-259` | Seviye hesabı var; hediye gönderimi jeton cüzdanı gelene kadar 503. | D | büyük | evet (para) |
| 1.7-11 `escrowEligible`/`urgencyCode` sabit; `proName` handle; indeks yok; aynı usta tekrar | ACIK | `F/explore/marketplace_repository.dart:542,552,564`; gönderi başına satır, gruplama yok `api/search_marketplace.php:48-58,151`; LIKE `includes/marketplace.php:158-171`; `database/` içinde FULLTEXT yok | Hepsi açık. "N uzman" başlığı gönderi sayıyor (`explore_screen.dart:1377`). | O | orta | evet (şema: sütun ve indeks) |
| 1.7-12 Sayfalama ve yenileme yok; `proUserId` okunmuyor; kart profili açıyor | KISMI | Kapanan `F/explore/marketplace_repository.dart:571`; test `T/explore_test.dart:359,388`; açık: `api/search_marketplace.php:151` (LIMIT 50), RefreshIndicator yok, satır profili açıyor `F/explore/explore_screen.dart:1922-1924` | Sayfalama, aşağı çekip yenileme ve gönderiye gitme hâlâ yok. | D | orta | hayır |

### En önemli açıklar

1. **1.4-1 Yükleme:** Kullanıcı 100 MB'a kadar bir videoyu yüklerken iptal edemiyor; uygulamayı arka plana alırsa ya da sayfadan çıkarsa yükleme kaybolup baştan başlıyor.
2. **1.4-7 Taslaklar:** Taslaklar mutlak yolla saklandığı için iOS güncellemesinden sonra listeden düşüyor ve aynı cihazda hesap değiştiren kişi önceki hesabın taslaklarını görüyor.
3. **1.4-6 Kamera:** Kayıt sırasında sistem geri tuşu çekimi uyarısız kaybettiriyor; uygulama arka plana gidince kamera bırakılmadığı için dönüşte kayıt bozulabiliyor.
4. **1.3-8 "Teklif al":** Müşteri hesabının ya da doğrulanmamış uzmanın gönderisinde buton çıkıyor; kullanıcı talep formunu doldurup gönderince sunucu reddediyor.
5. **1.7-11 Keşfet sonuçları:** Aynı uzman her gönderisi için ayrı satırda çıkıyor, "N uzman" sayısı gönderi sayısı oluyor ve satırda ad yerine kullanıcı adı görünüyor.


## Bölüm 1.6 ve 1.8–1.11 — Sosyal, talepler, ödeme, mesajlar, profil

### Denetim 1c — Sosyal, Talepler/Teklifler, Ödeme/İş/İtiraz/Değerlendirme, Mesajlar/Bildirimler, Profil/Ayarlar

Kaynak: `docs/EKSIKLER.md` §1.6, §1.8, §1.9, §1.10, §1.11. Depo: `C:\Projeler\ustanomi-merge`. İncelenen ağaç: `87b036b` (= `origin/master` `0f77165`; `git diff 87b036b 0f77165` boş). Salt okunur inceleme; depoda bu denetim hiçbir şey değiştirmedi.

Uyarı (denetim dışı etkinlik): inceleme sürerken başka bir oturum aynı çalışma kopyasında dal değiştirdi (reflog 08:00-08:12: `docs/plan-status-2` → `fix/admin-idempotency-key` → `origin/master` → `fix/admin-idempotent-retry`) ve izlenmeyen `tests/admin-idempotent-retry.test.mjs` dosyasını ekledi. İzlenen dosyaların içeriği değişmedi; bulgular etkilenmiyor.

Notlar:
- Yollar depo köküne göredir. `lib/...` = `flutter_app/lib/...`, `test/...` = `flutter_app/test/...`.
- Testler yalnız dosya adıyla anıldı; **hiçbir test çalıştırılmadı** (PASS iddiası yok). `tests/php` testlerinin çoğu kaynak metni kontrolüdür.
- Madde numarası = listedeki sıra. Listede ✅ olanlar başlıkta işaretli.
- Önem: K kritik, Y yüksek, O orta, D düşük. KAPALI satırlarda efor "—".

| Madde | Durum | Kanıt (dosya:satır) | Kalan / not (en çok 25 kelime) | Önem (K/Y/O/D) | Efor (küçük/orta/büyük) | Para, şema ya da yeni bağımlılık mı (evet/hayır) |
| --- | --- | --- | --- | --- | --- | --- |
| 1.6-01 ✅ Mention: noktalı handle tek parça | KAPALI | `includes/social.php:378-394`; test `tests/php/social_guards_test.php:21-24` | Not: mention bildirimi yalnız `pro_social_profiles.handle` arıyor (`includes/social.php:417-419`); uzman olmayan hesaba bildirim gitmiyor. | O | — | hayır |
| 1.6-02 ✅ Beğeni/kaydetmede engel kontrolü | KAPALI | `api/social.php:377-382`; test `tests/php/social_guards_test.php:27` | — | O | — | hayır |
| 1.6-03 ✅ Takip bildirimi günde bir; askıdaki hesap takip edilemez | KAPALI | `api/social.php:368`, `408-417`; test `tests/php/social_guards_test.php:28-29` | — | O | — | hayır |
| 1.6-04 Yorum düzenleme yok | ACIK | `api/social.php:431-594` (düzenleme eylemi yok); `lib/features/social/comments_sheet.dart:516-531` | Ayrıca gönderi sahibi başkasının yorumunu yalnız sunucuda silebiliyor (`social.php:514`); uygulamada "Sil" yalnız kendi yorumunda (`comments_sheet.dart:522-524`). | O | orta | hayır |
| 1.6-05 ✅ Akıştan ve yorumdan engelleme, tek onay diyaloğu | KAPALI | `lib/features/social/block_actions.dart:27-61`; `lib/features/home/post_card.dart:138-140`; `comments_sheet.dart:247-262`; test `test/block_test.dart` | — | O | — | hayır |
| 1.6-06 Mention otomatik tamamlama, hashtag arama, trend yok | ACIK | `comments_sheet.dart:391-405` (düz TextField); `lib/features/social/hashtag_screen.dart:11-14` | Etikete dokununca sayfa açılıyor; öneri listesi, etiket arama ve trend etiketler yok. | O | orta | hayır |
| 1.6-07 Bildirim profile gidiyor; yorum beğenisi bildirimi yok; çift bildirim | ACIK | `api/social.php:425`, `485` (link `/pro/handle`); `541-561`; `486-495` | Üç sorun da duruyor: gönderi/yorum rotası yok, `like_comment` bildirimsiz, mention + yanıt ayrı ayrı gidiyor. | O | orta | hayır |
| 1.6-08 ✅ Engellenen profil gizli; engel sonrası listeler yenileniyor | KAPALI | `lib/features/social/pro_profile_screen.dart:362-370`; `block_actions.dart:17-23`; test `test/social_test.dart` (`profile-blocked-hidden`) | Gizleme istemcide; sunucu engellenen profilde gönderileri yine döndürüyor (`api/social.php:190-193`). | O | — | hayır |
| 1.6-09 Sayfalama yok | ACIK | `api/social.php:109`, `137`, `191`, `285`, `296`; `includes/social.php:266`; `api/reviews.php:66` | Sınırlar aynen duruyor (100/100/60/100/100/500/50); offset ya da imleç parametresi yok. | O | orta | hayır |
| 1.6-10 Profil gönderi sayısı ve toplam beğeni en çok 60 gönderiden | ACIK | `api/social.php:191`, `230-231` | `count($postRows)` ve `array_sum`; 60'tan fazla gönderisi olan hesapta sayılar eksik. | O | küçük | hayır |
| 1.6-11 "N yorum" yüklenen listeden; gizlenen üst yorumun yanıtları sayılıyor | ACIK | `comments_sheet.dart:267-274`; `api/admin/moderation.php:74-80` | Başlık liste + `repliesCount` topluyor; admin gizlemesi sayacı yalnız 1 düşürüyor, yanıtlar `comments_count`'ta kalıyor. | O | küçük | hayır |
| 1.6-12 Müşterinin paylaşımları profilde kalmıyor, `@uzman_N` 404 | KAPALI | `api/social.php:149-175`; `api/me.php:27-28`; `includes/social.php:144-179`; test `tests/php/handle_ownership_test.php:27-31` | Yan etki: uzman olmayan profilde "Yorumlar yüklenemedi" (`pro_profile_screen.dart:400` → `api/reviews.php:51-54` 404). | O | — | hayır |
| 1.6-13 Usta profilinde avatar yok | ACIK | `api/social.php:216-250` (avatar alanı yok); `pro_profile_screen.dart:229-239` (baş harf) | Takipçi listesinde `avatar_path` kullanılıyor (`social.php:323,334`); profil yanıtına eklenmemiş. | O | küçük | hayır |
| 1.6-14 `pro_showcase` fiyat menüsü kontrolsüz; hız sınırı yok; handle değişmiyor | KISMI | `api/pro_showcase.php:73-79`, `117-120`, `124`; `api/me.php:138-149` | Boyut sınırı, hız sınırı ve handle değişimi (me.php) geldi. Eski upsert yolu kalemleri şemasız saklıyor (`:115,139`), GET ham döndürüyor (`:51`). | D | küçük | hayır |
| 1.6-15 Herkese açık inceleme listesi müşteri ve iş kimliğini veriyor | ACIK | `includes/reviews.php:163-164`; `api/reviews.php:64-73` (oturumsuz erişim) | Ad maskeleniyor ama `reviewerUserId` ve `jobId` herkese dönüyor. | O | küçük | hayır |
| 1.6-16 Takipçi listesinde müşterinin tam adı ve avatarı | ACIK | `api/social.php:322-337`; `includes/social.php:272-286` | Yalnız kendi listesi dönüyor; tam ad ve avatar maskesiz. Bilinçli olabilir, karar gerekli. | D | küçük | hayır |
| 1.6-17 Silinmiş gönderinin yorumları id ile okunabiliyor | ACIK | `api/social.php:102-110` | `comments` sorgusu gönderinin `moderation_state`'ine bakmıyor (`comment_replies` bakıyor: `:133`). | D | küçük | hayır |
| 1.6-18 Engelleme: kimlik var/yok ayrımı; yöneticiler engellenebiliyor | ACIK | `api/social.php:605-609` | Olmayan id 404, olan id 200; rol kontrolü yok. | D | küçük | hayır |
| 1.6-19 Şikâyet: yarış, yeniden açılma, ayrıntı yalnız "Diğer", eksik nedenler, engel önerisi yok | ACIK | `api/report_content.php:62-84`; `database/schema.sql:514-529`; `includes/content-report.php:13`; `lib/features/moderation/report_sheet.dart:125`; `report_repository.dart:9-16` | Hepsi duruyor: unique indeks yok, yalnız OPEN kopya kontrolü, 6 neden, şikâyet sonrası engel/gizle önerisi yok. | O | orta | evet (şema: unique + neden ENUM) |
| 1.6-20 İnceleme şikâyeti demo modda hata | ACIK | `lib/features/moderation/report_repository.dart:20-26`, `74-76` | `kReportableTypes` içinde `JOB_REVIEW` yok; sunucu listesinde var (`includes/content-report.php:10`). | D | küçük | hayır |
| 1.6-21 Yorum silmede/engel kaldırmada onay yok; yorum hatasında yeniden dene yok; misafir menüleri | ACIK | `comments_sheet.dart:245`, `280-283`, `526-527`; `blocked_users_screen.dart:25-42`; `lib/features/feed/feed_screen.dart:523-525`, `549-552` | Dördü de duruyor; misafir yorum kutusunu ve "Şikâyet et"i görüp 401 alıyor. | D | küçük | hayır |
| 1.6-22 Yeni yanıtta handle boş; sabitleme kalkınca sıra dönmüyor | ACIK | `api/social.php:498`; `comments_sheet.dart:190-197` | `'handle' => null` dönüyor; sabit kaldırılınca liste id sırasına geri dizilmiyor. | D | küçük | hayır |
| 1.6-23 Gizli hesap yok; yorumlarda telefon / platform dışı iletişim filtresi yok | ACIK | `api/social.php:435`; `includes/social.php:22-34`; `includes/messaging.php:51` | Doğrulandı: yorum gövdesi maskelenmiyor (DM'de maske var). Gizli hesap kavramı yok. | O | büyük | evet (şema: gizli hesap) |
| 1.6-24 Usta kendi puan/yorumlarını kendi profilinde göremiyor; `canReview` kullanılmıyor | ACIK | `lib/features/profile/profile_screen.dart` (puan/inceleme bileşeni yok); `api/reviews.php:105`; `lib/features/jobs/jobs_screen.dart:232-236` | Profil sekmesinde puan yok, herkese açık profile bağlantı da yok. İstemci `canReview`'u okumuyor, kendi hesaplıyor. | D | küçük | hayır |
| 1.6-25 Performans: engel filtresi indeks kullanmıyor; profil grid `shrinkWrap` | ACIK | `includes/social.php:221-223`; `lib/features/social/video_grid.dart:31-33` | Kod aynı. Gerçek sorgu maliyeti ölçülemedi (sunucu/veri gerekir). | O | orta | hayır |
| 1.8-01 Usta "Hizmet talebi oluştur"u görüyor, sunucu reddediyor | KISMI | `api/leads.php:259-260` (artık kabul); `lib/app/router.dart:174`; `lib/features/requests/requests_screen.dart:32`; `api/pro_offers.php:98-108` | Liste tarifi eski: sunucu reddetmiyor. Yeni sorun: usta kendi talebini listede göremiyor, sunucu MASTER'a yalnız kendi tekliflerini döndürüyor. | Y | orta | hayır |
| 1.8-02 ✅ KYC'siz usta panelinde ham 403 | KAPALI | `requests_screen.dart:369-371`, `527-561`; test `test/pro_verification_needed_test.dart` | — | O | — | hayır |
| 1.8-03 Usta için "Tekliflerim" yok; atanan talepler düşüyor | KAPALI | `requests_screen.dart:360-364`, `401-467`; `api/pro_offers.php:42-77`; test `test/pro_mode_test.dart:128,200` | Atanan işler "İşlerim" sekmesinde. | O | — | hayır |
| 1.8-04 Sınırsız teklif; geri çekme, düzenleme, karşı teklif yok | KISMI | `api/pro_offers.php:262-272`, `167-185`; `lib/features/requests/pro_offer_screen.dart:139-144`; test `test/pro_mode_test.dart:164` | Tek bekleyen teklif ve geri çekme var. Düzenleme ve karşı teklif yok; teklif POST'unda hız sınırı yok (çek-yeniden ver döngüsü bildirim üretir). | O | orta | hayır |
| 1.8-05 ✅ Teklif fiyatına alt/üst sınır yok | KAPALI | `api/pro_offers.php:209-216`; test `tests/php/checkout_guards_test.php:31-34`, `test/offer_draft_test.dart` | — | O | — | hayır |
| 1.8-06 Teklif verirken talep kilitlenmiyor | KAPALI | `api/pro_offers.php:218-225` (FOR UPDATE), `276-293`; `api/checkout.php:69-77` | Bu yarış için ayrı test bulunamadı. | O | — | hayır |
| 1.8-07 Süresi dolan talepte teklifler kapanmıyor, bildirim gitmiyor | KISMI | `includes/leads.php:294-323`; `includes/notifications.php:127-133` | Teklifler EXPIRED oluyor, teklif veren ustalara bildirim gidiyor. Talep sahibine bildirim yok; cron yok, biri liste açınca çalışıyor. | O | küçük | hayır |
| 1.8-08 DRAFT yayınlanamıyor/iptal edilemiyor; talep düzenleme yok | KISMI | `api/leads.php:225-250`, `183-186`, `252-254`; `lib/features/requests/lead_models.dart:91`, `230` | Sunucuda publish ve taslak iptali var. Uygulamada yayınla düğmesi yok, `canCancel` yalnız açık talep; düzenleme eylemi yok. | D | orta | hayır |
| 1.8-09 ✅ Kapanmış talebin teklif sayfasında boş form | KAPALI | `pro_offer_screen.dart:104-115`, `153-156`, `83-88`; test `test/lead_state_of_test.dart` | — | O | — | hayır |
| 1.8-10 Kabul butonu kapalı talepte / reddedilmiş teklifte aktif | KAPALI | `lib/features/requests/offer_models.dart:56-57`; `offers_screen.dart:143-152`, `212-216`; test `test/pro_mode_test.dart:187` | — | O | — | hayır |
| 1.8-11 ✅ Talep oluşturmada idempotency yok | KAPALI | `api/leads.php:262-278`, `350-359`; `database/migrations/2026_12_19_lead_idempotency.sql`; `lib/features/requests/request_form_screen.dart:83`; test `tests/php/request_races_test.php:19-23` | — | O | — | hayır |
| 1.8-12 Talep listesinde sayfalama yok (100); adres alanı yok, telefon maskeli | ACIK | `api/leads.php:118`, `331-349` (`:338` sabit maske); `includes/escrow-jobs.php:33`; `api/escrow_jobs.php:205,216,228` | Sayfalama ve adres alanı yok. Düzeltme: usta işte müşteriye DM yazabiliyor (`jobs_screen.dart:350-357`). | D | orta | evet (şema: adres sütunu) |
| 1.9-01 ✅ 3DS iptal edilse de talep "kabul edildi" | KAPALI | `lib/features/requests/offers_screen.dart:52-78`; `lib/features/payments/payment_return.dart:31-40`; test `test/payment_result_test.dart` | Talep sunucuda 2 saat kilitli kalıyor (`paytr_callback.php:263`), mesaj "30 dakika" diyor; açılması `scripts/expire-pending-payments.php` cron'una bağlı. | O | — | evet (para) |
| 1.9-02 Kabulde talebin süresi kontrol edilmiyor | KAPALI | `api/checkout.php:88-91` | Ayrı test bulunamadı. | O | — | evet (para) |
| 1.9-03 Sağlayıcı çağrısı DB işlemi içinde | KISMI | `api/checkout.php:43`, `154`, `225-239`; `includes/payments/paytr_callback.php:73-75` | Çağrı hâlâ işlem içinde (satır kilidi altında HTTP). PayTR'de çekim commit sonrası dönen URL ile olur; kayıtsız çekim yolu görünmüyor. Canlı davranış doğrulanamadı. | O | orta | evet (para) |
| 1.9-04 ✅ `subMerchantId` karşılaştırılmıyor; usta durumu tekrar kontrol edilmiyor | KAPALI | `api/checkout.php:108-124`; test `tests/php/checkout_guards_test.php:23-28` | — | Y | — | evet (para) |
| 1.9-05 Müşteri itirazdan serbest bırakınca itiraz açık kalıyor | KISMI | `api/escrow_jobs.php:374-379`; `lib/features/jobs/job_models.dart:253-260`, `486-493` | Kayıt RESOLVED_PRO oluyor. Zaman çizelgesi karar satırı yok diye "Karar bekleniyor" diyor; `decisionNote` ekranda gösterilmiyor. | D | küçük | hayır |
| 1.9-06 ✅ Onay HELD'den çıkarmıyor; "aktarıldı" deniyor | KAPALI | `api/escrow_jobs.php:370-373`; `lib/features/jobs/jobs_screen.dart:136-138`; test `tests/php/escrow_jobs_test.php:56` | — | Y | — | evet (para) |
| 1.9-07 Hasar kanıtı sınırı yok; karar sonrası yükleme; 5'lik sınır ortak | KISMI | `api/upload_document.php:63-80`, `120-130`; `lib/features/jobs/dispute_screen.dart:468-469`, `499` | Sunucu kişi başı 5 ve karar sonrası kapalı. İstemci hâlâ toplamdan sayıyor: müşteri 5 yüklediyse ustada ekle düğmesi çıkmıyor. | Y | küçük | hayır |
| 1.9-08 VKN için checksum yok | KAPALI | `includes/payout.php:57-75`, `81-88`; `lib/features/pro_onboarding/payout_profile.dart:81-85`; test `tests/php/payout_test.php:40,120` | — | O | — | evet (para) |
| 1.9-09 ✅ Makbuz yok; işlem kimliği, ödeme tarihi, hizmet bedeli faturası | KISMI | `api/escrow_jobs.php:55-97`; `lib/features/jobs/receipt.dart:175-188`; `jobs_screen.dart:339-349`; test `test/receipt_test.dart` | Makbuz, işlem no ve ödeme tarihi var. Hizmet bedeli faturası (e-fatura/e-arşiv) hiçbir yerde üretilmiyor ya da gösterilmiyor. | O | büyük | evet (para + yeni entegrasyon) |
| 1.9-10 ✅ Ön bilgilendirmenin işleme özgü kopyası tutulmuyor | KAPALI | `api/checkout.php:200-206`; `includes/consent.php:225-255`; `receipt.dart:193-240`; test `tests/php/checkout_agreement_test.php` | 2026_12_26 öncesi işlerde kopya yok (`escrow_jobs.php:90`). | Y | — | evet (para) |
| 1.9-11 İadeli iş değerlendirilemiyor; karar sonrası itiraz detayı görünmüyor | KISMI | `includes/reviews.php:19`; `jobs_screen.dart:232-236`, `296-307`; test `tests/php/reviews_test.php:57-60` | Değerlendirme açık. "İtiraz detayı" düğmesi yalnız DISPUTED durumunda; karardan sonra yalnız bildirim bağlantısından ulaşılıyor. | O | küçük | hayır |
| 1.9-12 Değerlendirme düzenlenemiyor; usta yanıtı tek; bildirim tipi JOB_STATUS | KISMI | `api/reviews.php:176-223`, `164`, `247`, `257`; `includes/reviews.php:111-113`; `jobs_screen.dart:155-199`; test `tests/php/reviews_test.php:61-65` | Düzenleme (30 gün) ve silme var. Usta yanıtı hâlâ tek seferlik; bildirim tipi hâlâ `JOB_STATUS`. | D | küçük | evet (şema: yeni bildirim tipi gerekirse) |
| 1.9-13 %88/%12 hesabında 1 kuruş sapma | KAPALI | `lib/core/ustanomi_domain.dart:236-240`; `includes/payments/checkout_intent.php:54-58`; test `test/ustanomi_domain_test.dart` | — | D | — | evet (para) |
| 1.9-14 Bildirimler: REFUNDED, süre dolumu, 3DS; hepsi `/jobs`'a gidiyor | KISMI | `includes/admin-money.php:209-232`; `includes/notifications.php:106-112`, `143-171`, `182-198`; `paytr_callback.php:229-251`, `206-226` | Karar bildirimi iki admin ucundan gidiyor, itiraz ekranını açıyor. Ödeme başarısı/başarısızlığı müşteriye bildirilmiyor; kabul/başladı/onay hâlâ `/jobs`. | D | küçük | evet (para: PayTR callback) |
| 1.9-15 Bildirimden açılan itiraz, iş ilk 100'de değilse "bulunamadı" | KAPALI | `api/escrow_jobs.php:141-167`; `lib/features/jobs/dispute_screen.dart:63-66`; `job_models.dart:418-433` | Bu durum için ayrı test bulunamadı. | D | — | hayır |
| 1.9-16 Onay/başlat butonları işlem sürerken kilitlenmiyor | KAPALI | `jobs_screen.dart:108-114`, `127`, `145-147`, `371-372` | — | D | — | hayır |
| 1.9-17 Geçersiz geçiş dahil her hata 403 | KISMI | `api/escrow_jobs.php:357-362` (409 geldi); `:345-347`, `:340-342`, `:432`, `:474` | `can_transition_escrow` reddi ve "iş bulunamadı" genel catch'ten hâlâ 403; `dispute_reply` hataları da 403. | D | küçük | evet (para: escrow_jobs.php) |
| 1.9-18 İş tarihleri UTC okunmuyor | KAPALI | `job_models.dart:72-77`, `83`; `lib/features/messages/messages_models.dart:229-237`; test `test/server_time_test.dart` | Sunucunun UTC çalıştığı varsayılıyor (`NOW()`); sunucu ayarı koddan doğrulanamaz. | D | — | hayır |
| 1.9-19 KYC belgesinde kamera/PDF yok, 5 MB ön kontrolü yok | ACIK | `lib/features/pro_onboarding/kyc_documents_repository.dart:63-69` | Yalnız galeri; boyut kontrolü yok. Sunucu PDF kabul ediyor (`api/upload_document.php:107`). | D | orta | evet (bağımlılık: dosya seçici) |
| 1.9-20 Metin uzunluğu istemcide UTF-16, sunucuda karakter | ACIK | `job_models.dart:232`, `247`; `includes/escrow-jobs.php:144-146` | `String.length` kullanılıyor; emoji içeren metinde sınırlar sunucuyla ayrışıyor. | D | küçük | hayır |
| 1.9-21 LEAD_PHOTO sınırı yarışta aşılıyor; DAMAGE_REPORT işsiz kabul | KAPALI | `api/upload_document.php:66-68`, `120-141`; test `tests/php/request_races_test.php:27-34` | — | D | — | hayır |
| 1.10-01 "Mesaj gönder" mevcut sohbeti açmıyor; misafir kontrolü yok | KISMI | `lib/app/router.dart:66-69`, `271-277`; `lib/features/messages/chat_screen.dart:100`, `117-122`; `pro_profile_screen.dart:331` | Misafir girişe yönleniyor. `/messages/new/:id` iş parçacığı kodu olmadan açılıyor; eski mesajlar yüklenmiyor, boş sohbet görünüyor. | O | küçük | hayır |
| 1.10-02 Gelen kutusu 50, sohbet son 100; eskiler yüklenemiyor | KISMI | `api/dm_chat_escrow.php:222-234`, `155`; `chat_screen.dart:148-174`, `594-599`; test `tests/php/dm_guards_test.php:18-19` | Sohbette eski mesajlar sayfalanıyor. Gelen kutusu 100 iş parçacığıyla sınırlı, sayfalama yok. | D | küçük | hayır |
| 1.10-03 Gönderim ile yoklama yarışı, çift mesaj | KAPALI | `chat_screen.dart:241-252`, `187-189` | Ayrı test bulunamadı. | O | — | hayır |
| 1.10-04 Yoklama arka planda da çalışıyor | KAPALI | `chat_screen.dart:78-83`, `178-183`; `lib/features/messages/inbox_badges.dart:31-34` | Ayrı test bulunamadı. | O | — | hayır |
| 1.10-05 Fotoğraf gönderiminde balon "saat"te kalıyor | KAPALI | `chat_screen.dart:260-270` (`on Object`) | — | O | — | hayır |
| 1.10-06 Bildirim ekranı ve mesaj isteklerinde yeniden dene yok; "tümünü okundu" hata yakalamıyor | KAPALI | `lib/features/messages/notifications_screen.dart:139-148`, `155-163`; `inbox_screen.dart:283-290`; test `test/messaging_test.dart` | — | O | — | hayır |
| 1.10-07 Engellenen kişiyle sohbet bağlantıyla açılıyor | KAPALI | `api/dm_chat_escrow.php:218-221`; test `tests/php/dm_guards_test.php:20` | — | D | — | hayır |
| 1.10-08 Proforma üst sınırı yok; işlem dışı ekleme; okundu geleceğe atılıyor | KAPALI | `api/dm_chat_escrow.php:395-398`, `402-434`, `262-266`; test `tests/php/dm_guards_test.php:21-23` | — | D | — | hayır |
| 1.10-09 Her DM ayrıca bildirim açıyor | KAPALI | `api/dm_chat_escrow.php:440-449`; test `tests/php/dm_guards_test.php:24` | Sohbet başına tek okunmamış bildirim. | D | — | hayır |
| 1.10-10 Bildirim tercihlerinde yeniden dene yok; sunucunun `mutable` listesi yok sayılıyor | ACIK | `lib/features/settings/notification_prefs.dart:214-219`, `31-32`, `42`; `api/notifications.php:49` | Hata durumunda yalnız metin; liste istemcideki sabit `kMutableNotifTypes`'tan geliyor. | D | küçük | hayır |
| 1.10-11 Sekme rotaları `push` ile açılıyor | KAPALI | `notifications_screen.dart:108-123` | Sekmeler `context.go` ile açılıyor. | D | — | hayır |
| 1.11-01 Profil sayacı ustada yanlış; KYC'siz ustada 403 ve "0/0" | KAPALI | `lib/features/profile/profile_screen.dart:451-455`, `509-519`; test `test/profile_account_panel_test.dart` | Kutu artık "Açık talepler" diye adlandırılmış; doğrulanmamış ustada istek atılmıyor. | O | — | hayır |
| 1.11-02 Profil sekmelerinde yeniden dene ve aşağı çekip yenileme yok | ACIK | `profile_screen.dart:50-53`, `77-80`, `109-112` (dosyada `RefreshIndicator` yok) | Üç sekmede de hata yalnız metin. | D | küçük | hayır |
| 1.11-03 Ayarlar'da canlı yayın olmadan "Canlı yayın hediyeleri" | KISMI | `lib/features/settings/settings_screen.dart:56-57`; `lib/features/live/live_gifts.dart:12`, `152` | Giriş "Hediyeler ve seviyeler" oldu. Sayfa metni hâlâ "canlı yayında her zaman" diyor; uygulamada canlı yayın ekranı yok. | D | küçük | hayır |
| 1.11-04 Destek yalnız e-postayı kopyalıyor (`mailto` yok) | ACIK | `settings_screen.dart:68-69`, `101-106`; `flutter_app/pubspec.yaml` (`url_launcher` yok) | `docs/PLAN.md:37` de bağımlılık kararını bekliyor. | D | küçük | evet (bağımlılık: url_launcher) |

### En önemli açıklar

1. **1.8-01 (KISMI, Y)** — Usta hesabıyla talep açan kişi talebini hiçbir listede göremiyor ve gelen teklifleri açamıyor; "yeni teklif" bildirimi boş "Henüz teklif yok" ekranına düşüyor, teklif kabul edilemiyor.
2. **1.9-07 (KISMI, Y)** — Müşteri itirazda 5 fotoğraf yüklediyse ustanın ekranında "kanıt ekle" düğmesi hiç çıkmıyor; usta para kararı verilirken kendi kanıtını sunamıyor (sunucu izin verdiği halde).
3. **1.6-23 (ACIK, O)** — Yorumlara telefon numarası yazılabiliyor (DM'de maskeleniyor, yorumda maskelenmiyor); taraflar güvenli havuzu atlayıp uygulama dışında anlaşabiliyor.
4. **1.6-15 (ACIK, O)** — Bir uzmanın inceleme listesini açan herkes (oturumsuz dahil) yorum yapan müşterinin kullanıcı kimliğini ve iş kimliğini alıyor; ad maskesi bu yüzden eksik kalıyor.
5. **1.10-01 (KISMI, O)** — Profilden ya da iş kartından "Mesaj gönder"e basan kullanıcı, o kişiyle eski yazışması olsa bile boş bir sohbet görüyor; önceki mesajlar ancak gelen kutusundan açınca geliyor.

### Liste dışı bulgular (incelenen bölümlerde görüldü, EKSIKLER'de yok)

- **İş başlamadan itiraz açılamıyor (Y, para etkili).** Sunucu ve iş kartı, ödenmiş ama başlamamış işte "İtiraz et"e izin veriyor (`includes/escrow-jobs.php:66`, `lib/features/jobs/job_models.dart:183`), fakat itiraz ekranı formu yalnız `WORK_IN_PROGRESS` için gösteriyor (`lib/features/jobs/dispute_screen.dart:93`); müşteri "Bu iş için açık bir itiraz yok." görüyor. Usta işi hiç başlatmazsa müşteri parasını uygulamadan geri isteyemiyor. Aynı satır hesap rolüne (`isPro`) baktığı için müşteri olarak iş veren usta da form açamıyor.
- **Uzman olmayan hesabın herkese açık profili** her açılışta "Yorumlar yüklenemedi" gösteriyor: `pro_profile_screen.dart:400` koşulsuz `ReviewsSection` çağırıyor, `api/reviews.php:51-54` pro satırı yoksa 404 dönüyor.
- **Uzman olmayan hesaba mention bildirimi gitmiyor:** `includes/social.php:417-419` yalnız `pro_social_profiles.handle` arıyor; handle artık her hesapta `users.handle`'da.
- **3DS sonrası mesaj/gerçek süre uyumsuz:** istemci "30 dakika içinde … teklifler yeniden açılır" diyor (`payment_return.dart:39-40`), sunucu bekleme süresi 2 saat (`includes/payments/paytr_callback.php:263`).

### Listenin tarifinin yanlış ya da eskimiş olduğu yerler

- **1.6-04:** "sahibi başkasının yorumunu silebiliyor ✅" yalnız sunucu için doğru; uygulama menüsünde bu seçenek yok.
- **1.8-01:** "sunucu reddediyor" artık doğru değil; sunucu her hesaptan talep kabul ediyor. Sorun yer değiştirdi (usta kendi talebini/tekliflerini göremiyor).
- **1.8-12:** "usta müşteriye ulaşamıyor" kısmen yanlış; iş kartında "Müşteriye yaz" var, ödeme havuza girince iletişim maskesi kalkıyor.
- **1.9-09 (✅ işaretli):** makbuz var ama maddedeki "hizmet bedeli faturası" kısmı karşılanmamış.
- **1.10-02:** gelen kutusu sınırı 50 değil 100.
- **1.11-01:** sayaç "yanlış" değil artık; kutu "Açık talepler" olarak yeniden adlandırılmış ve pazardaki açık talepleri saydığını söylüyor.

### Sayım

| Durum | Adet |
| --- | --- |
| KAPALI | 33 |
| KISMI | 16 |
| ACIK | 24 |
| DOGRULANAMADI | 0 |
| Toplam | 73 |

Doğrulanamayan alt noktalar ilgili satırların notunda: 1.6-25 (sorgu maliyeti), 1.9-03 (gerçek sağlayıcıyla davranış), 1.9-01 (cron'un sunucuda kurulu olup olmadığı), 1.9-18 (sunucu saat dilimi).


## Bölüm 2–3 — Yönetim paneli, test ve kalite

### Denetim 2: Yönetim paneli (2.1-2.10) ve Test/Kalite (3)

Kaynak: `C:\Projeler\ustanomi-merge` (main, `87b036b`), salt-okunur. Tarih: 3 Aralık 2026.
Kısaltmalar: `app` = `admin/admin-app.js`, `live` = `admin/admin-live-data.js`, `dom` = `admin/admin-domain.js`, `sec` = `includes/admin-security.php`, `money` = `includes/admin-money.php`; `x.php` = `api/admin/x.php`.
Çalıştırılanlar (depo değişmedi, `git status` temiz): `node --test tests/*.test.mjs` = 56 geçti / 1 düştü (yalnız `brand-assets`, bu kopyada `node_modules` yok); `biome check admin/ tests/` (yerel 2.6.9) = çıkış 0. PHP ve DB+HTTP testleri çalıştırılmadı; CI sonucu görülmedi.
Önem sütunu listedeki harftir; değiştirdiğim yerde "(listede X)" yazar.

| Madde | Durum | Kanıt (dosya:satır) | Kalan / not (en çok 25 kelime) | Önem (K/Y/O/D) | Efor (küçük/orta/büyük) | Para, şema ya da yeni bağımlılık mı (evet/hayır) |
|---|---|---|---|---|---|---|
| 2.1-1 `Idempotency-Key` gönderilmiyor | KAPALI | app:1584-1596 (her POST'ta `crypto.randomUUID()`); sunucu sec:188-194 | Başlığı doğrulayan panel testi yok; DB testleri kendi başlığını yolluyor. | Y | - | hayır |
| 2.1-2 Self-dealing reddinin denetim kaydı kayboluyor | KAPALI | sec:221-228 (önce `rollBack`, sonra `admin_audit`); test `tests/php/admin_money_test.php:40` | Test yalnız kaynak sırasına bakıyor (metin), davranışı ölçmüyor. | Y | - | hayır |
| 2.1-3 Listeler sayfalama kullanmıyor, ilk 50 | ACIK | live:344, live:365, live:437 (`page`/`limit` yok); sec:515-518 (varsayılan 50); escrow.php:34 | En yeni 50 kullanıcı/iş/denetim satırı dışındakilere panelden ulaşılamıyor; eski işe çöz/iade talebi açılamıyor. | Y (listede O) | orta | hayır |
| 2.1-4 Yükleniyor/boş/hata durumu yok | ACIK | app:816-831 (`placeholder` yok), app:1611-1620 (hata yalnız toast) | Yalnız gösterge paneli listeleri ve işletme sayfasında boş durum var (app:733, 813, 2656-2676). | O | küçük | hayır |
| 2.1-5 Düğmeler yetkisiz role de görünüyor | KISMI | Açık: app:886-891, 1034-1037, 1086-1089, 1539-1542, 1934, 2042, 2093. Gizlenen: app:1198, 1302, 1743, 2395, 2748 | `me` izinleri hâlâ okunmuyor (app:641-656); panel aynı politika dosyasını kullandığı için sonuç eşdeğer. | O | küçük | hayır |
| 2.1-6 Self-dealing kontrolü olmayan işlemler | ACIK | users.php:135-191, 238-277; moderation.php:47-115; live.php:77-100 (hiçbirinde `admin_assert_not_party` yok) | Bağlı hesabı olan yönetici kendi hesabının askısını kaldırabilir, kendi şikâyetini kapatabilir. | O | küçük | hayır |
| 2.1-7 Hassas okumalar denetime yazılmıyor | ACIK | moderation.php:12-41 (DM metni satır 21); users.php:88-104; escrow.php:65-76; finance.php:71-83 | Belge, kapalı zarf, banka dosyası okumaları artık yazılıyor (kyc.php:67, disputes.php:94, tenders.php:34, finance.php:129). | O | küçük | evet (escrow/finans dosyaları) |
| 2.1-8 Hız sınırı yalnız giriş/TOTP | ACIK | users.php:193-215; finance.php:138-158; audit.php:44-68 (tam tablo); sınır yalnız auth.php:31, 71 | `includes/rate-limit.php` var ama panel uçlarında kullanılmıyor. | O | küçük | evet (finance.php) |
| 2.1-9 CSP/HSTS yok, giriş satır içi betik | ACIK | `.htaccess`:8-13 (CSP/HSTS yok); `admin/login.html`:45-99 | CSP yalnız API yanıtlarında (sec:449). | O | orta | hayır |
| 2.1-10 Global hata yakalayıcı yok | KISMI | `set_exception_handler` hiçbir yerde yok; `includes/pdo-security-bootstrap.php`:9; admins.php:66-71 (artık yalnız 23000) | Yakalanmamış hata hâlâ boş 500; panel "HTTP 500" gösteriyor (app:1598-1605). | O | küçük | hayır |
| 2.1-11 Tarihler ham UTC | ACIK | app:979, 1188, 1422, 2123, 2692 (dönüşüm yok) | Yalnız akış sayfası başlığı "UTC" diyor (`admin/index.html`:315). | O | küçük | hayır |
| 2.1-12 Tablolar telefonda yatay kayıyor | ACIK | app:822-829 (`fitColumns`, sabit genişlik, `responsiveLayout` yok); `admin/admin.css`:678-719 | Koddan çıkarım; tarayıcıda ölçülmedi. Tablo sayısı artık 22. | O | orta | hayır |
| 2.1-13 Modal erişilebilirliği | ACIK | `admin/index.html`:352 (`aria-labelledby` yok); app:626-639 (Esc, odak tuzağı, odak iadesi yok) | Odak yalnız gerekçe ve işletme modalında taşınıyor (app:1651, 2802). | O | küçük | hayır |
| 2.1-14 Ham enum ve hata kodları | KISMI | Ham: app:1028, 1080, 1123, 1128, 1712, 1722, 1724; hata kodu app:1605 | Rol, uyuşmazlık kararı, paket durumu, yönetici hataları Türkçeleşti (app:660, 1162, 1889, 2315). | D | küçük | hayır |
| 2.1-15 Maskeli değer yeniden maskeleniyor | ACIK | app:841-842, 1020-1021; kyc.php:33, 35; dom:52-62 | Sunucunun maskeli telefonu "****", TCKN'si "***********" oluyor. | D | küçük | hayır |
| 2.1-16 Odak outline, aria-current, etiket, grafik alternatifi, renk | KISMI | `admin/admin.css`:411-414; app:668-680; `admin/index.html`:91, 73 | Hediye grafiği etiketli çubuk oldu (app:799-813); durumlar metinli. Kalan: outline, `aria-current`, arama etiketi, ciro grafiği. | D | küçük | hayır |
| 2.1-17 Modal başlığında çift kaçış | KISMI | app:1748 (`esc()` + app:627 `textContent`) | Yalnız moderasyon başlığında kaldı; değer enum olduğu için görünür etkisi yok. | D | küçük | hayır |
| 2.1-18 `loadLiveData` yorumu yanlış | ACIK | live:468-471 (yorum) ile live:473, 485 (boş veriden kuruyor) | Yalnız yorum düzeltmesi. | D | küçük | hayır |
| 2.2-1 ✅ Yönetici ekleme/rol/aktif/2FA sıfırlama | KAPALI | app:2394-2552; admins.php:36-150; test `tests/admin-imports.test.mjs`:58-80 | admins.php için HTTP davranış testi yok (test metin arıyor). | Y | - | hayır |
| 2.2-2 Çerez `path=/`, aynı köken | ACIK | sec:61-68; CSRF'yi veren uç auth.php:10-18 | Yol kısıtlamak çözmez (`__Host-` zaten `/` ister); gerçek çözüm paneli ayrı kökene taşımak. | Y | büyük | hayır |
| 2.2-3 TOTP tekrar kullanım | KAPALI | auth.php:80-84, 92-93; sec:396-408; `database/schema.sql`:464; test `tests/php/admin_hardening_test.php`:23-27 | Tekrar reddi HTTP üzerinden test edilmiyor (birim + metin). | O | - | hayır |
| 2.2-4 E-postayı bilen 15 dk kilitliyor | ACIK | auth.php:42-51 (kilitliyken de sayaç artıyor), auth.php:92 (yalnız başarıda sıfır); sec:290-305 | Tek FINANCE/SUPER_ADMIN sürekli kilitli tutulabilir. | O | orta | hayır |
| 2.2-5 `X-Forwarded-Proto` yok sayılıyor | ACIK | sec:52-59 | Proxy arkasında çerez `Secure` ve `__Host-` olmadan çıkar. | O | küçük | hayır |
| 2.2-6 Hareketsizlik uyarısı yok, çıkış beklenmiyor | ACIK | app:2563-2574 (`fetch` beklenmeden yönlendirme); panelde zamanlayıcı yok; auth.php:17 kullanılmıyor | 401'de artık bilgi verip girişe dönüyor (app:1600-1603). | O | küçük | hayır |
| 2.2-7 TOTP 429 / NO_PENDING_LOGIN mesajsız | ACIK | auth.php:69, 73 (mesaj yok); `admin/login.html`:90-92, 33-39 (geri dön yok) | 429 oturumu iptal ediyor; ekran "kod hatalı" demeye devam ediyor. | O | küçük | hayır |
| 2.2-8 `?preview=1` herkese açık | ACIK | app:42-43, 49 (`?role=`), 81-161 (ad, e-posta, TCKN/IBAN), 567-600, 1404 | Önizlemede karar "onaya gönderildi" diye başarı gösteriyor. | O | küçük | hayır |
| 2.2-9 Komisyonu tek SUPER_ADMIN değiştiriyor | ACIK | settings.php:14-16, 70-97 (iptal/ikinci onay yok); `includes/admin-rbac-policy.json`:32 | İleri tarihli sürüm silinemiyor; yalnız yeni sürüm eklenebiliyor. | O | orta | evet (onay için şema) |
| 2.2-10 Gerekçe / son SUPER_ADMIN / sıfırlama | KISMI | Kapanan: admins.php:26, 99-101, 120-122, 134-150. Açık: şifre sıfırlama ucu yok | Şifresini unutan yönetici için yol yok (yalnız 2FA sıfırlama var). | D | küçük | hayır |
| 2.2-11 Giriş: düğme, one-time-code, kilit mesajı | ACIK | `admin/login.html`:30, 36, 55-77; auth.php:41-52 | Üçü de aynı. | D | küçük | hayır |
| 2.2-12 `bootstrapAuth` ağ hatasında boş sayfa | ACIK | app:653-655, 2872 | Hata mesajı ya da tekrar dene yok. | D | küçük | hayır |
| 2.2-13 Başarısız giriş denetim son satırını kilitliyor | ACIK | sec:251 (`FOR UPDATE`), çağrı auth.php:43, 86 | Hash zinciri tasarımının sonucu; yük altında serileşme. | D | orta | hayır |
| 2.2-14 CSRF reddi, hareketsizlik iptali, TOTP eksikliği denetimsiz | ACIK | sec:181-186; sec:127-131; auth.php:54-56 | Üçünde de `admin_audit` çağrısı yok. | D | küçük | hayır |
| 2.3-1 KPI yüklenmezse "NaN ₺"/"undefined" | ACIK | app:689-710; live:490 (`kpis: {}`); dom:29-37 | Gösterge ucu hata verirse kartlar "NaN,NaN ₺" ve "undefined / undefined" yazar. | O | küçük | hayır |
| 2.3-2 KPI iadesiz, grafik iadeli; ciro HELD/PENDING dahil | ACIK | dashboard.php:20-21 (yalnız iade hariç) ile dashboard.php:36-42 (filtre yok) | KPI tarafı testli (`tests/php_db/g7_dashboard_revenue_test.php`); grafik ve PENDING/FAILED aynı. | O | küçük | hayır |
| 2.3-3 "Son 24 saat" etiketi, UTC takvim günü | ACIK | app:689; dashboard.php:20 (`CURDATE()`) | Etiket düzeltmesi yeter. | O | küçük | hayır |
| 2.3-4 Hediye grafiği son 500 kayıttan | ACIK | app:801; live.php:29 (`LIMIT 500`), live.php:51 (`split_report`); live:400-407 | Sunucu raporu hâlâ okunmuyor. | O | küçük | hayır |
| 2.3-5 Çift onay, boş gün, MM-DD, sabit %85/%15, istemci KPI | KISMI | Kapanan: dom:547-553. Açık: app:763; `admin/index.html`:78; dom:406-441 | `computeDashboardKpis` panelde kullanılmıyor, yalnız testte; sunucudan farklı tanım. | D | küçük | hayır |
| 2.4-1 ✅ KVKK kuyruğu sunucudan | KAPALI | live:343-350; app:962-971; users.php:106-124; test `tests/admin-live-data.test.mjs`:110-128 | "Bekleyen iş" sayacı hâlâ ilk 50 kullanıcıdan sayıyor (dom:555-556). | Y | - | hayır |
| 2.4-2 ✅ `process_deletion` talepsiz anonimleştirme, temizlik | KISMI | Kapanan: users.php:255-260; `includes/account-deletion.php`:97-98, 114, 258, 267-269. Açık: `admin_user_notes` silinmiyor (dosyada geçmiyor) | Yönetici notları silinen hesap için kalıyor. Test yalnız metin arıyor (`tests/php/account_deletion_test.php`:200-202). | O | küçük | hayır |
| 2.4-3 Arama yüklü 50'de; detay ve notlar | ACIK | app:834-838; live:344 (`q` yok); app:905-919; live:21-23 | Sunucu arama ve detay veriyor (users.php:56-60, 88-104), panel çağırmıyor; "Havuz durumları" hep "Yok". | O | orta | hayır |
| 2.4-4 Rozet, kişisel veri, detay ekranı yok | ACIK | Uçlar users.php:88, 157, 193; app'te çağrı yok | Üç uç da arayüzsüz. | O | orta | hayır |
| 2.4-5 Not kaydetmede yetki kontrolü yok | ACIK | app:911-912, 943-951 (`hasPerm("users.note")` yok); politika satır 7 | FINANCE düğmeyi görüp 403 alıyor. | O | küçük | hayır |
| 2.4-6 Rozet müşteriye, tekrar askı, LIKE, etiket | ACIK | users.php:157-176; users.php:135-155; users.php:57-59; app:886 | Dördü de aynı; işletme araması kaçırıyor (business.php:41) ama kullanıcı araması kaçırmıyor. | D | küçük | hayır |
| 2.5-1 KYC onayı tek tık, gerekçesiz | ACIK | app:1042-1047 (onayda `reasonTitle` boş), app:1685-1697; kyc.php:87 | Yanlış tıklama ustayı doğrular; geri alma ucu yok. | O | küçük | hayır |
| 2.5-2 Belge görüntüleme yok; yalnız bekleyenler, 200 | ACIK | app:1023-1060 (belge bağlantısı yok); live:356 (durum yok); kyc.php:22 | Sunucu belge ve durum filtresi veriyor (kyc.php:14-17, 48-74); panel kullanmıyor. | O | küçük | hayır |
| 2.5-3 KYC belgesinde CSP, PDF görüntüleyici | DOGRULANAMADI | kyc.php:6, 68-72; sec:449 (`default-src 'none'` belge yanıtına da gidiyor) | Tarayıcı gerekir. Aynı başlık uyuşmazlık kanıtında da var (disputes.php:9, 95-99). | D | küçük | hayır |
| 2.6-1 Yalnız açık şikâyetler; geri alma yok; 200 | ACIK | live:414; moderation.php:30, 52 (geri alma kararı yok) | Sunucu durum filtresi veriyor (moderation.php:14-17); panel yalnız OPEN istiyor. | O | orta | hayır |
| 2.6-2 Sil onayı, gizli yorum, uyar, `ended_at` | ACIK | app:1759, 1775-1791; moderation.php:62, 75; moderation.php:67; moderation.php:100 | live.php:90 `ended_at` yazıyor, moderasyon yolu yazmıyor. | D | küçük | hayır |
| 2.7-1 ✅ İhale teklifleri | KAPALI | app:1472-1509; tenders.php:23-36 (her açılış denetimde); test `tests/admin-live-data.test.mjs`:77-91 | - | Y | - | hayır |
| 2.7-2 ✅ Uyuşmazlık kararı, kanıt, geçmiş | KAPALI | app:1299-1431; disputes.php:30-113; test `tests/admin-live-data.test.mjs`:131-195 | Uçtan uca testi (`tests/php_db/dispute_four_eyes_test.php`) CI'da atlanıyor (bkz. 3-1). | Y | - | evet |
| 2.7-3 Escrow düğmeleri, reddetme, 1200 bps, geçmiş, çoklu onay, tutar, talep eden | KISMI | Kapanan: escrow.php:201-204; money:64-66. Açık: app:1085-1086, 1133-1148 (reddet yok), 1065, 1078; escrow.php:80-84; live:68 | Sunucu reddi destekliyor (escrow.php:264-270, disputes.php:127-146) ama düğme yok: yanlış talep işi kilitler. | Y (listede O) | orta | evet |
| 2.7-4 Canlı yayın: "Durdur", şüpheli ucu | ACIK | app:1538-1539; live.php:18; live.php:54-68 çağrılmıyor (app:1512-1514) | Döngü kontrolü yalnız son 500 hediyeden yapılıyor. | O | küçük | hayır |
| 2.7-5 Onayda iş silinmişse 500 | KAPALI | escrow.php:255-261, 286-288; money:88-93; `database/schema.sql`:591 (`ON DELETE RESTRICT`) | Bu yol için test yok. | D | - | evet |
| 2.8-1 Ödeme paketi oluşturma/onay/liste | KAPALI | app:1828-1842, 1896-1944, 2039-2075; finance.php:167-262; test `tests/php_db/payout_paid_test.php` (CI'da koşar) | Paket oluşturma ve onay adımı HTTP testinde yok (test satırları doğrudan ekliyor). | Y | - | evet |
| 2.8-2 Paket reddetme/iptal yok | KISMI | finance.php:230-262 (PENDING için ret yok); finance.php:267-325 (yalnız onaylıdan, tüm kalemler "geri döndü" ile) | Yanlış paket ancak ikinci yönetici onaylayıp sahte banka referansıyla iptal edilebilir. | O | küçük | evet |
| 2.8-3 CSV tarayıcıda, tırnaksız, formül koruması | ACIK | app:1802-1816, 1872-1885; dom:477-480; finance.php:153 | Sunucu dışa aktarımı denetimli ve tırnaklı (finance.php:138-158) ama panel çağırmıyor. | O | küçük | evet |
| 2.8-4 Komisyon tablosu escrow'suz | ACIK | app:1844-1856 (yalnız hediyeler); finance.php:49-68, 85-88 çağrılmıyor | Sunucu raporu hazır; panel bağlanmamış. | O | küçük | evet |
| 2.9-1 Ayarlar sunucudan okunmuyor | ACIK | `admin/index.html`:273, 277; app:2077-2082, 2092-2119; live:332-465 (ayar kaynağı yok) | Canlı yayın oranı kaydedilmiyor; `effective_from` gönderilmiyor. | O | orta | evet (onay eklenirse şema) |
| 2.9-2 Katalogda tekrarlı kod ve alan doğrulaması | KISMI | Alan doğrulaması var: settings.php:21-28, 34-37. Tekrarlı kod kontrolü yok | Aynı kodlu iki hediye/küme kabul ediliyor. | O | küçük | hayır |
| 2.9-3 Denetim kaydında filtre/sayfalama | KISMI | Sunucu: audit.php:15-27, 38-39. Panel: live:437, app:2121-2130 | Arayüzde filtre ve sayfa yok; son 50 satır görünüyor. | O | küçük | hayır |
| 2.9-4 `strtotime` göreli ifade | ACIK | settings.php:79-80 | Panel bu alanı göndermediği için bugün yalnız doğrudan API çağrısıyla tetiklenir. | D | küçük | hayır |
| 2.10-1 Önizlemede işletme verisi yok (bilinçli) | ACIK | app:2625-2630, 2670-2671 | Bilinçli tercih; iş gerektirmiyor. | D | - | hayır |
| 3-1 `api/admin/*.php` davranış testi yok | KISMI | Var: `tests/php_db/payout_paid_test.php`, `admin_user_counters_test.php`, `g7`/`g9` (CI). Atlanan: `dispute_four_eyes_test.php`:17-22, `business_admin_test.php`:19-24 (3307 + `ustanomi_e2e` ister; CI `.github/workflows/php-api.yml`:46-48) | Çift imza, kısmi uzlaşma, CSRF reddi, hash zinciri CI'da koşmuyor; kilitleme ve idempotency tekrarı için test yok. | O | orta | hayır |
| 3-2 Gerçek sunucuyla uçtan uca uygulama testi | KISMI | API: `.github/workflows/php-api.yml`:32-87, `tests/php_db/run-all.sh`. Uygulama: `flutter_app/integration_test` yok; `.github/workflows/flutter-app.yml`:30 | `tests/e2e/*.php` hiçbir iş akışında koşmuyor. | O | büyük | hayır (integration_test SDK'da) |
| 3-3 Node testlerinde 2 eski hata | KAPALI | Webhook: çalıştırıldı, geçti (`tests/full-system-audit.test.mjs`:61-130). sharp: `package.json`:42, `package-lock.json`:2179, `.github/workflows/node-tests.yml`:29-30 | sharp ortam sorunu; burada `node_modules` olmadığından `brand-assets` düştü, kurulu hâli doğrulanmadı. | D | - | hayır |
| 3-4 Giriş sayfası, önizleme, modal klavye testleri | ACIK | `tests/*.test.mjs` içinde `login.html`, `preview`, `keydown`/`Escape` geçmiyor | Tarayıcı testi gerekir. | D | orta | evet (tarayıcı test aracı) |
| 3-5 Biome `renderDashboard` biçim farkı | KAPALI | `biome check admin/ tests/` çıkış 0 (yerel 2.6.9); CI adımı `.github/workflows/node-tests.yml`:34-35 (2.6.8) | Depo genelinde 21 hata yalnız yok sayılan `flutter_app/.dart_tool` ve `build` dosyalarından; CI kopyasında bulunmaz. | D | - | hayır |
| 3-6 `ROADMAP.md` ve `REMAINING.md` güncel değil | KISMI | 2-3 Aralık'ta dokunulmuş; yine de `docs/REMAINING.md`:13, 15 ("91 test", "13 modül"), `docs/ROADMAP.md`:970 | ROADMAP çökme izleme "yok" diyor; `api/admin/crashes.php` var. Panelde 15 menü var. | D | küçük | hayır |

Sayım (68 madde): KAPALI 11 · ACIK 41 · KISMI 15 · DOGRULANAMADI 1.

### En önemli açıklar

1. **2.2-2 (Y)**: Panel uygulamayla aynı kökende olduğu için sitedeki herhangi bir XSS, `auth.php?action=me` ile CSRF değerini okuyup oturumu açık yöneticinin yetkisiyle her panel işlemini yapabilir.
2. **2.7-3 (Y)**: Bekleyen çift imza talebini reddedecek düğme olmadığı ve iş başına tek açık talep kuralı geldiği için, yanlış açılan bir talep o işte yeni çöz/iade talebini ve uyuşmazlık kararını API'ye elle istek atılana kadar engeller.
3. **2.1-3 (Y)**: Panel yalnız en yeni 50 kullanıcıyı, 50 havuz işini ve 50 denetim satırını yüklediği için daha eski bir işe manuel çöz/iade açılamaz, eski kullanıcı askıya alınamaz, arama onları bulmaz.
4. **2.2-4 (O)**: Bir yöneticinin e-postasını bilen kişi 15 dakikada 5 yanlış şifreyle hesabı sürekli kilitli tutabilir; FINANCE kilitliyse iade ve ödeme onayı durur.
5. **3-1 (O)**: Çift imza ve kısmi uzlaşmayı gerçek HTTP ile sınayan testler CI'da kendini atladığı için para yolundaki bir gerileme CI yeşilken ana dala girebilir.

### Listenin anlatımının koda uymadığı yerler

- 2.2-2: Sorun çerezin yolu değil. Çerez `HttpOnly`; `__Host-` öneki zaten `Path=/` ister ve çerez yolu aynı kökendeki betiğe karşı sınır değildir. Çözüm ayrı köken (alt alan adı).
- 2.7-3: "Komisyon sabit 1200 bps" yalnız panel gösterimi için doğru (app:1065); sunucu işin kendi sürümlü oranını kullanıyor (escrow.php:45, 187). escrow.php:208 yorumundaki `uq_dual_one_open` indeksi şemada yok; kural kodda, satır kilidi altında (`database/migrations/2026_12_15_admin_money_safety.sql`:8-10).
- 2.1-5: "`me` izinleri kullanılmıyor" doğru ama panel rolü `me`'den, izinleri sunucunun aynı politika dosyasından alıyor (app:39, 650); sonuç aynı.
- 2.9-2: Alan doğrulaması bugünkü kodda var; eksik olan yalnız tekrarlı kod kontrolü.
- 2.3-5: "İstemci KPI semantiği" paneli etkilemiyor; `computeDashboardKpis` yalnız `tests/admin-console.test.mjs`:356 tarafından çağrılıyor.
- 3-3: "sharp kurulu değil" kod hatası değil, kurulum durumu; bağımlılık tanımlı ve CI `npm ci` çalıştırıyor.
- 3-1: "Mevcut test yalnız metin arıyor" artık tam doğru değil; HTTP testleri var, ama para yolunu sınayan ikisi CI'da atlanıyor.

