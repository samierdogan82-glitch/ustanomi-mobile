# Ustanomi — ana plan (uçtan uca)

> 3 Aralık 2026. Bu belge **aşama sırasını ve oturum düzenini** tutar. Madde listeleri başka belgelerde kalır:
> `docs/EKSIKLER.md` (uygulama + panel eksikleri), `docs/REMAINING.md` (kalan işler), `docs/ROADMAP.md` (kapsam ve kanıt).
> Değişmez kurallar, ortam ve rapor formatı `CLAUDE.md`'dedir; burada tekrar edilmez.

## Nasıl kullanılır

Oturumun ilk satırı: `BU OTURUM: Aşama <no> — <ad>. docs/PLAN.md'ye göre ilerle.`
Satır yoksa: aşağıdaki durum tablosundan sıradaki açık aşamayı öner, onay bekle.

**İlk mesaj (başka iş yapmadan):**
1. `git fetch`; master ucu ve açık PR'lar (tek komut).
2. Bu aşamanın açık maddeleri.
3. Bu oturumda yapılacak alt işler: en çok 5, sırayla, her biri için dosyalar ve bitiş ölçütü.
4. Tek soru: "Bu sırayla başlayayım mı?"

**Son mesaj:** `CLAUDE.md` §7 rapor formatı + sonraki oturum için hazır `BU OTURUM:` satırı. Aşama bittiyse durum tablosunu güncelle (PR ile).

## Oturum düzeni

- Tek oturum = tek aşama. Aşama büyükse alt işlere bölünür; her alt iş ayrı dal ve ayrı PR.
- Her alt iş: kodda doğrula → başarısız test → en küçük düzeltme → yerel denetimler → rapor → onay.
- **Onaylar ayrı ayrıdır:** commit, push, PR, birleştirme. Kısa bir "evet" yalnız son sorulan adımı kapsar.
- **Master'a doğrudan push yok.** Tek satırlık değişiklik de PR ile girer.
- **Birleştirme yalnız merge commit** (`gh pr merge --merge --match-head-commit <sha>`); squash, rebase, force-push yok. Beklenen iş akışları o commit'te geçmeden birleştirilmez: `docs/**` ve `*.md` dışında bir dosya değiştiyse Node tests; `flutter_app/` değiştiyse Flutter App; `api/`, `includes/`, `scripts/`, `tests/php` değiştiyse PHP API. Yalnız belge değiştiren PR'da hiçbir iş akışı çalışmaz; bu beklenen durumdur (tetikleyiciler: `.github/workflows/*.yml`).
- Push öncesi yalnız `analyze` yetmez: `flutter pub get` → `dart format --output=none --set-exit-if-changed lib test` → `flutter analyze` → `flutter test`.
- **Aynı anda depoya tek oturum yazar.** Başka oturumun çalışma kopyasında dal değiştirme, stash, checkout, commit yok; açık PR'ına dokunma. Stash listesi tüm çalışma kopyalarında ortaktır.
- Liste maddesi "açık" görünse de önce kodda ara; `docs/EKSIKLER.md` eskidir (bkz. Aşama 1).
- Bir inceleme ajanının raporu kanıt değildir; satır numaraları eski olabilir, düzeltmeden önce kod okunur.
- Kural çiğnendiyse: dur, ne olduğunu ve mevcut durumu bildir, onarımı önermeden önce salt okuma ile doğrula.

## Durum tablosu

