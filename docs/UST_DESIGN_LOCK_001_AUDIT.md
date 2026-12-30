# UST-DESIGN-LOCK-001 — Referans Tasarım Denetimi ve Fark Kaydı

- **Bağlayıcı Referans Klasörü (salt okunur):** `C:\IS_MERKEZI\02_PROJELER\Ustanomi\USTANOMI_GPT6.3_GELISTIRME`
- **Referans Repo HEAD:** `ustanomi-mobile` @ `cce926b` (`ag/magaza-belge`) — `f7acc4b` üzerine **27 commit ileride** (`git merge-base --is-ancestor f7acc4b cce926b` → `0`).
- **Aktif İzole Worktree:** `C:\IS_MERKEZI\02_PROJELER\ustanomi-wt-ag-001` (`ag/ust-ag-001-product-engineering`, baseline `f7acc4b`).
- **Referans Bütünlük Doğrulaması:** Referans klasöründe hiçbir dosya silinmedi, taşınmadı, yeniden adlandırılmadı veya üzerine yazılmadı (`git status` temiz, yalnız önceden mevcut `.gradle/` untracked).

## 1. Görsel Çekirdek Eşleşme Matrisi (`cce926b` ↔ `f7acc4b` / worktree)

SHA-256 karşılaştırması ile doğrulandı:

- **`flutter_app/lib/app/` (10/10 BİREBİR AYNI):** `theme.dart`, `theme_mode.dart`, `ui_kit.dart`, `floating_nav.dart`, `brand_mark.dart`, `create_sheet.dart`, `app.dart`, `motion.dart`, `nav.dart`, `server_gate.dart`.
- **`flutter_app/assets/brand/*.png` (5/5 BİREBİR AYNI):** `icon.png`, `icon_foreground.png`, `icon_monochrome.png`, `splash.png`, `splash_android12.png`.
- **`flutter_app/test/goldens/*.png` (10/10 BİREBİR AYNI):** `ui_kit_{dugmeler,durumlar,gezinme,giris,yuzeyler}_{dark,light}.png`.

## 2. Tespit Edilen Farklar (Uygulanmadı — Kurucu Onayı Bekliyor)

1. **Marka Paketi ↔ Uygulama Renk Tokenları**
   - `Ustanomi_Marka/MARKA.md`: Koyu `#1C1710`, Altın `#F6B21C`, Beyaz `#FFFFFF`.
   - `flutter_app/lib/app/theme.dart`: Koyu zemin `#15120E`, Yüzey `#1F1B16`, Yükseltilmiş `#2A251E`, Birincil `#F9B84A`, CTA `#F9A826`, Ana metin `#F7F2EA`, Soluk `#B3A898`.
   - `MARKA.md` kuralına uygun olarak değiştirilmedi; kurucu onayı olmadan eşitlenmeyecek.

2. **Referans Repo (`cce926b`) ile `f7acc4b` Arasındaki 27 Commit'lik Fark**
   - **7 yeni Flutter modülü (yalnız referansta):** `features/jobs/service_support.dart`, `visit_controls.dart`, `features/live/gift_art.dart`, `features/profile/service_fields.dart`, `features/requests/lead_schedule_fields.dart`, `offer_quote.dart`, `quote_panel.dart`.
   - **Görsel/metin farkları (yalnız referansta):**
     - `explore_screen.dart`: 3 chip'te `labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(...)` (mağaza ekran görüntüsü font düzeltmesi).
     - `feed_screen.dart` ve `pro_profile_screen.dart`: hediye arayüzünün `kGiftsEnabled` bayrağına bağlanması (`MR-KOD`).
     - `dispute_screen.dart`: `"PayTR'de bekler"` metin güncellemesi (`X03-M`).
   - **Backend & DB farkları (yalnız referansta):** 5 yeni API (`offer_revision.php`, `post_media.php`, `pro_public.php`, `service_support.php`, `admin/service_support.php`), 19 yeni `includes/`, 16 yeni migration (`2027_01_05`–`2027_01_20`).
   - **Not:** `f7acc4b` tabanındaki bu worktree'de referansın 27 commit'i birleştirilmemiştir; kurucu kararı olmadan toplu merge/taşımaya gidilmedi.

