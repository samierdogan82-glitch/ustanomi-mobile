# İlk geliştirme ve deneme kaydı

15 Aralık 2026 · Codex · Ana plan (`Ustanomi_Gorevler.md`) · A01 sürüm kaydı (`Ustanomi_A01_Surum.md`)<br>
Taban f7acc4b · Yerel dal `codex/p0-yerel-test` · PHP 8.2.36 ve MySQL 8.0.46 · Windows

## B02 · Ortam ayrımı

Üç ayrı profil, ayrı yükleme kökleri, test veritabanı adları ve sağlayıcı denetimleri eklendi. Geliştirme ve test için SMS ile ödeme sahte, dış bildirimler kapalı. Canlı profil yalnız örnek yapılandırmayla sınandı. Eski kurulumun profil işaretleri yoksa önceki davranışı sürer. Canlı ortama dağıtım, anahtar değişimi ya da zamanlama yapılmadı. [Koşullar ve yeniden çalıştırma](../../docs/PILOT_TEST.md)

## A02 · Tekliften yoruma

Bir test müşterisi, iki test ustası ve önceden doğrulanmış örnek ödeme profilleri kullanıldı. Bir saniyelik MP4 API üzerinden yüklendi, akıştan indirildi ve baytları kontrol edildi. Özel talebi yalnız hedef usta fiyatlayabildi. 2.500 TL test işleminde 300 TL komisyon ve 2.200 TL komisyon sonrası pay görüldü. Aynı istek ikinci tahsilat üretmedi. Teslimi müşteri onayladı. İlk yorum kaydedildi, ikincisi reddedildi. Ayrı açık talebe iki usta teklif verdi.

**İlk kopma ve çözüm** — Başlangıçta girişte 403 alındı. Test istemcisinin dosya tabanlı çerezlerini oturuma özel belleğe taşıdım. Girişten sonra ilk talep de 403 verdi. Oturum belirtecini yenileyince talep 201 döndü. Ödeme yanıtı için beklenen HTTP kodunu mevcut API sözleşmesindeki 200 ile eşleştirdim. Gerçek dosya yüklemesinde eksik fileinfo uzantısını test sürecinde etkinleştirdim. Son tekrarda iki akış geçti.

## X01 · Yanıtsız teslim

[Zamanlanmış görev](../../scripts/escrow-auto-release.php) artık hakediş açmıyor. Tek bir inceleme tarihi ve hatırlatma kaydediyor. Yönetim paneli inceleme bekleyen kayıtları öne alıyor. Flutter ödeme ve iş ekranları ile bildirimler aynı kuralı anlatıyor. [Şema geçişi](../../database/migrations/2027_01_05_delivery_review.sql) yalnız geçici test veritabanına uygulandı. Canlıdaki eski zamanlayıcının durumu bilinmiyor. [Yayın notları](../../docs/DEPLOY_CYBERPANEL.md)

**T25 yerel sonucu** — Süre öncesi, süre sonrası, tekrar çalıştırma, açık itiraz, ikinci onay bekleyen iade ve müşteri onayı sınandı. İnceleme sonrası tutar bekledi. Açık müşteri onayı alındığında test hakedişi oluştu. İki platformdaki kabul ve sunucu zamanlama kontrolü açık.

## Kalite kontrolleri

| Kontrol | Sonuç |
|---|---|
| PHP testleri | 79 dosya, 0 başarısız. GD ve PDO SQLite etkin. |
| Node testleri | 71 test geçti. |
| Flutter | jobs, checkout_consent ve offers dosyalarında 21 test geçti. flutter analyze sorun bulmadı. |
| Statik kontroller | Biome 37 dosyada geçti. Dört Dart dosyasının biçimi ve git diff --check temiz. |
| Test kapsamı | İki yerel HTTP denemesi. Gerçek cihaz, gerçek kart, banka, dış SMS, mağaza ve canlı sistem kapsam dışında. |

