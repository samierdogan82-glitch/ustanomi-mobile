# Ustanomi — uygulama ve yönetim paneli eksik listesi (1 Aralık 2026)

Kapsam: mobil uygulama (`flutter_app/`), uygulamanın kullandığı API (`api/`, `includes/`) ve yönetim paneli (`admin/`, `api/admin/`).
Sunucu kurulumu, hosting, mağaza/ödeme/SMS hesapları **bu listede yok** (bkz. GitHub master `docs/REMAINING.md`).
Kaynak: `feat/story-highlights` dalında salt-okunur kod denetimi. Önemli bulgular kodda tek tek doğrulandı; "(doğrulanmadı)" yazanlar çalıştırılarak denenmedi.
Not: GitHub master'da bu dalda olmayan 8 commit var (PayTR, ödeme paketi). Finans maddeleri birleştirmeden sonra yeniden kontrol edilmeli.

Önem: **K** kritik (güvenlik/para, önce bu) · **Y** yüksek · **O** orta · **D** düşük

---

## 0. KRİTİK — önce bunlar (güvenlik ve para)

> ✅ K1–K19 tamamı yerel dallarda düzeltildi (feat/story-highlights, 1 Aralık 2026); testler yerelde geçti, CI/canlı doğrulaması henüz yok.

| # | Sorun | Yer |
|---|---|---|
| K1 | Herhangi bir giriş yapmış kullanıcı, tarafı olmadığı işi `PENDING_PAYMENT→FUNDS_HELD_IN_POOL` (ödenmiş gibi) ve `FUNDS_HELD_IN_POOL→REFUNDED` (iade edilmiş gibi) yapabiliyor. Sahiplik yalnız WORK_IN_PROGRESS / RELEASED / DISPUTED için kontrol ediliyor. CLAUDE.md invariantını ("yalnız imzalı webhook") ihlal ediyor | `api/escrow_jobs.php:259-279` |
| K2 | `create_request` ile müşteri, ustası olmayan ve tutarını kendi belirlediği iş açabiliyor; K1 ile birleşince sahte "havuzda" işler | `api/escrow_jobs.php:184-222` |
| K3 | Kısmi uzlaşmada müşteriye kısmi iade yapılıyor ama işlem tam tutarla RELEASED_TO_MASTER oluyor → ustaya tam ödeme (çifte ödeme) | `api/admin/disputes.php:114-118,176-181`, `api/admin/finance.php:28` |
| K4 | Başka ustanın handle'ı ile `pro_showcase.php` POST → o ustanın profil satırı güncellenir (unvan, şehir, fiyat menüsü) | `api/pro_showcase.php:76-99` |
| K5 | `share_talent` handle'ı istemciden alıyor → başka ustanın @handle'ıyla gönderi; sahte `likes_count=1`, hız sınırı yok | `api/talent_feed.php:101-125` |
| K6 | KYC kimlik/sertifika belgeleri, talep ve hasar fotoğrafları `uploads/documents` altında herkese açık URL'de (yalnız betik çalıştırma engelli) | `api/upload_document.php:90`, `uploads/documents/.htaccess` |
| K7 | DM fotoğrafları `/uploads/dm/…` altında kimlik doğrulamasız; hesap silinince dosya kalıyor | `includes/messaging.php:167-173` |
| K8 | Silinen gönderi, silinen ve süresi dolan hikâye dosyaları herkese açık URL'de kalıyor; temizleme işi yok | `api/social.php:580`, `api/stories.php:493` |
| K9 | Uyuşmazlık kararı tek FINANCE yöneticisiyle tam iade/serbest bırakma yapıyor (çift imza atlanıyor); DISPUTED iş escrow ekranından manuel serbest bırakılabiliyor, dispute kapanmıyor | `api/admin/disputes.php:73-184`, `api/admin/escrow.php:123` |
| K10 | Sağlayıcı iadesi DB işlemi içinde çağrılıyor; sonra hata olursa para iade edilmiş ama kayıt HELD kalıyor, yeniden iade edilebilir | `api/admin/escrow.php:224`, `api/admin/disputes.php:170` |
| K11 | Yönetici `linked_user_id` boşsa "kendi işine karar" kontrolü hiç çalışmıyor; tek SUPER_ADMIN sınırsız FINANCE hesabı açıp çift imzayı delebilir | `api/admin/admins.php:26-60`, `includes/admin-security.php:200` |
| K12 | Panel `Idempotency-Key` göndermiyor → escrow talep/onay, uyuşmazlık kararı, ödeme paketi canlıda hep 400 | `admin/admin-app.js:1045-1054` |
| K13 | `become_pro` KYC beklemeden rolü MASTER yapıyor → kişi müşteri olarak açtığı işleri göremiyor/onaylayamıyor, havuzdaki parası kilitleniyor | `api/me.php:197` |
| K14 | Hesap silme: KYC belgeleri (dosya+satır), IBAN (`pro_payout_profiles`), talep telefonları, bildirimler, DM dosyaları, `story_views`, `user_blocks`, yorumlar silinmiyor | `includes/account-deletion.php:50-103` |
| K15 | Ödeme bekleyen (FUNDS_HELD) işte müşteri iptal veya itiraz edemiyor; usta "bitirdim" diyemiyor, otomatik serbest bırakma yok → para süresiz kilitli. Ödeme ekranı "işe başlamadan iptal ederseniz tam iade" taahhüdü veriyor ama akış yok | `includes/escrow-jobs.php:58-66`, `offers_screen.dart:309-312` |
| K16 | 3DS ödeme başarısız/iptal olursa talep OFFER_ACCEPTED, diğer teklifler REJECTED kalıyor; müşteri ne yeniden ödeyebiliyor ne başka teklif seçebiliyor | `api/payment_webhook.php:63-80`, `api/checkout.php:124-150` |
| K17 | Checkout idempotency sahiplikten önce kontrol ediliyor ve anahtar kullanıcıya bağlı değil → başkasının işlem kimliği/tutarı okunabiliyor | `api/checkout.php:41-60` |
| K18 | Usta IBAN'ını havuzda para varken ek doğrulama ve bildirim olmadan değiştirebiliyor; payout TCKN/unvanı KYC ile karşılaştırılmıyor | `api/pro_payout_profile.php:77-91` |
| K19 | Yerel dev sunucusunda harf duyarlılığı açığı (DÜZELTİLDİ `9e85f41`) | — |

