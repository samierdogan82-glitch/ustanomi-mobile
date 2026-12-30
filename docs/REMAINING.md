# Ustanomi — uçtan uca kalan işler (28 Kasım 2026)

> 1 Aralık 2026: durumlar master'daki kod kanıtına göre güncellendi (#4–#16). ✅ "kodda var" demektir; gerçek veritabanıyla uçtan uca test (A6) hâlâ yapılmadı. B5: ödeme arayüzü + webhook imza doğrulaması var, yalnız sahte gateway; iyzico/PayTR yok. B7: sunucuda ffmpeg ile kapak + kırpma var, HLS yok. B8: profil/avatar düzenleme ve usta alanları (çalışma saati, fiyat menüsü: `pro_showcase.php` `update_details`) var.

> 1 Aralık 2026 (2): #18 PayTR kodu (B5: hesap bekliyor), #19 hakediş banka dosyası, #20 yedek/geri dönüş betikleri (A8/E5: sunucuda kurulmadı, tatbikat yalnız yerelde), #21 çökme raporlama temeli (B15: Sentry yok). 🟡 = kod hazır, dış adım bekliyor.

Durum işaretleri: ✅ bitti · 🟡 kısmen · ⛔ başlanmadı · 👤 sizin yapmanız gereken (hesap/erişim/karar)
Öncelik: **P0** canlıya çıkmadan şart · **P1** ilk kullanıcılardan önce · **P2** sonra

## Bugüne kadar bitenler (özet)
✅ Flutter iOS+Android uygulaması: dikey video akışı, Keşfet, SMS girişi, talep → teklif → güvenli ödeme ile kabul,
profil/çıkış/hesap silme, video yükleme, beğeni/yorum/kaydet/takip, usta profili, mesajlaşma, bildirim merkezi,
24 saatlik hikâyeler, tasarım sistemi ve animasyonlar; 91 test, CI'da Android + iOS derlemesi.
✅ Backend: sosyal, mesaj, bildirim, hikâye, video yükleme, şikâyet API'leri; UTC saat; PHP testleri + PHPStan CI'da.
✅ Yönetim paneli 13 modülüyle gerçek API'ye bağlı (önizleme modunda doğrulandı).
✅ CyberPanel kurulum paketi (.htaccess, env dosyası, migration çalıştırıcı, deploy betiği, kılavuz).

---