| # | Aşama | Durum | Not |
|---|---|---|---|
| 0 | İstikrar | sürüyor | #60 ve K9 (#66) master'da; K12 ve mailto başlamadı |
| 1 | Gerçek durum dökümü | başlamadı | |
| 2 | Tasarım araştırması ve karar | kısmi | yalnız Ana sayfa ve Keşfet için maket yapıldı, ikisinde de A yönü seçildi; tam araştırma yapılmadı |
| 3 | Tasarım sistemi | başlamadı | 2'ye bağlı |
| 4 | Ekranlar | sürüyor | Ana sayfa açılışı (#71), Keşfet açılışı (#75), düz alt menü (#79) ve Keşfet'te "Teklif al" (#82) master'da; kalanlar aşağıda |
| 5 | Ödeme ve havuz güvenliği | başlamadı | inceleme yapıldı (yalnız okuma), düzeltme yok |
| 6 | Panel güvenliği | başlamadı | |
| 7 | Panel modülleri | başlamadı | |
| 8 | Medya hattı | başlamadı | |
| 9 | Bildirimler | başlamadı | kod kısmen master'da; Firebase ve cron kurulmadı |
| 10 | KVKK ve hukuk | başlamadı | |
| 11 | Test ve kalite | başlamadı | |
| 12 | Canlıya hazırlık | başlamadı | sahibi söylemeden başlanmaz |
| 13 | Mağaza yayını | başlamadı | |
| 14 | Yayın sonrası | başlamadı | |
| 15 | Canlı yayın | başlamadı | sahibinin üç kararını bekliyor |

Sıra: 0 → 1 zorunlu. 2 → 3 → 4 tasarım hattı. 5 ve 6, 1'den sonra tasarımdan bağımsız yürür (tek yazar kuralı geçerli). 12; 5, 6, 10, 11 bitmeden başlamaz. 13, 12'den sonra.

## Aşamalar

Aşağıdaki maddelerin çoğu `docs/EKSIKLER.md`'den gelir ve **kodda doğrulanmamıştır**; her biri düzeltilmeden önce doğrulanır.

### 0. İstikrar
- ✅ #60: PR'sız ve testsiz master'a giren `abf3db5`, `d059542`, `aa474b2` geri alındı.
- ✅ K9 (#66): planlanan "escrow `approve` uyuşmazlık kararını reddetsin" düzeltmesi yanlıştı; panel uyuşmazlık kararını bilerek o uçtan yürütüyor. Gerçek kusur, o yoldan yürütülen kararda taraflara `JOB_RESOLVED` bildiriminin gitmemesiydi; bildirim `admin_notify_dispute_resolved()` içine alındı ve iki uç da onu çağırıyor.
- K12: `admin/admin-app.js` `adminApi` her çağrıda yeni `Idempotency-Key` üretiyor; para diyalogları anahtarı bir kez üretip tekrar denemede aynısını göndersin.
- Mailto: Ayarlar'da "Destek ekibine yaz" e-postayı kopyalamak yerine e-posta uygulamasını açsın. `url_launcher` `pubspec.yaml`'da yok (3 Aralık'ta doğrulandı); yeni bağımlılık sahibinin kararını bekliyor.
- **Bitti sayılır:** master CI yeşil; yerelde bekleyen push edilmemiş iş yok; açık PR'ların sahibi belli.

### 1. Gerçek durum dökümü (yalnız okuma)
- `docs/EKSIKLER.md`'nin her maddesi kodda doğrulanır: açık / kapalı / kısmi / doğrulanamadı, kanıt `dosya:satır`, önem, efor, hangi aşama.
- 3 Aralık'ta kapalı bulunanlar: route koruması (`router.dart` `appRedirect`), HTML kaçış çözme (`api_client.dart` `unwrapEnvelope`), panelin `Idempotency-Key` göndermesi, makbuz ekranı.
- **Bitti sayılır:** her maddede kanıt var, tahmin yok; `EKSIKLER.md` güncellendi.

### 2. Tasarım araştırması ve karar (kod yok)
- Mevcut renk/yazı/boşluk dökümü ve kontrast ölçümü (WCAG AA), benzer uygulamalarla karşılaştırma, üç görsel yönün aynı dört ekranda maketi.
- **Bitti sayılır:** yön seçildi, kontrast tablosu AA, ekran sırası belli.
- **Sahibinin kararı:** yön; süren tema işleriyle birleştirme.
- 3 Aralık: yalnız Ana sayfa ve Keşfet için üçer yön maketlendi; sahibi ikisinde de A'yı seçti (Ana sayfa: tam ekran video; Keşfet: önce uzman). Üç yönde ortak öneriler: tek eylem rengi (amber), düz alt menü. Kontrast ölçümü, benzer uygulama karşılaştırması ve diğer ekranlar yapılmadı.

### 3. Tasarım sistemi
- `theme.dart` değerleri (ekran dosyasına dokunmadan) → `ui_kit.dart` bileşenleri → sabit renk temizliği (`UstanomiTokens.*` doğrudan kullanım yerine `context.colors`; bilinen örnek: profil hesap panelleri ve "Kazancım" kartı açık temada koyu kalıyor).
- **Bitti sayılır:** mevcut testler geçer; açık ve koyu temada altı ana ekranın görüntüsü.

### 4. Ekranlar (akışa göre, ikişer; her çift ayrı PR)
- Sıra: giriş/OTP → talep oluştur + talepler → teklifler + teklif ver → ödeme onayı + işlerim/itiraz → profil + ayarlar → mesajlar + bildirimler → akış + keşfet → yükleme/kamera/taslak.
- Her çiftte o ekranların açık eksikleri de kapatılır; başka ekrana taşılmaz.
- **Bitti sayılır:** 320/375/430 px ve büyük yazı tipinde taşma yok; dokunma hedefi ≥ 48 px; widget testleri.
- Sahibi sıranın dışında önce Ana sayfa ve Keşfet'i istedi (ikisinde de A yönü):
  - ✅ #71: `/feed` tam ekran video akışıyla açılıyor (`FeedScreen`, "Takip | Senin için").
  - ✅ #75: Keşfet "Uzmanlar" sekmesiyle açılıyor; sonuçlar tam genişlikte satır, renkler temadan.
  - ✅ #79: alt menü düz çubuk (kenardan kenara, alt kenarda), renkleri temadan; ortadaki "+" düğmesi olduğu gibi.
  - ✅ #82: Keşfet satırında "Teklif al"; talep o uzmana ve ilana adresli açılıyor (`MarketplaceItem.proUserId`, sunucu zaten gönderiyordu). Demo verisinde kimlik olmadığı için demo modunda genel talep açar.
  - Dördü de ekran görüntüsüyle doğrulanmadı (önizleme paneli kapalıydı); testler ve CI ile doğrulandı.
- Bu iki ekranda kalanlar:
  - Video üstü düzen. Karar gerekir: sağ üstte arama mı, bildirim/mesaj rozetleri mi.
  - Keşfet sekmelerinin tek filtre sırasına inmesi; sonuçların ilan değil uzman bazında tekilleşmesi (sunucu tarafı).
  - Artık erişilmeyen `HomeScreen`, `PostCard`, `QuickActions` kodunun silinmesi; sahibi yeni açılışı gördükten sonra.

### 5. Ödeme ve havuz güvenliği
- İade çağrısı zaman aşımı "başarısız" sayılıp onay `PENDING`'e dönüyor (`includes/admin-money.php`); belirsiz sonuç olarak ele alınmalı, elle mutabakat aksiyonu gerekir.
- `admin_execute_approval` adım 3 etkilenen satır sayısını denetlemiyor; `transition_escrow` açık onaya bakmıyor.
- Kısmi uzlaşmada dağılım işlem satırında değil; makbuz ve bildirim tutarı tam tutarı gösteriyor (kalıcı çözüm migration ister).
- Ödeme sonrası makbuz kısayolu.
- **Bitti sayılır:** `CLAUDE.md` §6.3'teki beş para testi her PR'da.
- **Sahibinin kararı:** migration; sağlayıcının iade tekilleştirme davranışının teyidi.

### 6. Panel güvenliği
- Yönetici çerezi `path=/` ve uygulamayla aynı köken (ayrı alt alan adı kararı); CSP/HSTS; TOTP tekrar kullanım koruması; kilitlemenin kötüye kullanımı; `X-Forwarded-Proto`; `?preview=1`'in gösterdikleri; hassas okumaların denetim kaydı; hız sınırları.
- **Bitti sayılır:** `api/admin/*` için davranış testleri (TOTP, kilit, CSRF, idempotency, dört göz, hash zinciri).

### 7. Panel modülleri
- Sunucu sayfalaması; yükleniyor/boş/hata durumları; role göre düğme görünürlüğü; KYC belge görüntüleme; moderasyon geri alma; finans dışa aktarım; ayarların sunucudan okunması; denetim filtresi; modal erişilebilirliği; mobil tablo.

### 8. Medya hattı
- Video dönüştürme ve süre ölçümü sunucuda; ffmpeg zaman aşımı; yükleme iptali; fotoğraf gönderisinde idempotency; oynatıcı havuzunun liste değişiminde yeniden kurulması; silinen medyanın temizliği; özel dosyaların erişim denetimi.
- **Sahibinin kararı:** sunucuda ffmpeg; depolama.

### 9. Bildirimler
- Push: Firebase projesi ve servis hesabı, `2026_12_24_push_outbox` migration, `scripts/push-worker.php` cron. Bildirimlerin doğru ekrana gitmesi; arka planda yoklamanın durması.

### 10. KVKK ve hukuk
- Verilerimi indir; hesap silmenin kapsamı; yasal metin sürümünün sunucudan gelmesi; saklama süreleri.
- **Sahibinin kararı:** metinlerin hukukçu onayı.

### 11. Test ve kalite
- Gerçek veritabanıyla uçtan uca senaryolar (kayıt → talep → teklif → ödeme → iş → onay → ödeme paketi; itiraz → kısmi uzlaşma; hesap silme), bkz. `docs/LOCAL_E2E.md`. Panel giriş/modal testleri; erişilebilirlik; belgelerin güncellenmesi.

### 12. Canlıya hazırlık (sahibi söylemeden başlanmaz)
- Yedek ve geri yükleme provası; bekleyen migration'lar sırayla; cron'lar; ödeme sağlayıcısı canlı anahtarları ve webhook adresi; sağlık ucu; izleme; geri dönüş planı. Bkz. `docs/DEPLOY_CYBERPANEL.md`, `docs/PRODUCTION_UYGULAMA_LISTESI.md`, `docs/YAYIN_HAZIRLIK_RAPORU.md`.
- Her adım ayrı onay.

### 13. Mağaza yayını
- İmzalı AAB, paket adı tutarlılığı, izinler; iOS imza ve Associated Domains; derin bağlantılar; mağaza metinleri ve formları. Bkz. `docs/ANDROID_SIGNING.md`, `docs/STORE_UPLOAD.md`, `docs/STORE_DATA_SAFETY.md`, `docs/STORE_REVIEW_NOTES.md`.

### 14. Yayın sonrası
- Çökme ve hata panosu, temel dönüşüm metrikleri, destek akışı.

### 15. Canlı yayın
- Bugün: yayın başlatma, izleme ve yayın içi sohbet yok. Var olanlar: hediye kataloğu sayfası (`features/live/live_gifts.dart`), sunucu uçları (`api/live.php`, `api/live_stream_gift.php`), tablolar (`live_work_streams`, `live_gift_transactions`), panelde yayın durdurma (kısmen). Ayrıntı ve öneriler: `docs/ROADMAP.md` "Hikâyeler ve canlı yayın".
- Bir medya sunucusu gerektirir; `CLAUDE.md` §4'teki kurallar geçerlidir (jeton yalnız mağaza içi satın almayla, 18 yaş altına kapalı).
- **Sahibinin kararı (üçü de verilmeden başlanmaz):** medya sunucusu (ücretli barındırılan hizmet ya da kendi sunucuda açık kaynak); kim yayın açabilir (yalnız onaylı uzmanlar ya da herkes); hediye/jeton ilk sürümde olacak mı.
- Sıra: 12'den (canlıya hazırlık) bağımsız planlanabilir, ama 5 ve 6 bitmeden hediye/jeton kısmına girilmez.

## Yalnız sahibinin verebileceği kararlar

Tasarım yönü · canlı yayın medya sunucusu · yönetici alt alan adı · Firebase ve mağaza hesapları · ödeme sağlayıcısında canlıya geçiş · her migration · canlıya çıkış zamanı · hukuki metinler · başka oturumun işinin durdurulması · yeni bağımlılık · kapsam dışı bırakılacak maddeler.
Biri gerekince tahmin yürütülmez: seçenekler ve öneri beş satırda yazılır, sorulur.