---

## 1. MOBİL UYGULAMA

### 1.1 Genel / tüm uygulama
- ✅ Y Geri okları 6 ekranda çalışmıyor (`onPressed: () => backOrHome(context)` bir widget döndürüyor): İşlerim, Hukuki metinler, Canlı hediyeler, Profil düzenle (kayıttan sonra da kapanmıyor), Teklif ver, Bildirim tercihleri — `app/nav.dart:7`, `profile_edit_screen.dart:87,131`
- ✅ Y Sunucu metinleri HTML-kaçışlı (`e()`), uygulama çözmüyor: yorum, mesaj, talep, teklif, ad → "Ali&#039;nin" — `includes/pdo-security-bootstrap.php:105`
- ✅ Y 3DS ödeme adresi kaçırılıyor (`&` → `&amp;`) — `api/checkout.php:191`
- ✅ Y Çıkış/hesap değişiminde önceki hesabın işleri, mesajları, bildirimleri, kaydettikleri, beğenileri, yorumları, ödeme bilgisi, engellenenleri ekranda kalıyor — `account_sheets.dart:45,61,64`, `settings_screen.dart:113`
- ✅ Y CSRF token sunucu oturumu yenilenince tazelenmiyor → uygulama yeniden başlatılana kadar tüm yazma işlemleri 403 — `core/network/api_client.dart:110-115`
- ✅ Y Yasal metin sürümü uygulamaya gömülü; sunucu sürümü artırırsa eski sürümdeki herkes giriş/ödeme yapamaz, "güncelle" yönlendirmesi yok — `legal_texts.dart:22`, `includes/consent.php:19`
- Y Push bildirimi yok (FCM/APNs, `register_device` kullanılmıyor); 30 sn yoklama — `inbox_badges.dart:15`
- ✅ O Riverpod 3 hataları 10 kereye kadar sessizce tekrar deniyor (401/403 dahil); `retry` ayarı yok — `main.dart:8`
- ✅ O Hata metinleri ham ("ApiException(403, …)"): talepler, işler, teklifler, keşfet — `requests_screen.dart:64,280`, `jobs_screen.dart:53`, `offers_screen.dart:91`, `pro_offer_screen.dart:121`, `explore_screen.dart:112`
- ✅ O Oturum düşmesi (401) genel olarak ele alınmıyor; kullanıcı ölü oturumla "girişli" görünüyor — `api_client.dart:165-173`, `auth_controller.dart:272`
- ✅ O PHP oturum ömrü ayarlanmamış (varsayılan 24 dk boşta) → mobilde "hatırla" kısa sürede düşebilir (doğrulanmadı) — `pdo-security-bootstrap.php:29-37`
- ✅ O Route koruması yok: misafir `/jobs`, `/notifications`, `/messages/:code`, `/profile/edit`, ödeme bilgisi, engellenenler, yakın arkadaşlar, `/requests/new`, `/upload` sayfalarına girip 401 metni görüyor — `app/router.dart:71`
- ✅ O Açılışta oturum geri yüklenmeden akış açılıyor; kısa süre misafir görünümü yanıp sönüyor — `router.dart:69`, `app.dart:25`
- O Derin bağlantı yok (Android intent-filter, iOS Associated Domains); paylaşılan link uygulamayı açmıyor
- ✅ O Türkçe Material yerelleştirmesi yok (`flutter_localizations`): kopyala/yapıştır, "Back", ekran okuyucu etiketleri İngilizce — `app/app.dart:64-70`
- O Çevrimdışı algılama yok; tüm hatalar "Bağlantı kurulamadı"; zaman aşımında yeniden deneme yok — `api_client.dart:157` — ✅ kısmen: zaman aşımı / bağlantı yok ayrı metinlerle ayrıldı; bağlantı algılama (connectivity) yok
- O Çökme raporlama yok (`FlutterError.onError`, Sentry/Crashlytics) — `main.dart:6-9`
- ✅ O iPhone'da yatay yön açık, Android'de yön kilidi yok → dikey tasarım yatayda bozulabilir — `ios/Runner/Info.plist:56-60`
- D Görsellerde disk önbelleği ve `cacheWidth` yok; posterler tam çözünürlükte, her açılışta yeniden iniyor — `feed/poster_image.dart:41`
- D Türkçe harf: avatar baş harfinde `toUpperCase()` (i→I); arama `toLowerCase()` İ/I eşleştirmiyor — `account_sheets.dart:103`, `close_friends_screen.dart:79`, `ustanomi_domain.dart:532`
- D Yalnız koyu tema; büyük yazı tipinde sabit yükseklikler taşabilir (doğrulanmadı) — `floating_nav.dart:162`, `theme.dart:96`
- D Ayarlar "Sunucu" satırı API adresini herkese gösteriyor — `settings_screen.dart:67-71`
- D Android namespace `com.ustanomi.ustanomi_flutter` ≠ applicationId `com.ustanomi.app`; iOS `CFBundleName` `ustanomi_flutter`; `ITSAppUsesNonExemptEncryption` yok; `allowBackup` varsayılan açık (doğrulanmadı)
- D AndroidManifest'te kamera/mikrofon izinleri açıkça yok, eklentinin eklemesine güveniliyor (doğrulanmadı)
- Web demosu: yüklemeler (`MultipartFile.fromFile`) ve yerel dosya gösteren 10+ ekran (`dart:io File`) web'de çalışmıyor; 3DS webview web'de yok; video üstü dokunuşlar web'de çalışmıyor

