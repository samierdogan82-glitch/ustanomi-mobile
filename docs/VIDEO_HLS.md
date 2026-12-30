# Video HLS dönüşümü

Kod: `includes/video-hls.php`, iş: `scripts/transcode-hls.php`. Testler: `tests/php/video_hls_test.php`, `tests/php_db/video_hls_test.php`.

## Ne yapar

Yüklenen video MP4 olarak hemen oynar. Arka planda 720p ve 480p HLS sürümleri üretilir (`uploads/hls/<klasör>/master.m3u8`, 4 saniyelik parçalar). Hazır olunca akış ve profil yanıtlarında `videoUrl` yanında `hlsUrl` gelir; oynatıcı bağlantı hızına göre kalite seçebilir. MP4 her zaman kalır: web, eski uygulama sürümleri ve dönüştürülmemiş videolar onu oynatır.

- Kaynak 720p'den kısaysa büyütülmez: 480p kaynak tek 480p, daha küçük kaynak kendi boyutunda tek akış alır.
- Durumlar (`talent_posts.hls_state`): `NONE` (kuyrukta değil), `PENDING`, `READY`, `FAILED` (üç denemeden sonra; MP4 oynamaya devam eder).

## Açma

1. Sunucuda ffmpeg kurulu olmalı (`docs/DEPLOY_CYBERPANEL.md`, "Video işleme").
2. Migration: `database/migrations/2027_01_01_video_hls.sql`.
3. `ustanomi.env`: `USTANOMI_HLS=1`. Varsayılan kapalıdır.
4. Cron (dakikada bir): `scripts/transcode-hls.php`. Her çalışmada en çok 3 video dönüştürür (`--limit=N`), aynı anda tek kopya çalışır. `--dry-run` kuyruğu listeler.
5. `.htaccess` `.m3u8` ve `.ts` için MIME türlerini tanımlar; CDN kullanılıyorsa aynı türler orada da tanımlı olmalı.

## Eski videolar ve yeniden deneme

Bayrak açılmadan önce yüklenen videolar kendiliğinden kuyruğa girmez:

- `php scripts/transcode-hls.php --backfill=200`: en yeni 200 eski videoyu kuyruğa alır (yalnız işaretler; dönüştürmeyi cron yapar). Hepsi bitene kadar tekrar çalıştırılabilir; hazır olanlara dokunmaz.
- `php scripts/transcode-hls.php --retry-failed=50`: üç denemede başarısız olanlara üç deneme daha verir (ffmpeg veya disk sorunu giderildikten sonra).

Dosyası sunucuda bulunmayan video `FAILED` olur ve yeniden kuyruğa alınmaz.

Durum: admin paneli > Akış & Algoritma, üst satırda "HLS açık: N hazır, N kuyrukta, N başarısız, N kuyruğa alınmamış".

## Disk ve işlemci

Her video için yaklaşık 1,5–2 kat ek yer. Dönüştürme işlemci yoğundur; paylaşımlı sunucuda `--limit` düşük tutulmalı.

## Bilinen

- ffmpeg komutları birim testlerinde metin olarak doğrulanır; akış testi ffmpeg yerine dosyaları yazan bir vekil kullanır. **Gerçek ffmpeg ile ilk çalıştırma sunucuda yapılmalı ve bir videonun telefonda oynadığı gözle doğrulanmalı.**
- Gönderi silinince HLS klasörü kaldırılmaz (MP4 ve kapak da kaldırılmıyor; ortak bir temizlik işi gerekir).
- Uygulama Android ve iOS'ta `hlsUrl` varsa onu oynatır; açılmazsa o oturumda MP4'e döner. Web her zaman MP4 oynatır.
