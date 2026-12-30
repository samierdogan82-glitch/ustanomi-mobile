# UST-AG-001 — Ustanomi Autonomous Product Engineering Kaydı

- **Görev No:** `UST-AG-001`
- **Başlangıç Baseline:** `f7acc4b` (`origin/master`)
- **Çalışma Alanı (Worktree):** `C:\IS_MERKEZI\02_PROJELER\ustanomi-wt-ag-001`
- **Dal:** `ag/ust-ag-001-product-engineering`
- **Korunan Çalışmalar:**
  - `c:\IS_MERKEZI\02_PROJELER\ustanomi-mobile` ana çalışma ağacı (`admin/*`, `www/index.html`, `UST-DUET-001_Devir.md`) hiç dokunulmadı.
  - `C:\Projeler\ustanomi-wt-plan` (K0.2) ve diğer tüm `C:\Projeler\ustanomi-*` worktree'leri hiç dokunulmadı.
  - `master` dalı, ödeme/escrow durum makinesi (`includes/escrow-jobs.php`, `includes/admin-money.php`, `api/checkout.php`, `includes/payments/*`), `SAFE-011-C` / yedekleme betikleri ve canlı DB hiç dokunulmadı.
  - Commit, push, PR ve deploy yapılmadı.

## Modül Sınıflandırması (Baseline `f7acc4b`)