### 1.2 Giriş / hesap / KVKK
- O Doğrulama yanıtında `userId` yoksa `id:0` sahte kullanıcı kaydediliyor ve hesap listesine giriyor — `auth_controller.dart:364-366`
- O "Hesap ekle" önce oturumu kapatıyor; kullanıcı vazgeçerse çıkış yapmış kalıyor — `account_sheets.dart:63-65`
- O Oturumda kullanıcı varken başka numarayla OTP doğrulanınca eski hesapta kalınıyor, onay kaydı yanlış hesaba — `api/verify_otp.php:82`
- O Misafirin "Teklif al" akışında hedef usta ve kategori kayboluyor; talep şehri "İstanbul" ve aciliyet sabit — `router.dart:399-401`, `api/verify_otp.php:144-146`
- O OTP telefon sınırı DB hatasında açık kalıyor (fail-open); IP başına 5/5 dk, CGNAT'ta ortak IP'li kullanıcılar kilitlenebilir (doğrulanmadı) — `api/send_otp.php:16,54-57`
- O Hesap silme: OTP/yeniden doğrulama istemiyor; PENDING_PAYMENT işi engellemiyor; her hata 409 "aktif havuz" olarak dönüyor ve ham hata mesajı gösteriliyor; diyalog "talepleriniz silinir" diyor ama silinmiyor — `api/delete_account.php:22,30-35,70-78`, `settings_screen.dart:175`
- O KVKK "verilerimi indir" (m.11) yok
- O Yasal metinler uygulamaya sabit; sunucuda sürüm değişse kullanıcı eski metni "kabul ediyor" — `legal_texts.dart`
- D Silme sonrası kullanıcı Ayarlar'da misafir kalıyor; yükleniyor göstergesi ve çift dokunma koruması yok — `settings_screen.dart:102-120`
- D Çıkış CSRF istiyor; hata yutulup çerez siliniyor, sunucu oturumu açık kalıyor; `signOut` istisnasında `resetSession` çalışmıyor — `api/me.php:55`, `auth_controller.dart:441-448`
- D Onay ekranında yalnız ApiException yakalanıyor, başka hatada ekran kilitli kalıyor — `consent_widgets.dart:129`
- D Yasal metin tarihi "28 Kasım" ile sürüm `2026-11-29` tutarsız — `legal_texts.dart:11,22`
- D Giriş yanıtında handle/avatar/KYC yok; profil `refreshUser`'a kadar eksik — `api/verify_otp.php:118-129`