## A. Canlıya çıkış (sunucu)
| # | İş | Durum | Kim |
|---|---|---|---|
| A1 | ustanomi.com kaydının tamamlandığını doğrula, A kaydını VPS IP'sine yönlendir | ⛔ P0 | 👤 |
| A2 | CyberPanel: Create Website (PHP 8.2, SSL), Databases → DB + kullanıcı, `/home/ustanomi.com/ustanomi.env`, Security → Secure SSH anahtarı, firewall portu | ⛔ P0 | 👤 |
| A3 | İlk deploy: klon, sahiplik, `scripts/migrate.php` (schema), DB smoke test | ⛔ P0 | ben (A1–A2 sonrası) |
| A4 | SSL (Let's Encrypt) ve HTTPS yönlendirmesinin doğrulanması | ⛔ P0 | ben |
| A5 | İlk SUPER_ADMIN (`scripts/create-super-admin.php`) + 2FA | ⛔ P0 | 👤 |
| A6 | Gerçek DB ile uçtan uca test: uygulama (giriş, talep, teklif, yorum, mesaj, hikâye, yükleme) + panel. İlk kez gerçek veriyle çalışacak; alan uyumsuzlukları burada çıkar | ⛔ P0 | ben |
| A7 | Hız sınırı deposu: `enforce_waf_rate_limit` oturuma (`$_SESSION`) yazıyor → çerez silen biri sınırı sıfırlar. DB/Redis tabanlı sınırlayıcıya geç (IP + kullanıcı anahtarı) | ✅ P0 | ben |
| A8 | Yedekleme: günlük MySQL dump + `uploads/` (cron, sunucu dışına kopya) | 🟡 P1 | ben |
| A9 | Log/hata izleme: Monolog JSON log + panelde son hatalar; disk dolma uyarısı | ⛔ P1 | ben |
| A10 | OpenLiteSpeed yükleme sınırları (maxReqBodySize, lsphp ini 100M) | ⛔ P0 | ben (A3'te) |
| A11 | Yük testi (Locust) ve sunucu boyutu kararı | ⛔ P2 | ben |

## B. Uygulama (Flutter) — eksik özellikler
| # | İş | Durum | Kim |
|---|---|---|---|
| B1 | **Oturum kalıcılığı:** çerez/CSRF bellekte; uygulama kapanınca kullanıcı tekrar giriş yapar. Güvenli depolama + açılışta oturum kontrolü (`/api/me` gerekir) | ✅ P0 | ben |
| B2 | **Keşfet canlı arama:** ekran hep demo listede arıyor; `search_marketplace.php` + `pro_showcase.php`'ye bağla, filtreler (şehir, kategori, fiyat, puan) | ✅ P0 | ben |
| B3 | **Usta modu:** ustanın açık talepleri görmesi, teklif vermesi (`pro_offers.php` POST), kazandığı işleri takip etmesi. Şu an uygulama müşteri odaklı; usta yalnızca video/hikâye paylaşabiliyor | ✅ P0 | ben |
| B4 | **İş tamamlama / ödeme serbest bırakma / anlaşmazlık:** müşteri "işi onayla" (escrow release), "sorun var" (dispute) — `escrow_jobs.php` var, ekran yok | ✅ P0 | ben |
| B5 | **Gerçek ödeme:** checkout şu an sadece havuz kaydı; iyzico veya PayTR alt-üye işyeri (sub-merchant) entegrasyonu + `payment_webhook.php` doğrulaması | 🟡 P0 | 👤 üye işyeri hesabı + ben |
| B6 | **Push bildirimleri:** Firebase projesi, `google-services.json` / `GoogleService-Info.plist`, `firebase_messaging`, token kaydı (API hazır), sunucu tarafı FCM gönderim işçisi (cron) | ⛔ P1 | 👤 Firebase + ben |
| B7 | **Video kapak görselleri:** ızgaralarda gerçek kare yok (renkli yer tutucu). Yüklemede FFmpeg ile poster + kısa önizleme; HLS'e dönüştürme (P2) | 🟡 P1 | ben (sunucuda ffmpeg gerekir) |
| B8 | **Kendi profilini düzenleme:** avatar yükleme, ad, şehir; usta: meslek, çalışma saatleri, fiyat menüsü (`pro_social_profiles`) | 🟡 P1 | ben |
| B9 | Talebe fotoğraf ekleme (`upload_document.php` var) | ✅ P1 | ben |
| B10 | **Canlı yayın:** medya sunucusu (livego self-host veya LiveKit), yayın/izleme ekranı, hediye akışı (`live_stream_gift.php` var) | ⛔ P2 | 👤 sunucu kararı + ben |
| B11 | **"Senin için" önerisi:** bugün trend puanı; izleme süresi, takip, kategori ilgisine göre sıralama | ⛔ P2 | ben |
| B12 | Uygulama ikonu + splash (`flutter_launcher_icons`, `flutter_native_splash`; store-assets'teki logo) | ✅ P0 (mağaza için) | ben |
| B13 | Derin bağlantılar: `ustanomi.com/pro/<handle>` → uygulama (App Links / Universal Links; `/.well-known` dosyaları) | ⛔ P1 | ben |
| B14 | Onboarding (ilk açılış 3 ekran) ve boş durum illüstrasyonları | ⛔ P2 | ben |
| B15 | Crash/analytics (Crashlytics veya Sentry) | 🟡 P1 | 👤 hesap + ben |
| B16 | Çoklu dil (EN) ve açık tema | ⛔ P2 | ben |
| B17 | Erişilebilirlik turu: büyük yazı tipi, TalkBack/VoiceOver ile tüm akışlar | 🟡 P1 | ben |
| B18 | Bildirim rozetleri 30 sn'de bir sorguluyor → push gelince kaldır | 🟡 P2 | ben (B6 sonrası) |
| B19 | Gerçek cihazda test (Android telefon: APK; iPhone: TestFlight) | ⛔ P0 | 👤 cihaz / Apple hesabı |

## C. Yönetim paneli
| # | İş | Durum | Kim |
|---|---|---|---|
| C1 | Canlı veriyle uçtan uca test (hiç yapılmadı) | ⛔ P0 | ben (A6 ile) |
| C2 | Kullanıcı listesinde havuz durumları; finans dışa aktarımını sunucudan yapma (denetim kaydı için) | 🟡 P1 | ben |
| C3 | Yönetici rolleri ve 2FA'nın tüm yöneticilere zorunlu olması | 🟡 P1 | ben + 👤 |
| C4 | Panelde video/hikâye önizleme (moderasyon) ✅; toplu işlem ve arama | 🟡 P2 | ben |

## D. Mağazalar
| # | İş | Durum | Kim |
|---|---|---|---|
| D1 | Apple Developer (99 $/yıl) ve Google Play (25 $) hesapları | ⛔ P0 | 👤 |
| D2 | İmzalama: Android keystore, iOS sertifika/profil; CI'da imzalı AAB/IPA; TestFlight dağıtımı | ⛔ P0 | ben (D1 sonrası) |
| D3 | Gizlilik politikası + KVKK aydınlatma + kullanım koşulları sayfaları (`ustanomi.com/gizlilik` vb.) — mağazalar URL ister; şu an yok | ⛔ P0 | 👤 metin/avukat + ben sayfa |
| D4 | Mağaza listeleri (`STORE_LISTING_TR.md` var), ekran görüntüleri (6.7" ve 5.5" iPhone, telefon/tablet Android), tanıtım videosu | 🟡 P1 | ben |
| D5 | İçerik derecelendirme anketi, veri güvenliği formu (Play), App Privacy (App Store) | ⛔ P1 | 👤 + ben |

## E. Güvenlik ve kalite
| # | İş | Durum | Kim |
|---|---|---|---|
| E1 | CI'da gerçek MySQL ile entegrasyon testleri (API uçları) | ⛔ P1 | ben |
| E2 | PHPStan'i zorunlu yap ve seviyeyi 1 → 5 çıkar | 🟡 P1 | ben |
| E3 | Güvenlik taraması (progpilot / bağımlılık denetimi) ve sızma testi öncesi kontrol listesi | ⛔ P1 | ben |
| E4 | Flutter tarafı entegrasyon testleri (Patrol) gerçek cihazda | ⛔ P2 | ben |
| E5 | Yedekten geri dönüş tatbikatı | 🟡 P1 | ben |

---

## Önerilen sıra
1. **A1–A6**: canlıya çık, gerçek veriyle her şeyi bir kez çalıştır (en çok hata burada çıkar).
2. **B1 + A7**: oturum kalıcılığı ve gerçek hız sınırı (güvenlik + kullanılabilirlik).
3. **B2, B3, B4**: Keşfet canlı arama, usta modu, iş tamamlama → ürün döngüsü kapanır (müşteri ister, usta teklif verir, iş biter, para serbest kalır).
4. **B5**: gerçek ödeme (üye işyeri hesabı hazır olunca).
5. **B12, D1–D3**: ikon/splash, mağaza hesapları, gizlilik sayfaları → TestFlight / kapalı test.
6. **B6, B7, B8, B9**: push, kapak görselleri, profil düzenleme, talebe fotoğraf.
7. **B10, B11, geri kalan P2**.