Türkçe çalışma yolu Flutter’ın derleme aracında yanlış çözümlendi. Flutter kontrolleri aynı klasöre açılan geçici bir dizin bağlantısıyla çalıştırıldı. Bağlantı testten sonra kaldırıldı. npm kurulumunda tar ve glob için eski sürüm uyarıları görüldü. Bağımlılık yükseltmesi B04 kapsamında değerlendirilmeli.

## Başarılı son çalıştırmalar

Zaman damgaları, geçici yollar ve sistem başlatma satırları çıkarıldı. Beklenen 403 yanıtları yetkisiz teklif ve yinelenen değerlendirme kontrolleridir.

### [Pilot akışı](../../tests/e2e/pilot_http.php)

```text
PASS development isolated configuration
PASS development refuses mismatched DB_HOST
PASS development refuses mismatched DB_NAME
PASS development refuses mismatched USTANOMI_SMS_PROVIDER
PASS development refuses mismatched USTANOMI_FCM_SERVICE_ACCOUNT
PASS development refuses mismatched USTANOMI_PAYMENT_PROVIDER
PASS development refuses mismatched USTANOMI_UPLOAD_ROOT
PASS development refuses mismatched USTANOMI_SMS_FALLBACK
PASS missing profile with deployment marker refused
PASS test isolated configuration
PASS test refuses mismatched DB_HOST
PASS test refuses mismatched DB_NAME
PASS test refuses mismatched USTANOMI_SMS_PROVIDER
PASS test refuses mismatched USTANOMI_FCM_SERVICE_ACCOUNT
PASS test refuses mismatched USTANOMI_PAYMENT_PROVIDER
PASS test refuses mismatched USTANOMI_UPLOAD_ROOT
PASS test refuses mismatched USTANOMI_SMS_FALLBACK
PASS missing profile with deployment marker refused
PASS production isolated configuration
PASS live config refuses fake payment
PASS live config refuses test database
PASS missing profile with deployment marker refused
PASS isolated MySQL schema
PASS one customer, two distinct pros
PASS talent_video_upload HTTP 201
PASS talent_feed HTTP 200
PASS video belongs to pro A
PASS video is on the local server
PASS feed serves the original MP4
PASS leads HTTP 201
PASS T07 target and source preserved
PASS pro_offers HTTP 403 LEAD_TARGETED_TO_OTHER_PRO
PASS other pro cannot bid
PASS pro_offers HTTP 201
PASS checkout HTTP 200
PASS T13 fake payment 2500 = 300 + 2200
PASS checkout HTTP 200
PASS retry returns same transaction
PASS escrow_jobs HTTP 200
PASS escrow_jobs HTTP 200
PASS escrow_jobs HTTP 200
PASS reviews HTTP 201
PASS reviews HTTP 403
PASS one review and one approved fake transaction
PASS leads HTTP 201
PASS pro_offers HTTP 201
PASS pro_offers HTTP 201
PASS T08 two independent bids on open lead
PASS A02 API flow
```

### [Yükseltme ve teslim testi](../../tests/e2e/job_completion_http.php)

Aynı profil denetimleri bu çalıştırmada da geçti. Aşağıda veritabanı kurulumundan sonraki bölüm yer alıyor.

```text
PASS pro cannot dispute a job before start
PASS customer disputes a never-started job
PASS dispute case opened, money still held
PASS customer cannot mark done
PASS another pro gets 404
PASS assigned pro marks done
PASS marking twice keeps the first time, one notification
PASS cannot mark a disputed job done
PASS GET shows work_done_at and review_after_days
would queue job 2 for review
dry run done
PASS review command succeeds
PASS dry-run does not queue
queued for review 1
PASS review command succeeds
queued for review 0
PASS review command succeeds
PASS before day seven no review
PASS unanswered job queued without approval
PASS one reminder for the customer
PASS no reminder for disputed, early or pending jobs
PASS job with a pending admin refund is left alone
PASS disputed job is never auto-released
PASS explicit approval after reminder releases held funds
All tests passed.
```