### 1.3 Akış (feed) ve video
- Y Liste her değiştiğinde (sayfa yükleme, yeni yükleme) tüm video oynatıcılar yeniden kuruluyor; izlenen video baştan başlıyor — `feed/video_pool.dart:23-37`
- Y Sunucu videoyu dönüştürmüyor: iPhone HEVC/.mov olduğu gibi yayınlanıyor (birçok Android ve web'de oynamaz), `faststart` yok, HLS yok — `includes/video-upload.php:79-121`
- Y Sunucu video süresini ölçmüyor, istemcinin `durationMs`'ine güveniyor; gönderilmezse sınırsız video — `api/talent_video_upload.php:51`, `api/stories.php:555`
- O Akış yanıtında ad, şehir, puan, doğrulama rozeti, yorum sayısı yok → puan 0, rozet yok, yorum sayısı 0 — `api/talent_feed.php:63-80`
- O Videosu/fotoğrafı olmayan metin gönderileri sayfada dönüyor; sayfanın tamamı elenirse "Henüz video yok" ve sonraki sayfa yüklenmiyor — `talent_feed.php:27`, `feed_repository.dart:76`
- O Yüklenen yeni gönderi sayfa yenilenince akışta iki kez görünüyor — `feed_repository.dart:244`
- O Misafir beğeni/kaydet → giriş yerine hata mesajı — `feed_screen.dart:454-464`
- O "Teklif al" usta hesabına ve kendi gönderisine de çıkıyor (sunucu reddediyor) — `feed_screen.dart:570`
- O Video hatasında yalnız ikon; yeniden dene yok — `feed_screen.dart:398`, `video_pool.dart:85`
- O Silinen video tekrar yüklenince "zaten var" diyor, paylaşılamıyor — `talent_video_upload.php:96`
- O `work_with_you`: hız sınırı, gönderi görünürlüğü, engel ve kendine talep kontrolü yok; hata mesajı sızıyor — `talent_feed.php:228,291`
- D Feed OFFSET sayfalaması sıra değişince gönderi atlıyor — `includes/feed.php:8`
- D Elle duraklatılan video uygulamaya dönünce yeniden oynuyor; diğer sesleri kısmıyor — `video_pool.dart:73,104`
- D Paylaşım yalnız metin, gönderi bağlantısı yok — `feed_screen.dart:465`
- D Oynat/duraklat ekran okuyucuda yok; küçük dokunma hedefleri (22/30 px) — `feed_screen.dart:377,636`

### 1.4 Yükleme / kamera / taslak
- O Yüklemede iptal yok (`cancelToken` var, kullanılmıyor), arka plan ve devam ettirme yok; iOS'ta arka plana alınınca 100 MB yükleme kopar; sayfadan çıkışta uyarı yok — `upload_repository.dart:184,205`
- O ffmpeg yoksa kırpma 503 `TRIM_UNAVAILABLE`; uygulama bu hatayı ayrı ele almıyor, 60 sn üstü video paylaşılamıyor — `upload_screen.dart:417`
- O Fotoğraf gönderisinde idempotency yok → yeniden denemede çift gönderi — `api/talent_photo_upload.php:93`
- O 10×12 MB fotoğrafın hepsi bellekte yeniden kodlanıyor (memory_limit riski, doğrulanmadı) — `talent_photo_upload.php:47-55`
- O ffmpeg çağrılarında zaman aşımı yok — `includes/video-upload.php:262,330`
- O Kamera ekranı uygulama arka plana gidince kamerayı bırakmıyor; kayıt sırasında geri tuşu engellenmiyor — `recorder_screen.dart:124-148`
- O Taslaklar mutlak dosya yolu saklıyor (iOS güncellemesinde kaybolur), hesaba göre ayrılmıyor, eski kapak kopyaları silinmiyor, `index.json` atomik yazılmıyor — `upload/drafts.dart:139-170`
- D Fotoğraf gönderisinde kamera, sıralama, taslak yok; fazla seçilen fotoğraf sessizce atılıyor — `photo_upload_screen.dart:22-24`
- D Kapak üretimi sürerken "Tamam" kapağı kaybettiriyor; editör açıkken alttaki önizleme de oynuyor — `clip_edit_screen.dart:143`, `upload_screen.dart:159`
- D Aynı dosyanın eşzamanlı iki yüklemesinde 500 — `talent_video_upload.php:177`
- D ffmpeg yoksa ve istemci kapak üretemediyse grid siyah — `talent_video_upload.php:142`
- D Taslaklar ekranında yeniden dene yok — `drafts_screen.dart:72`

### 1.5 Hikâye / yakın arkadaş / öne çıkanlar
- O "Hikâye ekle" müşteri ve misafire de görünüyor, `/stories/new` korumasız; yükleme sonunda 403 — `stories_bar.dart:33,127`, `router.dart:220`
- O Hikâye çubuğunda hata/yükleniyor durumu yok, hata yutuluyor — `stories_bar.dart:20`
- O `expiresAt` okunmuyor; önbellekteki süresi dolmuş hikâye açılabiliyor — `stories_models.dart:183`
- O Video hatasında sonsuz spinner, zamanlayıcı ilerliyor; görsel yüklenmeden süre başlıyor; buffer'da takılınca durmuyor — `story_viewer_screen.dart:126-133,434`
- O Soru yanıtları penceresinde hata dalı yok (sonsuz spinner) — `story_viewer_screen.dart:239`
- O Hikâyeyi görenler listesi yok (tablo var, uç yok); hikâyeye DM ile yanıt, tepki, sessize alma, paylaşma yok — `api/stories.php:149-270`
- O Hikâye akışı en eski 500 ile sınırlı, en yeniler kesiliyor — `api/stories.php:156`
- O `story_media.php` oturum kilidini bırakmadan dosya akıtıyor (paralel istekler sıraya giriyor); ETag yok — `api/story_media.php:18,71-85`
- D Yakın arkadaş seçim kaydı işlem dışında yazılıyor; hata olursa hikâye yalnız sahibine görünür — `api/stories.php:611-616`
- D `view` ve `delete` hız sınırı yok; create sınırı tekrar denemeleri sayıyor — `api/stories.php:435,490,513`
- D Hikâye başlığı create yanıtında kaçışlı, akışta ham — `api/stories.php:627`
- D Sonraki hikâye önceden yüklenmiyor; erişimi kalkan kişi açıklamasız kırık ikon görüyor — `story_viewer_screen.dart:103,456`
- D Soru yanıtı bildirimi `NEW_COMMENT` tipinde (doğrulanmadı) — `api/stories.php:485`
- D Dokunma bölgeleri ekran okuyucuyla kullanılamıyor — `story_viewer_screen.dart:305`
- D Misafir her hikâyede 401 alan `view` isteği atıyor — `story_viewer_screen.dart:136`

### 1.6 Sosyal (yorum, takip, beğeni, profil)
- O Mention kuralı farklı: uygulama handle'da "." kabul ediyor, sunucu etmiyor → bağlantı 400, bildirim yanlış kişiye — `linked_text.dart:37`, `includes/social.php:293`
- O Beğeni ve kaydetmede engel kontrolü yok (takipte var) — `api/social.php:303-357`, `talent_feed.php:181`
- O Takip/bırak tekrarında her seferinde bildirim (sel); askıdaki usta takip edilebiliyor — `api/social.php:317,353`
- O Yorum düzenleme yok; video sahibi başkasının yorumunu silemiyor/gizleyemiyor; yorumdan yazarı engellemek mümkün değil — `api/social.php:440`, `includes/social.php:233`
- O Akıştan ve yorumdan engelleme yok (yalnız profil ve DM) → müşteriler pratikte engellenemiyor
- O Mention otomatik tamamlama, hashtag arama ve trend yok — `comments_sheet.dart:331`
- O Bildirimler gönderiye/yoruma değil profile gidiyor; yorum beğenisine bildirim yok; yanıt + mention çift bildirim — `api/social.php:413`
- O Engellenen profilde videolar, yorumlar, öne çıkanlar ve "Servis talebi" butonu görünmeye devam ediyor; engel sonrası akış/keşfet/yorumlar yenilenmiyor — `pro_profile_screen.dart:351-377`
- O Sayfalama yok: yorumlar 100, takipçi 500, kaydedilen/beğenilen 100, yorumlar(inceleme) 50, profil 60 — `api/social.php:100-280`, `api/reviews.php:66`
- O Profil gönderi sayısı ve toplam beğeni en fazla 60 gönderiden hesaplanıyor — `api/social.php:188`
- O "N yorum" yüklenen listeden sayılıyor, `comments_count` ile tutmuyor; admin üst yorumu gizleyince yanıtlar sayılmaya devam ediyor — `comments_sheet.dart:238`
- O Müşterinin paylaşımları profilinde kalmıyor (müşteri profil satırı oluşmuyor), `@uzman_N` 404 — `social/own_posts.dart:34`, `api/me.php:116`
- O Usta profilinde avatar yok (sunucu göndermiyor) — `pro_profile_screen.dart:222`, `api/social.php:178`
- O `pro_showcase` fiyat menüsü boyut/şema kontrolsüz saklanıyor; hız sınırı yok; handle değiştirilemiyor — `api/pro_showcase.php:50-80`
- O Herkese açık inceleme listesi müşteri ve iş kimliğini veriyor — `includes/reviews.php:157-168`
- O Takipçi listesinde müşterilerin tam adı ve avatarı ustaya görünüyor (incelemelerde maskeli; bilinçli olabilir) — `api/social.php:269-288`
- D Silinmiş gönderinin yorumları id ile okunabiliyor — `api/social.php:93-101`
- D Engelleme: var olmayan/olan kimliği ayırt ettiriyor; yöneticiler de engellenebiliyor — `api/social.php:530-534`
- D Şikâyet: tekrar kontrolü yarışa açık (unique yok), kapanan şikâyet hemen yeniden açılıyor; ayrıntı yalnız "Diğer"de; nefret/şiddet/telif/çocuk güvenliği nedenleri yok; şikâyet sonrası engel önerisi ve gizleme yok — `api/report_content.php:62`, `report_sheet.dart:125`
- D İnceleme şikâyeti demo modda hata (`JOB_REVIEW` listede yok) — `report_repository.dart:20-26`
- D Yorum silmede ve engel kaldırmada onay yok; yorum hatasında yeniden dene yok; misafir yorum/şikâyet menülerini görüp 401 alıyor
- D Yeni yanıtta handle boş dönüyor; sabitleme kaldırılınca sıra eski haline dönmüyor — `api/social.php:424`, `comments_sheet.dart:176`
- D Gizli hesap kavramı yok; yorumlarda telefon/platform dışı iletişim filtresi yok (doğrulanmadı)
- D Usta kendi puan ve yorumlarını kendi profilinden göremiyor; `canReview` ucu kullanılmıyor
- O Performans: engel filtresi indeks kullanmıyor; profil grid'i `shrinkWrap` ile 60 kutuyu birden kuruyor — `includes/social.php:136`, `video_grid.dart:34`

### 1.7 Keşfet / arama
- ✅ Taksonomi 3 kademe: alan (6 küme, ikon+renk) → meslek (30) → hizmet (`core/professions.dart` `kProfessionServices`, her meslekte ≥4); sunucu `profession=` (`profession_title`) ve `service=` (başlık/açıklama LIKE) filtreliyor
- ✅ Bölge: 81 il, 7 bölge, 10 büyük ilin ilçeleri (`core/areas.dart`), "Tüm Türkiye"; Keşfet'te bölge pili + arama kutulu seçici; sunucu `district=` (ilçe yalnız iliyle); usta profili ilçe seçiyor (`me.php` `district`, migration `2026_12_21_profile_district.sql` yer tutucu "Kadıköy" varsayılanını kaldırdı). Konum izni istenmiyor.
- ✅ Sekmeler: Kategoriler / Uzmanlar / Hızlı erişim (Yakınımda, Acil 7/24, En yüksek puan, Hızlı yanıt, Bütçe dostu, Onaylı & e-Fatura, Uzaktan hizmet, Garantili işler, Deneyimli ustalar, Yeni ustalar)
- ✅ Kategoriler sekmesi sosyal medya düzeni: hikâye halkası gibi alan baloncukları, "Son aramalar" (oturum içi, 8 kayıt), # etiketli popüler hizmet karuseli (2 sıra), Keşfet mozaiği (1 büyük + 2 küçük kart, dönüşümlü), "Şehrinde ara" çipleri, alan başına yatay meslek şeritleri + "Tümünü gör"
- ✅ Ek filtreler (sunucu sütunlarıyla): çalışma şekli yerinde/uzaktan/atölyede/karma (`pro_social_profiles.work_mode`, yerinde/uzaktan isteği karmayı da getirir), işçilik garantisi (`warranty_months`), en az değerlendirme / tamamlanan iş (`rating_count`, `work_requests_count`), ilan türü video/fotoğraf (`media_type`), yeni katılan 7/30/90 gün (`users.created_at`); sıralamaya "En çok beğenilen"; usta profil düzenlemede çalışma şekli + garanti (migration `2026_12_22_profile_work_mode_warranty.sql`)
- ✅ Filtreler: fiyat aralığı (bant + alt/üst, ters aralık düzeltilir), yanıt süresi, 7/24, şu an açık (AUTO saat içinde açık sayılır: `marketplace_open_now_sql`, `isOpenNow`), en az puan (4+/4,5+/5), onaylı, e-Fatura; aktif filtre çipleri tek tek kaldırılır; sıralama 7 seçenek (+ en yeni, en yüksek fiyat, en çok iş alan); sonuç başlığı "N uzman · bölge"; boş durumda "Tüm Türkiye'de ara" / "Talep oluştur"
- ✅ Arama metni artık meslek, il ve ilçede de arıyor; `%`/`_` kaçırılıyor (`marketplace_like`); sahte İstanbul/Kadıköy/5 dk varsayılanları kaldırıldı; kutucuklarda ekran okuyucu etiketi var
- ✅ Her meslek grubuna hitap: yeni alan "Sanat & Yaratıcılık" (resim, müzik dersi, el sanatları, dans/tiyatro, yazarlık/çeviri, seslendirme; hediye merdiveni + ENUM migration `2026_12_23_cluster_arts_creative.sql`), yeni meslekler (video kurgu, masaj, psikolojik danışmanlık, kariyer koçluğu); Keşfet/ana sayfa metinleri "usta" yerine "uzman/profesyonel"
- ✅ Renkler: seçili çip düz amber + koyu yazı (tema `chipTheme`), filtre sayfası koyu zemin + ikonlu renkli bölüm başlıkları; Keşfet kutucuklarında kapak fotoğrafı (sunucu `posterUrl`, demo: Lorem Picsum)
- ✅ Paylaşım hediyeleri (seviyeli): bkz. REFERANS_ENTEGRASYON §6
- O `escrowEligible`, `urgencyCode` sabit (sunucuda sütun yok); `proName` aslında handle; tam metin indeks yok; aynı usta birden çok gönderiyle çıkabiliyor
- D Sayfalama ve aşağı çekip yenileme yok (sunucu 50); `proUserId` okunmuyor; kart gönderi yerine profili açıyor — `marketplace_repository.dart`

### 1.8 Talepler / teklifler
- O Usta "Hizmet talebi oluştur"u görüyor, sunucu reddediyor — `create_sheet.dart:49`
- O KYC'siz usta panelinde ham 403; KYC'ye yönlendirme yok — `requests_screen.dart:276-287`
- O Usta için "Tekliflerim" görünümü yok; atanan talepler listeden düşüyor — `requests_screen.dart:289`
- O Aynı usta aynı talebe sınırsız teklif verebiliyor (her biri bildirim); teklif geri çekme, düzenleme, karşı teklif yok — `api/pro_offers.php:159`
- O Teklif fiyatına üst ve alt sınır yok (float taşma) — `api/pro_offers.php:109`
- O Teklif verirken talep kilitlenmiyor; kabul ile aynı anda gelen teklif sonsuza dek PENDING — `pro_offers.php:119-173`
- O Süresi dolan talepte bekleyen teklifler kapanmıyor, kimseye bildirim gitmiyor — `leads.php:49`
- O DRAFT talep açılabiliyor ama yayınlanamıyor/iptal edilemiyor; talep düzenleme yok — `leads.php:252`
- O Bildirimden kapanmış talebin teklif sayfası açılınca boş form çıkıyor, gönderim 409 — `pro_offer_screen.dart:92`
- O Kabul butonu talep iptal/süresi dolmuş ya da teklif reddedilmiş olsa da aktif — `offers_screen.dart:116,146`
- O Talep oluşturmada idempotency yok → tekrar denemede çift talep ve çift bildirim — `leads.php:297`
- D Talep listesinde sayfalama yok (100); talepte adres alanı yok, usta müşteriye ulaşamıyor (telefon maskeli) — `escrow-jobs.php:33`, `leads.php:304`

### 1.9 Ödeme / iş / itiraz / değerlendirme
- O 3DS iptal edilse de talep uygulamada "kabul edildi" — `offers_screen.dart:48-54`
- O Kabul sırasında talebin süresi kontrol edilmiyor — `api/checkout.php:79`
- O Sağlayıcı çağrısı DB işlemi içinde; sonradan hata olursa çekim yapılmış ama kayıt yok (doğrulanmadı: sahte sağlayıcı) — `checkout.php:119`
- O `subMerchantId` zorunlu ama hiçbir şeyle karşılaştırılmıyor; ustanın KYC/ödeme/askı durumu kabulde tekrar kontrol edilmiyor — `checkout.php:21-24`
- O Müşteri itirazdan serbest bırakınca itiraz kaydı açık kalıyor, uygulama "itiraz açık" demeye devam ediyor — `escrow_jobs.php:273`, `job_models.dart:214`
- O Onay escrow işlemini HELD'den çıkarmıyor, ödeme kaydı yok ama "aktarıldı" deniyor — `escrow_jobs.php:281`, `jobs_screen.dart:107`
- O Hasar kanıtı sınırı sunucuda yok, karar sonrası da yüklenebiliyor; 5'lik sınır iki tarafa ortak (müşteri 5 yüklerse usta ekleyemez) — `upload_document.php:64-79`, `dispute_screen.dart:457`
- O VKN için checksum yok (hazır fonksiyon kullanılmıyor) — `includes/payout.php:57`, `payout_profile.dart:84`
- O Makbuz/dekont yok, işlem kimliği saklanmıyor; ödeme tarihi ve hizmet bedeli faturası görünmüyor — `offers_screen.dart:40-68`
- O Ön bilgilendirmenin işleme özgü kopyası (fiyat, usta, cayma) tutulmuyor; müşteri sonradan göremiyor — `includes/consent.php:183`
- O İade ile kapanan işler değerlendirilemiyor; karar sonrası itiraz detayı görünmüyor — `includes/reviews.php:18`, `jobs_screen.dart:193`
- O Değerlendirme düzenlenemiyor/silinemiyor, süre sınırı yok; usta yanıtı tek seferlik; bildirim tipi yanlış (JOB_STATUS) — `api/reviews.php:164,207`
- D %88/%12 hesabı istemcide taban, sunucuda yuvarlama → 1 kuruş sapma — `ustanomi_domain.dart:225`
- D Bildirim yönlendirmeleri: REFUNDED, talep süre dolumu, 3DS başarısı için bildirim yok; kabul/başladı/onay/karar genel `/jobs`'a gidiyor (karar itiraz ekranına gitmeli) — `includes/notifications.php`
- D Bildirimden açılan itiraz, iş ilk 100'de değilse "bulunamadı" — `dispute_screen.dart:62-74`
- D Onay/başlat butonları işlem sürerken kilitlenmiyor (çift dokunuşta hata) — `jobs_screen.dart:87`
- D Geçersiz geçiş dahil her hata 403 — `escrow_jobs.php:336`
- D İş tarihleri UTC olarak okunmuyor (3 saat kayma) — `job_models.dart:45`
- D KYC belgesinde kamera ve PDF seçeneği yok, 5 MB ön kontrolü yok — `kyc_documents_repository.dart:66`
- D Metin uzunluğu istemcide UTF-16, sunucuda karakter sayılıyor (emoji farkı) — `job_models.dart:147`
- D LEAD_PHOTO 5 sınırı eşzamanlı yüklemede aşılabilir; DAMAGE_REPORT iş kimliği olmadan kabul ediliyor — `upload_document.php:49-53`

### 1.10 Mesajlar / bildirimler
- O "Mesaj gönder" mevcut sohbeti açmıyor; misafir kontrolü yok — `chat_screen.dart:105-110`
- O Gelen kutusu 50, sohbet son 100 mesaj; eskiler yüklenemiyor — `api/dm_chat_escrow.php:154,222`
- O Gönderim ile yoklama yarışıyor, aynı mesaj iki kez görünüyor — `chat_screen.dart:137-150`
- O 4 sn ve 30 sn yoklama uygulama arka plandayken de çalışıyor (pil/veri) — `chat_screen.dart:93`, `inbox_badges.dart:30`
- O Fotoğraf gönderiminde ApiException dışı hatada balon sonsuza dek "saat" ikonunda — `chat_screen.dart:204`
- O Bildirim ekranında ve mesaj isteklerinde yeniden dene yok; "tümünü okundu say" hata yakalamıyor — `notifications_screen.dart:96,105`, `inbox_screen.dart:220`
- D Engellenen kişiyle sohbet doğrudan bağlantıyla açılabiliyor — `dm_chat_escrow.php:211-217`
- D Proforma tutarına üst sınır yok; mesaj ekleme işlem içinde değil; okundu işareti geleceğe atılabiliyor — `dm_chat_escrow.php:242,302,363`
- D Her DM ayrıca bildirim açıyor, bildirim listesi DM ile doluyor — `dm_chat_escrow.php:401`
- D Bildirim tercihlerinde yeniden dene yok; sunucunun değiştirilebilir liste bilgisi yok sayılıyor — `notification_prefs.dart:94`
- D Sekme rotaları `push` ile açılıyor (çift sayfa olabilir, doğrulanmadı) — `notifications_screen.dart:78`

### 1.11 Profil / ayarlar
- O Profildeki talep/teklif sayacı ustada yanlış (pazardaki açık talepleri sayıyor); KYC'siz ustada 403 tekrarı ve sessiz "0/0" — `profile_screen.dart:306-329`
- D Profil sekmelerinde yeniden dene ve aşağı çekip yenileme yok — `profile_screen.dart:45,72,104`
- D Ayarlar'da canlı yayın olmadan "Canlı yayın hediyeleri" girişi — `settings_screen.dart:58`
- D Destek yalnız e-postayı kopyalıyor (`mailto` yok) — `settings_screen.dart:95`

---

## 2. YÖNETİM PANELİ

### 2.1 Tüm modüller
- Y `Idempotency-Key` gönderilmiyor (K12)
- Y Self-dealing reddinin denetim kaydı kayboluyor (işlem içinde exit → rollback) — `escrow.php:122,184`, `disputes.php:102`, `finance.php:155,208`, `kyc.php:98`, `business_review.php:102`
- O Listeler sunucu sayfalaması kullanmıyor; yalnız ilk 50 kayıt — `admin-live-data.js:180-284`
- O İşletme Profilleri dışında yükleniyor/boş/hata durumu yok — `admin-app.js:593-608`
- O İşlem düğmeleri yetkisiz rollere de görünüyor (yalnız tıklayınca uyarı); `me` yanıtındaki izinler kullanılmıyor
- O Self-dealing kontrolü olmayan işlemler: kullanıcı askı/rozet/not/silme, moderasyon, canlı yayın durdurma
- O Hassas okumalar denetim kaydına yazılmıyor: moderasyonda özel DM metinleri, kullanıcı detayı, escrow geçmişi, ödemeler
- O Yalnız giriş/TOTP hız sınırlı; `reveal_pii`, finans dışa aktarım, `verify_chain` (tüm tabloyu tarar) sınırsız
- O Panel sayfalarında CSP ve HSTS yok; giriş sayfası satır içi betik kullanıyor
- O Global hata yakalayıcı yok: istemci boş 500 alıyor; `admins.php:48` her DB hatasını "e-posta var" diye döndürüyor
- O Tarihler saat dilimi belirtilmeden ham UTC gösteriliyor (denetim, talep, işletme)
- O Business dışındaki 16 Tabulator tablosu telefonda yatay kaydırma istiyor
- O Modal: `aria-labelledby` yok, Esc kapatmıyor, odak tuzağı yok, kapanınca odak geri dönmüyor (business hariç odak taşınmıyor)
- D Ham enum ve hata kodları gösteriliyor (SUPER_ADMIN, PENDING_REVIEW, IDEMPOTENCY_KEY_REQUIRED)
- D Sunucudan maskeli gelen değer yeniden maskeleniyor (telefon "****", TCKN "*****") — `admin-app.js:619,743`
- D Input odağında outline kaldırılmış; nav'da `aria-current` yok; kullanıcı arama alanında etiket yok; grafiklerde metin alternatifi yok; durum yalnız renkle
- D Modal başlığında çift kaçış (`&amp;`) — `admin-app.js:1202`
- D `loadLiveData` yorumu "önceki veri korunur" diyor ama boş veri döndürüyor — `admin-live-data.js:287`

### 2.2 Giriş / oturum / yöneticiler
- Y "Yeni Yönetici Ekle" çalışmıyor; rol değiştirme, aktif/pasif, 2FA sıfırlama ekranı yok; yeni yöneticinin 2FA kurulum bilgisi panelde gösterilmiyor — `index.html:278`, `api/admin/admins.php`
- Y Yönetici çerezi `path=/` ve aynı kökende: uygulama tarafında bir XSS, CSRF token'ı okuyup panel işlemlerini yapabilir — `includes/admin-security.php:61-68`
- O TOTP tekrar kullanım koruması yok (±30 sn) — `admin-security.php:369-380`
- O E-postayı bilen biri 5 denemede yöneticiyi 15 dk kilitleyebiliyor; hata sayacı yalnız başarılı girişte sıfırlanıyor — `api/admin/auth.php:42-51`
- O Proxy arkasında `X-Forwarded-Proto` dikkate alınmıyor → çerez Secure ve `__Host-` öneki olmadan — `admin-security.php:52-58`
- O Hareketsizlik için uyarı/geri sayım yok; çıkış isteği beklenmeden sayfa kapanıyor — `admin-app.js:1420-1431`
- O TOTP 429 ve NO_PENDING_LOGIN mesajsız; ekran "kod hatalı" diyor, geri dön yok (döngü) — `auth.php:73`, `login.html:91`
- O `?preview=1` herkese açık: gerçekçi yönetici adları/e-postaları, örnek TCKN/IBAN gösteriyor; önizlemede uyuşmazlık kararı "kaydedildi" diyor — `admin-app.js:38,458,933`
- O Komisyon oranını (%30'a kadar) tek SUPER_ADMIN değiştirebiliyor, ileri tarihli sürüm iptal edilemiyor — `api/admin/settings.php:70-97`
- D Yönetici oluşturma/rol değişimi gerekçe istemiyor; "son SUPER_ADMIN" koruması yok; şifre/TOTP sıfırlama ucu yok — `admins.php:52,83,87-96`
- D Giriş: buton istek sırasında kilitlenmiyor, `autocomplete="one-time-code"` yok, kilitli hesap "şifre hatalı" diyor
- D `bootstrapAuth` ağ hatasında boş sayfa bırakıyor — `admin-app.js:469-471`
- D Başarısız girişler her seferinde denetim tablosunun son satırını kilitliyor (serileşme) — `admin-security.php:229`
- D CSRF reddi, hareketsizlik iptali, TOTP kurulum eksikliği denetime yazılmıyor

### 2.3 Gösterge paneli
- O KPI yüklenmezse "NaN ₺" ve "undefined" — `admin-app.js:502-523`
- O KPI iadeleri hariç tutuyor, grafik dahil ediyor; "ciro" HELD/PENDING tutarları da içeriyor — `api/admin/dashboard.php:20-41`
- O "Son 24 saat" etiketi var, sunucu UTC takvim günü kullanıyor — `admin-app.js:504`
- O Hediye grafiği son 500 kayıttan; sunucunun `split_report`'u kullanılmıyor — `admin-app.js:572`
- D Bekleyen çift onay gösterilmiyor; boş günler doldurulmuyor; tarih MM-DD; %85/%15 sabit; istemci KPI semantiği sunucudan farklı

### 2.4 Kullanıcılar
- Y KVKK silme kuyruğu her hesabı "silinebilir" gösteriyor; `deletion_queue` ucu kullanılmıyor — `admin-app.js:695-700`
- O `process_deletion` silme talebi olmadan da herhangi bir hesabı anonimleştirebiliyor; oturum iptali ve KYC/not/avatar temizliği yok (doğrulanmadı) — `api/admin/users.php:212-243`
- O Arama/filtre yalnız yüklü 50 kayıtta; detay sunucudan çekilmiyor, notlar görünmüyor — `admin-app.js:611,669`
- O Rozet, kişisel veri gösterme, detay için ekran yok — `users.php:90,152,188`
- O Not kaydetme yetki kontrolü yok (FINANCE düğmeyi görüyor, 403) — `admin-app.js:678`
- D "verified" rozeti müşteriye de verilebiliyor; askıdaki hesaba tekrar askı; LIKE kaçırılmıyor; askı/kaldır etiketi aynı

### 2.5 KYC
- O Onay tek tıkla, onay sorusu yok, gerekçe boş — `admin-app.js:769`
- O Belge görüntüleme ekranda yok; yalnız bekleyenler, en fazla 200 — `api/admin/kyc.php:22,48-74`
- D KYC belge yanıtı CSP yüzünden PDF görüntüleyiciyi engelleyebilir (doğrulanmadı) — `kyc.php:68`

### 2.6 Moderasyon
- O Yalnız açık şikâyetler; gizlenen/silinen içerik geri alınamıyor; en fazla 200 — `api/admin/moderation.php:15,52`
- D "Sil" için ek onay yok; gizlenmiş yorum sonradan silinemiyor; "uyar" kararının kullanıcıya etkisi yok; canlı yayın gizlemede `ended_at` yazılmıyor — `moderation.php:75,100`

### 2.7 Escrow / uyuşmazlık / ihale / canlı
- Y Uyuşmazlık kararı seçilemiyor; tamamlanma oranı varsayılan %50; sunucu önerisi yok sayılıyor; kanıt belgeleri ve karar geçmişi gösterilmiyor — `admin-app.js:927-940`, `disputes.php:25,51,57`
- Y İhale teklifleri hiç yüklenmiyor — `admin-live-data.js:93`
- O Escrow "Çöz/İade" her durumda görünüyor; reddetme kararı yok; komisyon sabit 1200 bps; `history`/durum filtresi kullanılmıyor; aynı iş için birden çok bekleyen onay açılabiliyor; onayda tutar tekrar kontrol edilmiyor; `requested_by_admin_id` dönmüyor — `admin-app.js:788-869`, `escrow.php:52-147`
- O Canlı yayın: durdurulmuşta "Durdur" görünüyor; şüpheli hediye ucu kullanılmıyor — `admin-app.js:975,1001`
- D Onay sırasında iş silinmişse 500 — `escrow.php:183`

### 2.8 Finans
- Y "Seçililerden Ödeme Paketi Oluştur" çalışmıyor, satır seçimi yok; paket oluşturma/onay/liste ekranı yok (master'da çözülmüş olabilir) — `index.html:214`
- O Paket reddetme/iptal yok; yanlış paketteki işlemler sonsuza dek "paketlendi" — `finance.php:188-220`
- O CSV tarayıcıda üretiliyor (denetim kaydı yok); hücreler tırnaklanmıyor (`;`, `"`, satır sonu kolon kaydırıyor); formül koruması `\t`/`\r`'yi kaçırıyor, negatif sayıları bozuyor — `admin-domain.js:477`, `finance.php:111`
- O Komisyon tablosu escrow komisyonunu içermiyor — `admin-app.js:1291`

### 2.9 Ayarlar / denetim
- O Ayarlar sunucudan okunmuyor (alanlar 1200/1500 sabit); canlı yayın oranı kaydedilmiyor; katalog yerel dosyadan; `effective_from` ve onay yok — `admin-app.js:1333-1374`
- O Katalogda tekrarlı kod kontrolü ve alan doğrulaması yok — `settings.php:17-28`
- O Denetim kaydında filtre ve sayfalama yok — `api/admin/audit.php:18-27`
- D `strtotime` göreli ifadeleri ("tomorrow") kabul ediyor — `settings.php:80`

### 2.10 İşletme Profilleri
- D Önizleme modunda veri yok (bilinçli)

---

## 3. TEST VE KALİTE (uygulama + panel)
- O `api/admin/*.php` için davranış testi yok (TOTP, kilitleme, CSRF, idempotency, çift imza, kısmi uzlaşma, hash zinciri); mevcut test yalnız metin arıyor — `tests/full-system-audit.test.mjs`
- O Gerçek sunucuyla uçtan uca uygulama testi yok (yalnız hikâye/öne çıkanlar ve işletme yönetimi yerelde MySQL ile)
- D Node testlerinde 2 eski hata: `sharp` kurulu değil; webhook testi eskimiş metni arıyor
- D Panelde giriş sayfası, önizleme, modal klavye davranışı testleri yok
- D Biome: `renderDashboard` biçim farkı (master'dan beri)
- D `docs/ROADMAP.md` ve `REMAINING.md` güncel değil