3. **`Ustanomi_150_Ekran/` Envanter Eşleşmesi**
   - `001–138`: Çekirdek uygulama akışları (mevcut Flutter ekranlarıyla uyumlu; randevu, teklif revizyonu, servis desteği ve ücretli keşif ekranları `cce926b`'deki 7 modülde mevcut).
   - `139–144`: Mobil operasyon/yönetim ekranları (şu an yalnız web `admin/` paneli olarak var).
   - `145–150`: Canlı atölye ve fiziksel ürün mağazası (kurucu kararıyla ertelenmiş / lansman dışı).

4. **UST-AG-001 Dalga-1'de Eklenip Tasarım Kilidiyle Geri Alınan Görsel Öneriler (Kurucu Onayı Bekler)**
   - `pro_profile_screen.dart` içindeki 4. istatistik sütunu (`Biten iş` — `completedJobsCount`) ve doğrulanmamış uzman alt metni (`"Kimlik doğrulaması bekleniyor"`) geri alındı; kilitli 3 sütunlu yerleşim (`Video | Takipçi | Beğeni`) korundu.
   - Veri katmanındaki `avatarUrl` ve `completedJobsCount` alanları, ayrıca işlevsel `if (p.isPro && p.isVerifiedPro)` `"Teklif al"` koruması aktif bırakıldı.
   - Kurucu onaylarsa her iki görsel öğe tek PR'da mevcut tasarım diliyle açılabilir.

## 3. Görsel & Regresyon Doğrulama Özeti

- **PHP lint & test (`C:\Projeler\php-8.2\php.exe`):**
  - `php -l` (`includes/social.php`, `api/pro_offers.php`, `api/social.php`, `api/search_marketplace.php`) → **4/4 exit 0**
  - `social_guards_test.php`, `social_test.php`, `marketplace_test.php`, `checkout_guards_test.php`, `escrow_jobs_test.php`, `profile_test.php` → **6/6 PASS (exit 0)**
- **Flutter format & static analysis:**
  - `dart format --output=none --set-exit-if-changed lib test` → **exit 0 (`Formatted 235 files (0 changed)`)**
  - `flutter analyze --no-pub` → **exit 0 (`No issues found!`)**
- **Golden testi (salt okunur, `--update-goldens` KULLANILMADI):**
  - `test/ui_catalog_test.dart` → **12/12 PASS (exit 0)** — 10/10 açık ve koyu UI-kit golden PNG birebir eşleşti.
- **Tema, bileşen ve navigasyon regresyonu (Dalga 2 → Dalga 3):**
  - Dalga 2 başlangıç kanıtı: **199 PASS / 2 FAIL** (`ProProfileScreen 320 px 1.3x dark/light` → `17 px` sağ taşma).
  - Kök neden: `flutter_app/lib/features/social/video_grid.dart:155` (3 sütunlu portföy karesindeki izlenme/beğeni `Row`, `92 px` genişlikte taşıyordu; `pro_profile_screen.dart` aksiyon satırı değil).
  - Minimal düzeltme: yalnız iki sayaç `Text` widget'ı `Flexible(..., maxLines: 1, overflow: TextOverflow.ellipsis)` içine alındı; `pro_profile_screen.dart` düğmeleri kilitli haline birebir geri döndü. Normal ekran görünümü değişmedi.
  - Dalga 3 tam matris `test/design_lock_regression_test.dart` (`320 / 360 / 390 / 430 px × dark / light × 1.0x / 1.3x`): **49/49 PASS (exit 0)**.
  - Gerçek API sözleşme testi `test/api_contract_separation_test.dart` (Demo kapalı, sahte HTTP adapter): **6/6 PASS (exit 0)**.
  - Golden (`test/ui_catalog_test.dart`, salt okunur, `--update-goldens` kullanılmadı): **12/12 PASS (exit 0)** — **10/10 golden PNG birebir korundu**.
- **Fonksiyonel regresyon (Batch 3):**
  - Dalga 2: `dispute_test`, `account_scope_test`, `social_test`, `feed_overlay_test`, `direct_hire_test`, `explore_test`, `explore_filters_test`, `explore_taxonomy_test`, `pro_mode_test`, `route_guard_test`, `block_test` → **125/125 PASS (exit 0)**.
  - Dalga 3 fonksiyonel regresyon (`social_test`, `dispute_test`, `explore_test`, `direct_hire_test`, `feed_overlay_test`, `account_scope_test`): **74/74 PASS (exit 0)**.

## 4. 27-Commit (`f7acc4b..cce926b`) Entegrasyon Planı ve Çakışma / Migration Analizi

- **Öneri:** GPT6.3 (`cce926b`), `f7acc4b`'nin doğrudan alt dalı (27 commit ileride) ve görsel çekirdeği SHA-256 düzeyinde **%100 aynı** olduğu için yeni birleşik geliştirme adayının temeli (`base`) olarak alınmalıdır. *(Kurucu onayı olmadan merge/rebase/cherry-pick yapılmaz.)*
- **Eksik Duet dosyası bildirimi:** `EKSIK_ISLEV_GEREKSINIMLERI.md` yerel dizinlerde bulunamadı (diğer 8 Duet teslimatı okundu ve çalışma bloklanmadan sürdürüldü).
- **Dalga 1–3 ↔ `cce926b` çakışma özeti (`439` referans dosyası):**
  - **İşlevsel tekrar oranı %0:** Dalga 1–3'teki düzeltmelerin hiçbiri (`completedJobsCount`, `avatarUrl`, `proName`, Keşfet `hasMore`/`nextOffset`/`searchPage`, `pro_offer_write` hız sınırı, `notify_mentions` `users` araması, K13 taraf kontrolü, kişi başı kanıt kotası UI, misafir `"Teklif al"` hedef korunumu, `account_scope` sızıntı düzeltmesi, `video_grid.dart` `17 px` dar ekran düzeltmesi, TG-01 fail-closed `feature-flags`, `otomatik_aktarim` manuel inceleme koruması) `cce926b` içinde mevcut değil.
  - **Sıfır çakışmalı dosyalar (12):** `account_scope.dart`, `social_models.dart`, `video_grid.dart`, `account_scope_test.dart`, `dispute_test.dart`, `includes/feature-flags.php`, `api/feature_flags.php`, `flutter_app/lib/core/feature_flags.dart`, `scripts/escrow-auto-release.php`, `tests/php/feature_flags_test.php`, `flutter_app/test/design_lock_regression_test.dart`, `flutter_app/test/api_contract_separation_test.dart`.
  - **Örtüşen 18 dosya:** 15'i önemsiz/küçük (2–19 satır fark), 3'ü orta düzey 3-way merge (`api/pro_offers.php`, `flutter_app/lib/features/jobs/job_models.dart`, `flutter_app/lib/features/explore/marketplace_repository.dart`) — anlamsal çakışma yok.
- **5 API, 19 `includes/`, 16 migration riski:**
  - `cce926b` içindeki 16 migration (`2027_01_05_delivery_review.sql` .. `2027_01_20_finans_admin.sql`) yerel MySQL'de `G4` sıfır kurulum == yükseltme parite doğrulamasından geçirilmeden canlıya uygulanmamalı.
  - `e2c2b53..eb76304` ara sürümleri (v2 özet uyumsuzluğu nedeniyle) hiçbir ortama kurulmamalı; hedef yalnız `c41713f` / `cce926b` olmalı.
  - **K0.2 izolasyonu:** `C:\Projeler\ustanomi-wt-plan` yalnız `CHECKPOINT.md` + `docs/` içerir; kod çakışması sıfır.
- **Önerilen uygulama sırası (kurucu onayı sonrası):**
  1. K0.2 docs PR'ını kapat/birleştir.
  2. `cce926b` üzerinden temiz birleşik aday dal aç.
  3. Dalga 1–3 yamalarını sırayla uygula (sıfır çakışmalı dosyalar → 15 küçük → 3 orta dosya).
  4. Yerel MySQL migration paritesi + tam PHP + tam Flutter + 10-golden doğrulamasını koş.

## 5. Birleşik İşlev Envanteri (150 Ekran · 66 İşlev · Y01–Y12 · TG-00..TG-18)

### 5.1 GPT6.3 `Ustanomi_150_Ekran` Eşleşmesi (16 Bölüm)

| Bölüm / Ekran | Duet # / TG | Gerçek Kod Yolu | DB / API | `cce926b` Farkı | Test | Statü |
|---|---|---|---|---|---|---|
| 01 (001–006) Karşılama ve giriş | TG-17 | `features/onboarding/`, `features/auth/` | `send_otp.php`, `verify_otp.php`, `session_refresh.php` | N03-AUTH/PAROLA (`2027_01_14`) | `otp_login_screen_test`, `route_guard_test` | `VERIFIED_FUNCTIONAL` |
| 02 (007–010) Ana menü ve hızlı işlem | TG-01 | `app/floating_nav.dart`, `create_sheet.dart`, `server_gate.dart` | `api/feature_flags.php` (yeni) | Görsel çekirdek %100 aynı | `floating_nav_test`, `design_lock_regression_test` | `VERIFIED_FUNCTIONAL` |
| 03 (011–022) Akış ve etkileşimler | #1–10, #18 / TG-04 | `features/feed/`, `features/social/`, `features/gifts/` | `talent_feed.php`, `social.php` | `kGiftsEnabled` bayrağı | `feed_overlay_test`, `social_test` | `PARTIAL` (hediye kapalı) |
| 04 (023–032) Keşfet ve arama | #11–18 / TG-10 | `features/explore/`, `features/stories/` | `search_marketplace.php`, `stories.php` | 3 chip font satırı + K3 ilçe | `explore_test`, `explore_taxonomy_test`, `api_contract_separation_test` | `VERIFIED_FUNCTIONAL` |
| 05 (033–042) Usta profili ve güven | #19–31 / TG-09 | `features/social/pro_profile_screen.dart`, `reviews/` | `social.php`, `reviews.php`, `pro_public.php` (`cce926b`) | `kGiftsEnabled` + `W03-API` | `social_test`, `block_test`, `design_lock_regression_test` | `VERIFIED_FUNCTIONAL` |
| 06 (043–048) İş talebi | #32, #38 / TG-02, TG-04 | `features/requests/request_form_screen.dart`, `lead_models.dart` | `leads.php`, `upload_document.php` | `lead_schedule_fields.dart` (`2027_01_12`) | `direct_hire_test`, `api_contract_separation_test` | `PARTIAL` (meslek şablonu `TG-02` genişletilebilir) |
| 07 (049–053) Teklif karşılaştır | #33–37 / TG-03 | `features/requests/offers_screen.dart`, `offer_models.dart` | `pro_offers.php`, `checkout.php` | `offer_revision.php`, `offer_quote.dart`, `quote_panel.dart` (`2027_01_13`) | `pro_mode_test`, `offer_compare_test`, `api_contract_separation_test` | `PARTIAL` (ek ücret/revizyon `cce926b`'de) |
| 08 (054–064) Talepler & usta paneli | #54–57 / TG-11 | `features/requests/requests_screen.dart`, `pro_offer_screen.dart` | `leads.php`, `pro_offers.php` | `visit_controls.dart` (`2027_01_06`) | `pro_mode_test` | `VERIFIED_FUNCTIONAL` |
| 09 (065–080) Ödeme, teslim, itiraz | #46–53 / TG-05..08 | `features/jobs/`, `features/payments/` | `escrow_jobs.php`, `payment_webhook_paytr.php` | `FP-PARA`, `FP-ADMIN`, `service_support.dart` (`2027_01_09..20`) | `dispute_test`, `escrow_jobs_test`, `checkout_guards_test` | `PARTIAL` (gerçek ödeme `BLOCKED`, `otomatik_aktarim` kapalı) |
| 10 (081–087) Mesajlar ve bildirimler | #40–45 | `features/messages/` | `dm_chat_escrow.php`, `notifications.php` | Küçük sertleştirmeler | `messaging_test` (Dalga 1/2 dışı) | `VERIFIED_FUNCTIONAL` |
| 11 (088–105) Profil ve ayarlar | #58–60 / TG-17 | `features/profile/`, `features/settings/` | `me.php`, `delete_account.php` | `service_fields.dart` | `account_scope_test`, `profile_test` | `VERIFIED_FUNCTIONAL` |
| 12 (106–125) Çekim, paylaşım, hikâye | #58–63 | `features/upload/`, `features/stories/` | `talent_video_upload.php`, `stories.php` | EXIF/HLS sertleştirme | `video_pool_test` (Dalga 1/2 dışı) | `VERIFIED_FUNCTIONAL` |
| 13 (126–132) Usta ol ve ödeme bilgisi | #23–24, #28 / TG-09 | `features/pro_onboarding/` | `me.php`, `pro_payout_profile.php` | `identity-hash.php` (`2027_01_17`) | `payout_test` (Dalga 1/2 dışı) | `PARTIAL` (belge bitiş tarihi/süre dolumu `TG-09` kısmi) |
| 14 (133–138) Koşullar ve destek | #52 / TG-17 | `features/legal/`, `features/moderation/` | `report_content.php`, `service_support.php` (`cce926b`) | `W07-YASAL` (`2026-12-17.2`) | `consent_test` | `PARTIAL` (hukuki yer tutucular C01–C05 bekliyor) |
| 15 (139–144) Yönetim ve operasyon | TG-06 | `admin/` (web paneli) | `api/admin/*.php` | `FP-ADMIN` dört göz | Node/PHP admin testleri | `WEB_ONLY` |
| 16 (145–150) Canlı atölye & ürün mağazası | #62, #64–66 | `features/gifts/`, `features/live/` | `post_gift.php`, `live_stream_gift.php` | `gift_art.dart` | `feature_flags_test` | `FEATURE_FLAGGED` (kapalı, silinmedi) |

### 5.2 12 İnovasyon (`Y01–Y12`) ve `TG-00..TG-18` Durumu

| Kod | İnovasyon / Görev | Kod / Bağımlılık | Statü |
|---|---|---|---|
| **TG-00** | Envanter & boşluk analizi | Bu belge + `UST_AG_001_LOG.md` | `VERIFIED_FUNCTIONAL` |
| **TG-01** | Fail-closed özellik anahtarları | `includes/feature-flags.php`, `api/feature_flags.php`, `core/feature_flags.dart` | `VERIFIED_FUNCTIONAL` |
| **TG-02** | Talep oluşturma + şablon (`F01`) | `leads.php`, `request_form_screen.dart` | `PARTIAL` (dinamik soru şablonu eksik) |
| **TG-03** | Teklif, kıyas, keşif, ek ücret (`F02–F05`) | `pro_offers.php`, `cce926b` `offer_revision.php` + `paid-visits.php` | `PARTIAL` (`cce926b` birleşimi bekliyor) |
| **TG-04 / Y01** | Videodan pakete | `router.dart` `QuoteTarget` + `sourceTalentPostId` (G1.2 düzeltildi) | `PARTIAL` (paket seçici yok, doğrudan talep çalışıyor) |
| **TG-05** | Randevu & iş akışı (`F06–F09`) | `escrow-auto-release.php` (`otomatik_aktarim=false`), `cce926b` `lead-schedule.php` | `PARTIAL` |
| **TG-06** | Uyuşmazlık (`F10`) | `dispute_screen.dart` (K13 + kişi başı kota düzeltildi) | `VERIFIED_FUNCTIONAL` |
| **TG-07 / Y06** | Para çekirdeği test (`%12`) | `ustanomi_domain.dart`, `checkout_intent.php`, `FakeGateway` | `PARTIAL` (gerçek ödeme `BLOCKED`; `%12` testli) |
| **TG-08 / Y02** | İş kanıtı dosyası (baş/son/portföy) | `upload_document.php` (`DAMAGE_REPORT`) | `PARTIAL` (iş başı/sonu + izin geri çekme eksik) |
| **TG-09 / Y09** | Katmanlı ve süreli doğrulama | `includes/kyc.php`, `pro_onboarding/` | `PARTIAL` (belge bitiş tarihi takibi eksik) |
| **TG-10 / Y05, Y12** | Sıralama, yeni uzman, yorum sağlığı | `feed-rank.php`, `reviews.php` | `PARTIAL` (10 sonuçta 2 yeni uzman kuralı K6 bekliyor) |
| **TG-11 / Y11** | Uzman paneli ve defteri | `requests_screen.dart`, `pro_details.dart` | `PARTIAL` (teklif şablonu/kazanç özeti eksik) |
| **TG-12 / Y08** | Ölçüm olayları ve kaçak ölçümü | `includes/feed-stats.php` | `MISSING` (tam olay hunisi henüz kurulmadı) |
| **TG-13 / Y04** | Müdavim (yerel takip) | `pro_follows` mevcut, kampanya izni ayrı değil | `FEATURE_FLAGGED` |
| **TG-14 / Y07** | Evimin defteri ve bakım hatırlatma | Henüz yok | `DEFERRED` |
| **TG-15 / Y03** | 30 sn ön keşif videosu / görüntülü görüşme | `goruntulu_gorusme=false` | `FEATURE_FLAGGED` |
| **TG-16 / Y10** | Kapora ve bakiye | Sonraki sürüm, kurucu onayı gerekli | `DEFERRED` |
| **TG-17** | Güvenlik ve mağaza şartları | `delete_account.php`, `block`, `report`, `PrivacyInfo.xcprivacy` (`cce926b`) | `VERIFIED_FUNCTIONAL` |
| **TG-18** | Uçtan uca doğrulama ve golden kilidi | `ui_catalog_test` 10/10 golden + `design_lock_regression_test` 49/49 + `api_contract_separation_test` 6/6 | `VERIFIED_FUNCTIONAL` (birim/widget/API-adapter düzeyinde; canlı DB/cihaz E2E ayrı) |

*(Kalan 66 mevcut işlevin tam listesi `ISLEV_LISTESI.csv` içinde korunmaktadır; hiçbir işlev silinmemiştir. Hediye/jeton, canlı yayın ve fiziksel mağaza altyapısı korunup `feature-flags.php` ile kapalı tutulmaktadır.)*