| Modül | Durum | Özet |
|---|---|---|
| A. Keşfet ve arama | `PARTIAL` | 3 kademeli meslek taksonomisi (7 küme), 81 il/ilçe, 12+ filtre mevcut. Eksik/iyileştirme: gerçek uzman adı (`proName`), avatar (`avatarUrl`), sınırlı sayfalama (`limit`/`offset` + `hasMore`/`nextOffset`) ve aşağı çekip yenileme (`RefreshIndicator`). |
| B. Uzman profili | `PARTIAL` | Profil, portföy ızgarası, yorumlar, işletme kartı, öne çıkanlar, saat/fiyat menüsü, takip/engelleme/mesaj mevcut. Eksik/düzeltme: gerçek avatar, 60 gönderi sınırından bağımsız toplam gönderi/beğeni sayısı, tamamlanan iş sayısı (`CUSTOMER_APPROVED_RELEASED`), engellenen hesapta sunucu tarafı gönderi gizleme, silinen gönderinin yorumlarını gizleme ve doğrulanmamış uzmanda "Teklif al" koruması. |
| C. Talep ve teklif sistemi | `PARTIAL` | Talep, fotoğraf, iptal/süre dolumu, teklif, escrow işler, makbuz ve itiraz merkezi mevcut. Kırık/eksik: K13 (itiraz ekranında hesap rolü yerine işteki taraf kontrolü), kişi başı kanıt kotası (`myEvidenceCount`/`evidenceMax`/`evidenceRemaining`), karar satırı olmayan kapanmış itiraz zaman çizelgesi ve misafir "Teklif al" sonrası OTP'den geçerken hedef uzman/kategori/şehir/gönderi kaybı (G1.2). |
| D. Mesajlaşma | `VERIFIED` | Çekirdek kapsamda mevcut sohbeti yeniden açma (PR #96), okundu/okunmadı, medya ekleri, telefon maskeleme, engel/anti-IDOR ve mesaj şikâyeti doğrulandı. (Gelen kutusu 100 iş parçacığı sayfalaması sonraki düşük öncelikli iş.) |
| E. Video ve portföy | `PARTIAL` | Dikey akış, 3 oynatıcılı `video_pool` ve yaşam döngüsü/HLS yedeği, 12 boyutlu sunucu filtreleri (PR #121), kamera yaşam döngüsü ve hesaba özel taslaklar (PR #102/#104) mevcut. Düzeltme: puansız videoda yanıltıcı `★ 0.0` gizlendi ve doğrulanmamış/uzman olmayan gönderilerde "Teklif al" gizlendi. |
| F. Güven ve operasyon | `PARTIAL` | RBAC, KYC kuyruğu, telefon maskeleme (PR #116), inceleme gizliliği (PR #114), askıya alma/engelleme ve hesap silme mevcut. Düzeltme: `myReviewsProvider` ve `notInterestedPostsProvider` hesap değişiminde sıfırlanacak şekilde `kAccountScopedProviders`'a eklendi. (K8–K11 kurucu onayı gerektirir, bu dalgada dokunulmadı.) |
| G. Ödeme ve ertelenmiş özellikler | `BLOCKED` | Tasarım gereği / kurucu onayı bekliyor. `FakeGateway` / `PayTR` iskeleti korundu; canlı ödeme, hediye/jeton, canlı yayın ekonomisi, acil radar ve B2B ihale etkinleştirilmedi. |

## Tamamlanan Geliştirmeler

1. **Görev 1 — İtiraz bütünlüğü, kişi başı kanıt kotası ve hesap izolasyonu (Modül C & F)**
   - `DisputeDetail` modeline `myEvidenceCount`, `evidenceMax`, `evidenceRemaining` ve `remainingSlots` eklendi.
   - `disputeTimeline`, karar satırı (`decision == null`) olmadan kapanan itirazlarda (`isResolved == true`, örn. müşteri ödemeyi serbest bıraktı) artık `"Karar bekleniyor"` yerine `disputeStatusLabel(c.status)` ve `c.decisionNote` gösteriyor.
   - `DisputeScreen` K13 düzeltmesi: `isPro` yerine `jobIsPro = isPro && job.customerId != myId` kullanılarak müşteri sıfatıyla iş veren uzman da itiraz formunu görebiliyor.
   - `_DisputeDetailView` kanıt kotası sunucunun kişi başı kalan hakkını (`d.remainingSlots`) kullanıyor; müşteri 5 fotoğraf yüklediğinde uzman hâlâ kendi kotası kadar kanıt ekleyebiliyor ve başlık `Kanıtlar (N) · Senin eklediklerin X/Y` şeklinde gösteriliyor.
   - `kAccountScopedProviders` listesine `myReviewsProvider` ve `notInterestedPostsProvider` eklendi.
2. **Görev 2 — Uzman profili bütünlüğü, gerçek avatar, doğru sayaçlar ve doğrulama korumaları (Modül B & E)**
   - `api/social.php`: `comments` sorgusu `talent_posts.moderation_state = "VISIBLE"` ile birleştirilerek silinmiş gönderilerin yorumları kapatıldı.
   - `api/social.php`: `profile` ucu `avatarUrl` döndürüyor, engellenen profilde gönderi sorgusunu atlıyor, `postsCount`/`likesTotal`/`giftCoinsTotal` değerlerini 60 gönderi limitinden bağımsız SQL `COUNT`/`SUM` ile hesaplıyor ve `completedJobsCount` (`escrow_status = "CUSTOMER_APPROVED_RELEASED"`) döndürüyor.
   - `ProProfile` / `ProProfileScreen`: gerçek avatar görseli (`Image.network`, hata halinde baş harf), uzmanlarda `Biten iş` sayacı, doğrulanmamış uzmanlarda `"Kimlik doğrulaması bekleniyor"` metni ve `"Teklif al"` butonunun yalnız `p.isPro && p.isVerifiedPro` için gösterilmesi.
   - `FeedScreen`: `rating <= 0` iken `★ 0.0` gizlendi; doğrulanmamış (`!video.verifiedKyc`) gönderilerde `"Teklif al"` gizlendi.
3. **Görev 3 — Misafir "Teklif al" hedef korunumu (G1.2), Keşfet adı ve sayfalama (Modül A & C)**
   - `router.dart`: `startQuoteFlow` misafirde `/login?from=/requests/new?...` ile tam `QuoteTarget` parametrelerini (`proUserId`, `handle`, `postId`, `city`, `category`, `title`) taşıyor; `/login` bu durumda OTP içinde hedefsiz talep açmak yerine giriş sonrası `/requests/new`'a yönlendiriyor.
   - `api/search_marketplace.php`: `includes/avatar.php` eklendi, `uf.full_name` ve `uf.avatar_path` seçilerek `proName` ve `avatarUrl` döndürüldü; `limit` (1–50) ve `offset` (0–5000) ile sınırlı sayfalama + `hasMore`/`nextOffset` eklendi.
   - `marketplace_repository.dart`: `proName` doluysa gerçek ad kullanılıyor, yoksa `@handle` yedeğine düşüyor.
   - `explore_screen.dart`: `CustomScrollView` `RefreshIndicator` ile sarıldı.

## Değişen Dosyalar

- `api/social.php`
- `api/search_marketplace.php`
- `flutter_app/lib/app/account_scope.dart`
- `flutter_app/lib/app/router.dart`
- `flutter_app/lib/features/explore/explore_screen.dart`
- `flutter_app/lib/features/explore/marketplace_repository.dart`
- `flutter_app/lib/features/feed/feed_screen.dart`
- `flutter_app/lib/features/jobs/dispute_screen.dart`
- `flutter_app/lib/features/jobs/job_models.dart`
- `flutter_app/lib/features/social/pro_profile_screen.dart`
- `flutter_app/lib/features/social/social_models.dart`
- `tests/php/social_guards_test.php`
- `tests/php/marketplace_test.php`
- `flutter_app/test/account_scope_test.dart`
- `flutter_app/test/direct_hire_test.dart`
- `flutter_app/test/dispute_test.dart`
- `flutter_app/test/explore_test.dart`
- `flutter_app/test/feed_overlay_test.dart`
- `flutter_app/test/social_test.dart`
- `docs/UST_AG_001_LOG.md`

## Doğrulama Sonuçları

- **PHP sözdizimi ve birim testleri (`C:\Projeler\php-8.2\php.exe`):**
  - `php -l api/social.php` → exit 0 (No syntax errors)
  - `php -l api/search_marketplace.php` → exit 0 (No syntax errors)
  - `tests/php/social_guards_test.php` → PASS (exit 0)
  - `tests/php/social_test.php` → PASS (exit 0)
  - `tests/php/marketplace_test.php` → PASS (exit 0)
  - `tests/php/escrow_jobs_test.php` → PASS (exit 0)
  - `tests/php/profile_test.php` → PASS (exit 0)
- **Flutter biçimlendirme, statik analiz ve testler (`C:\Projeler\flutter\bin` + ASCII env):**
  - `flutter pub get --offline` → exit 0
  - `dart format --output=none --set-exit-if-changed lib test` → exit 0 (`Formatted 234 files (0 changed)`)
  - `flutter analyze --no-pub` → exit 0 (`No issues found!`, 68.2s)
  - `flutter test --no-pub --concurrency=1 --timeout 60s test/dispute_test.dart test/account_scope_test.dart test/social_test.dart test/feed_overlay_test.dart test/direct_hire_test.dart test/explore_test.dart test/explore_taxonomy_test.dart test/pro_mode_test.dart test/route_guard_test.dart test/block_test.dart` → **120/120 test geçti** (exit 0)

## Açık Riskler & Kurucu Onayı Gerekenler

- **Kurucu onayı gereken güvenlik/para maddeleri (K8–K11):** `admin-money.php` / `escrow_jobs.php` (çift imza `EXECUTING` yarışı K10, `linked_user_id` boş yönetici K11, `ADMIN` rolünün uygulama API'sinden serbest bırakması K9) ve medya karantina/HLS temizliği (K8).
- **Canlı DB / HTTP doğrulaması:** PHP testleri yerelde birim/kaynak kontrolü olarak çalıştırılmıştır; gerçek MySQL ile uçtan uca entegrasyon testi bu izole çalışma alanında çalıştırılmamıştır.
- **Duet tasarım birleştirme noktaları:** `ProProfileScreen` üst kimlik kartı, doğrulama/güven rozetleri, `ExploreScreen` satır yerleşimi ve `FeedScreen` video üstü aksiyon hiyerarşisi UST-DUET-001 nihai yönü seçildiğinde görsel olarak güncellenecektir (mantık/API sözleşmeleri korunarak).
- **Sıradaki en değerli görev:** Keşfet ekranında `hasMore`/`nextOffset` kullanarak "Daha fazla uzman yükle" istemci sayfalaması ve uzman bazlı tekilleştirme (aynı uzmanın birden çok gönderisi yerine tek satır + portföy sayısı).

## Dalga 2 — UST-DESIGN-LOCK-001 Uyumu ve Görsel Değişikliksiz Mühendislik

- **Bağlayıcı Referans:** `C:\IS_MERKEZI\02_PROJELER\Ustanomi\USTANOMI_GPT6.3_GELISTIRME` (salt okunur doğrulandı, değişiklik yok).
- **Ayrıntılı Denetim Kaydı:** `docs/UST_DESIGN_LOCK_001_AUDIT.md`.
- **Tasarım Kilidi Temizliği (`pro_profile_screen.dart`):** Dalga 1'de eklenen onaylanmamış 4. istatistik (`Biten iş`) ve `"Kimlik doğrulaması bekleniyor"` metni geri alındı; kilitli 3 sütunlu yerleşim (`Video | Takipçi | Beğeni`) korundu. Veri alanları (`avatarUrl`, `completedJobsCount`) ve işlevsel `if (p.isPro && p.isVerifiedPro)` `"Teklif al"` koruması aktif bırakıldı.
- **Görsel Değişikliksiz Backend / Veri İyileştirmeleri:**
  - `includes/social.php`: `notify_mentions` yalnız `pro_social_profiles.handle` yerine `users` + `LEFT JOIN pro_social_profiles` üzerinden tüm aktif/askısız hesapları buluyor.
  - `api/pro_offers.php`: CSRF ve rol doğrulamasından sonra `enforce_waf_rate_limit('pro_offer_write', 30, 600)` hız sınırı eklendi.
  - `flutter_app/lib/features/explore/marketplace_repository.dart`: `MarketplacePage`, isteğe bağlı `toQuery(limit:, offset:)`, `marketplacePageFromJson` ve `searchPage` (API + Demo) eklendi (UI değişmedi).
- **Yeni Regresyon Testi:** `flutter_app/test/design_lock_regression_test.dart` (kilitli palet tokenları, `FloatingNavBar` 320/390/430 px açık/koyu, `ExploreScreen` / `ProProfileScreen` / `FeedVideoPage` 320/390 px 1.3x açık/koyu).
- **Dalga 2 Doğrulama Sonuçları:**
  - PHP lint 4/4 exit 0; PHP testleri 6/6 PASS (`social_guards_test`, `social_test`, `marketplace_test`, `checkout_guards_test`, `escrow_jobs_test`, `profile_test`).
  - `dart format --output=none --set-exit-if-changed lib test` → exit 0 (`Formatted 235 files (0 changed)`).
  - `flutter analyze --no-pub` → exit 0 (`No issues found!`).
  - Golden (`test/ui_catalog_test.dart`, salt okunur) → **12/12 PASS** (10/10 golden PNG birebir eşleşti).
  - Batch 1 (tema/bileşen/navigasyon): mevcut 45/45 PASS; `design_lock_regression_test.dart` **17/19 PASS** (2 gerçek önceden mevcut `ProProfileScreen` `320 px` `1.3x` `17 px` sağ taşma bulgusu raporlandı, kilitli UI değiştirilmedi).
  - Batch 3 (fonksiyonel regresyon): **125/125 PASS (exit 0)**.

## Dalga 3 — UST-AG-003-MASTER (Birleşik Ürün Mühendisliği)

- **Tamamlanan Gerçek Geliştirmeler:**
  1. **Dar ekran taşma düzeltmesi (`flutter_app/lib/features/social/video_grid.dart`):** Kök neden `ProProfileScreen` aksiyon düğmeleri değil, 3 sütunlu portföy karesindeki (`92 px`) sayaç `Row`'u (`video_grid.dart:155`) idi. Yalnız izlenme ve beğeni `Text` öğeleri `Flexible(..., maxLines: 1, overflow: TextOverflow.ellipsis)` ile sarıldı; normal ekran görünümü değişmedi.
  2. **TG-01 fail-closed özellik anahtarları:** `includes/feature-flags.php`, `api/feature_flags.php` (yalnız GET, DB yazmasız), `flutter_app/lib/core/feature_flags.dart` (ulaşılamayan sunucuda tüm riskli anahtarlar kapalı) ve `tests/php/feature_flags_test.php`.
  3. **Otomatik aktarım güvenlik kilidi (`scripts/escrow-auto-release.php` — UC-G-01 §9.1 düzeltmesi):** RC1 birleştirmesinde AGWT değişikliği alınmadı; `cce926b` REF davranışı korundu (otomatik aktarım yapılmaz, yalnızca 7. gün manuel inceleme işareti kullanılır; 24/72 saat hatırlatma olayları henüz tanımlı olmadığı için gönderilmemektedir).
  4. **Gerçek API vs Demo sözleşme test paketi (`flutter_app/test/api_contract_separation_test.dart`):** Demo kapalı, sahte HTTP adapter üzerinden `ApiMarketplaceRepository.searchPage`, `ApiLeadsRepository.create` (videodan doğrudan talep), `ApiOffersRepository`, `ApiJobsRepository.dispute`, `ApiFeatureFlagsRepository` fail-closed ve `%12` kuruş komisyon değişmezleri test edildi.
  5. **Birleşik envanter ve 27-commit entegrasyon planı:** `docs/UST_DESIGN_LOCK_001_AUDIT.md` §4 ve §5 güncellendi. `EKSIK_ISLEV_GEREKSINIMLERI.md` yerel dizinlerde bulunamadı (eksik olarak kaydedildi).
- **Tamamlanan / Bekleyen / Engellenen / Kurucu Onayı:**
  - **Tamamlanan:** Dalga 1–3 tüm yerel kod, test ve envanter işleri (`ustanomi-wt-ag-001`).
  - **Bekleyen:** `cce926b` üzerine Dalga 1–3 replay + `TG-02` meslek şablonları, `TG-08` iş başı/sonu medya ayrımı, `TG-09` belge bitiş tarihi, `TG-12` ölçüm olayları.
  - **Engellenen:** Gerçek ödeme (`FakeGateway`), canlı DB/MySQL migration, push/FCM, hukuki yer tutucular (C01–C05).
  - **Kurucu Onayı Gerekenler:** `cce926b` birleşik temel seçimi + merge/cherry-pick/commit/push/PR; K1–K8 (`MASTER_CONTROL_OZETI.md`); `16` migration'ın yerel MySQL sonrası canlıya uygulanması.
- **Sıradaki 3 En Değerli Geliştirme:**
  1. `cce926b` üzerinden birleşik aday dal açıp Dalga 1–3 yamalarını taşımak ve yerel MySQL'de 16 migration paritesini doğrulamak.
  2. **TG-08 / Y02:** İş başı ve iş sonu kanıt medyası ayrımı + müşteri portföy izni (geri çekilebilir) + süreli erişim.
  3. **TG-12 / Y08:** Kişisel veri içermeyen hunili ölçüm olayları (`talep_acildi` → `teklif_gonderildi` → `is_onay` → `video_talep`) ve 7 gün ödenmeyen kabul için tek soru.
- **Dalga 3 Doğrulama Kanıtları:**
  - PHP lint 7/7 exit 0; PHP testleri 7/7 PASS (`feature_flags_test`, `escrow_jobs_test`, `social_guards_test`, `social_test`, `marketplace_test`, `checkout_guards_test`, `profile_test`).
  - `dart format --output=none --set-exit-if-changed lib test` → exit 0 (`Formatted 237 files (0 changed)`).
  - `flutter analyze --no-pub` → exit 0 (`No issues found!`).
  - Golden (`test/ui_catalog_test.dart`, salt okunur) → **12/12 PASS (10/10 PNG korundu)**.
  - `test/design_lock_regression_test.dart` (`320/360/390/430 px × dark/light × 1.0x/1.3x`) → **49/49 PASS** (Dalga 2'deki 199 PASS / 2 FAIL → **0 FAIL**).
  - `test/api_contract_separation_test.dart` → **6/6 PASS**.
  - Fonksiyonel regresyon (`social_test`, `dispute_test`, `explore_test`, `direct_hire_test`, `feed_overlay_test`, `account_scope_test`) → **74/74 PASS (exit 0)**.
