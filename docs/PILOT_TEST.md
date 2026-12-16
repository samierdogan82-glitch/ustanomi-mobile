# Yerel pilot testi

[Ortam denetimi](../includes/runtime-environment.php) · [Çalıştırıcı](../tests/e2e/isolated.py) · [Teslim incelemesi](DEPLOY_CYBERPANEL.md)

## Ortamlar

Her ortam ayrı uygulama kökünde çalışır. Ortam adını `USTANOMI_ENV` değişkenine ve uygulama dizininin bir üstündeki `.ustanomi-profile` dosyasına yazın. `USTANOMI_UPLOAD_ROOT` tam olarak ilgili uygulamanın kendi `uploads` klasörüne işaret etsin. Klasörü diğer ortamlarla paylaşmayın. Her veritabanına yalnız kendi kullanıcısı erişsin. Canlı anahtarları geliştirme ve teste kopyalamayın.

| Profil | Veritabanı | Ödeme | Bildirimler |
|---|---|---|---|
| development | 127.0.0.1 üzerinde ustanomi_dev | fake | Sahte SMS, dış gönderim yok |
| test | 127.0.0.1 üzerinde geçici ustanomi_e2e_* | fake | Sahte SMS, dış gönderim yok |
| production | Canlı sisteme ayrılmış veritabanı ve kullanıcı | Onaylı PayTR hesabı | Yalnız bu ortama ait SMS ve FCM yapılandırması |

Yerel ayarlarda `USTANOMI_PAYMENT_PROVIDER=fake`, `ALLOW_FAKE_GATEWAY=1`, `USTANOMI_SMS_PROVIDER=fake` ve `USTANOMI_SMS_FALLBACK=0` kullanın. FCM dosya yolu ve dış sağlayıcı anahtarları boş kalmalı. Canlı profil için `ALLOW_FAKE_GATEWAY=0`, `USTANOMI_PAYMENT_PROVIDER=paytr` ve `PAYTR_TEST_MODE=0` gerekiyor. Bu profil yalnızca yapılandırma testiyle denendi. Gerçek hesaba erişilmedi. Her iki profil işareti de eksik eski kurulumlar önceki davranışlarını korur. Bu kurulumlarda ortam ayrımı doğrulanmış sayılmaz.

## Tekrarlanabilir deneme

Python 3.11+, PHP 8.2 ve MySQL 8 ile depo kökünden çalıştırın. PHP için pdo_mysql, mbstring, curl, fileinfo ve openssl gerekir. Mevcut MySQL hizmetleri ve kullanıcıya ait ortam dosyaları kullanılmaz.

```powershell
python tests/e2e/isolated.py --mysql-bin C:/Projeler/mysql-8.0.46-winx64/bin --php C:/Projeler/php-8.2/php.exe --scenario pilot
python tests/e2e/isolated.py --mysql-bin C:/Projeler/mysql-8.0.46-winx64/bin --php C:/Projeler/php-8.2/php.exe --scenario job_completion
python tests/e2e/isolated.py --mysql-bin C:/Projeler/mysql-8.0.46-winx64/bin --php C:/Projeler/php-8.2/php.exe --scenario appointment
python tests/e2e/isolated.py --mysql-bin C:/Projeler/mysql-8.0.46-winx64/bin --php C:/Projeler/php-8.2/php.exe --scenario payments
python tests/e2e/isolated.py --mysql-bin C:/Projeler/mysql-8.0.46-winx64/bin --php C:/Projeler/php-8.2/php.exe --scenario settlement
```

Her komut temiz bir geçici dizin oluşturur. Üç profilin olumlu ve olumsuz yapılandırma örneklerini bağlantı açmadan denetler. Ardından tek kullanımlık yerel MySQL ve PHP süreçlerini rastgele portlarda açar. Test ortamı yalnız 127.0.0.1 adresini kullanır. MySQL veri dizini çevrimdışı oluşturulur. İlk ağ başlangıcında üretilen rastgele parolalar ve ayrı uygulama kullanıcısı kullanılır. Testin sonunda sunucular durur ve geçici dizin temizlenir.

- **pilot** · Bir test müşterisi ve iki test ustasıyla bir saniyelik tek renkli MP4 yükleme, indirme, özel talep, ikinci ustanın reddi, teklif, tekrar gönderilen test ödemesi, teslim, müşteri onayı, değerlendirme ve açık talebe iki teklif. Usta doğrulaması ve ödeme profili yerel örnek veridir.
- **job_completion** · İnceleme sütunu eklenmeden önceki şema ile başlayıp yükseltme dosyasını uygular. Yedi gün sınırını, tekrarlanan zamanlama çağrısını, itirazı, iade onayı bekleyen işi ve açık müşteri onayını sınar. Zamanlayıcı yalnız testten elle çağrılır.

- **appointment** · Randevu ve onay sütunları eklenmeden önceki şemayı yükseltir. Aynı veritabanına bağlı iki ayrı PHP sunucusu ve iki oturumla sekiz iptal ve başlatma yarışı çalıştırır. İki iptal gerekçesinin her birinde iki ayrı yetkili, bir tam iade ve her tarafa iki uygulama içi bildirim bekler. Ayrıca müşteri yokluğu, erteleme, eski öneri, ret ve geri çekme sınanır.

Pilot senaryosu ayrıca erken başlama onayının iş bazında saklanmasını, alt satıcı değişikliğinde tahsilatın engellenmesini ve banka satırının ilk kabul kaydına bağlanmasını kontrol eder. Yerel profilden banka dosyası oluşturulamaz. Örnek banka satırları geçici veritabanında geri alınır.

### X05 · PayTR tutar kontrolü

`payments` geçici şemayı yükseltir. Eşit, eksik, açıklanamayan fazla ve üç taksitli tahsilatı sınar. Ayrıca sağlayıcı yanıtı alınamaması, geç ödeme, farklı iş bedeli, tekrarlanan bildirim ve İstanbul gün sınırı kontrol edilir. PayTR sunucusuna bağlantı açılmaz. İmzalı örnek form ve yerel durum sorgusu yanıtı kullanılır. İnceleme kayıtları `AMOUNT_REVIEW` durumunda kalır.

Finans ekranında gün seçip **PayTR gün sonu CSV** düğmesini kullanın. İndirme için `finance.export` yetkisi gerekir. Tutarlar kuruştur. `order_kurus` iş bedelini, `collected_kurus` tahsilatı, `installment_fee_kurus` doğrulanan farkı ve `amount_source` kararın kaynağını gösterir.

### X06 · Finans ve kart itirazı

`settlement` geçici veritabanında şema yükseltmesini ve finans API’sini sınar. Örnek finans ve destek oturumları kullanılır. Müşteri itirazından sonraki iki yetkili kararı, tam ve kısmi iade, belge kontrolü, hesap önizlemesi, banka tutarının eşleşmesi ve aktarım sonrası kart itirazı test edilir. Gerçek sağlayıcı dosyası üretimi kapalıdır. Onaylı banka paketi örnek veriyle kurulur.

Finans panelinde iş numarasıyla **Hesap ve kart itirazı** görünümünü açın. Testte belge ve onay alanlarına yalnız örnek referanslar girin. KDV için iade sonrası hizmet belgesinde kalan KDV tutarını, masraf için ustaya yansıtılan tutarı kullanın. Tarayıcıda TL, API’de tam sayı kuruş kullanılır. Önizleme ödeme oluşturmaz. Kaydedilen hesap değiştirilemez. Gerçek kullanım öncesinde hatalı belgenin düzeltilmesi ve eski paketlerin eşleştirilmesi için finans prosedürü gerekir.

Ödeme paketinde komisyon sonrası pay `pro_net_kurus`, banka tutarı `bank_net_kurus` alanındadır. Başarısız kalemler hariç bankanın ödediği toplam tutar bildirilmelidir. Bir ustaya tek transferde birleştirilen kalemlerin tamamı aynı sonucu alır. İtiraz dosyasını yalnız sorumlusu kapatabilir. Sonuç tutarı önceki iadeyi içermeyen ek borçtur. Dosya kapatmak para hareketi üretmez.

### X07 · Usta garantisi ve saha desteği

`pilot` senaryosu, geçici veritabanına destek tablosunu yükseltme dosyasından ekler. Varsayılan ek garantisiz teklifi, ustanın seçtiği altı aylık işçilik koşullarını, eski teklif ve eski onayla ödeme engelini denetler. Testte müşteri aynı işte üç ayrı başvuru açar. Destek görevlisiyle üç ayrı sonucu kaydeder. Tekrar, yetkisiz erişim, taraf olan yönetici ve ödeme durumunu da kontrol eder.

Uygulamada **İşlerim → Destek** bölümünde işin onaylanan koşullarını okuyun. Hasar, yaralanma veya yeniden işçilik için örnek kayıt açın. Yönetimde **Güvenli Havuz → Saha desteği** bölümünde `support.resolve` yetkisiyle başvuruyu bulun. Yalnızca gösterilen sonuç gerçekleşmişse onaylayın. Yaralanmada güvenlik ekibine yönlendirme ve geri dönüş uygulama dışında yapılır. Kapanış kaydı bu işlemleri kendiliğinden yapmaz. Başvuru formu sağlık verisi veya kimlik belgesi istemez. Ödeme itirazı ayrı yürütülür.

Eski koşullu bekleyen teklifi geri çekip yeniden verin. Önceden kabul edilmiş makbuzları değiştirmeyin. Ürün ve hukuk onayı alınana kadar pilot koşullarını canlıya taşımayın.

### X08 · İlçe, uygun zaman ve adres

`pilot` senaryosu iki ayrı PHP sunucusu, iki müşteri oturumu ve tek kullanımlık veritabanı kullanır. Aynı ustaya 11.00–12.00 ve 11.30–12.30 için iki eşzamanlı kabul gönderir. Beklenen sonuç tek başarılı ödeme ve tek 409 yanıtıdır. Bitiş saati bir sonraki işin başlangıcı olabilir. Erteleme onayı çakışırsa eski saat korunur.

Yeni talepler `city`, `district`, `slotStart`, `slotEnd` ve `privateAddress` gerektirir. Saatler Türkiye saatinden Unix saniyesine çevrilir. İsteğe bağlı `budgetKurus` pozitif tam sayıdır. Usta listesini `district` ve `minBudgetKurus` ile daraltabilirsiniz. Bütçe filtresi uygulanınca bütçe yazılmamış talepler gösterilmez. Ustanın profiline şehir, ilçe ve yerinde çalışmaya uygun hizmet biçimi girin. `AUTO` profilinde aralık çalışma saatlerinin içine sığmalı. Özel talep uygun usta bulunamazsa reddedilir.

[İlçe kaynağını](../flutter_app/lib/core/areas.dart) değiştirirseniz `flutter_app` dizininde `dart tool/lead_areas.dart` çalıştırın. Mobil uygulamadaki liste ile [sunucu listesinin](../includes/lead-areas.json) aynı kaldığını Flutter testi denetler. İlçe listesi olmayan şehirlerde elle giriş kullanılır.

Adres yalnız `lead_addresses` tablosuna yazılır. Genel taleplerde, teklifte, makbuzda ve yönetim listesinde gösterilmez. İşlerim ekranında yalnız ödemenin doğrulandığı aktif işin taraflarına açılır. Testte sadece örnek adres kullanın. Açık adresi fotoğraf ve açıklama alanlarına yazmayın.

## Şema ve sürüm

Mevcut test veritabanı için önce eksik yükseltmeleri sırayla bir kez uygulayın. Yeni kurulumda güncel `database/schema.sql` bunları içerir.

1. `2027_01_05_delivery_review.sql`
2. `2027_01_06_paid_visits.sql`
3. `2027_01_07_early_start.sql`
4. `2027_01_08_payout_binding.sql`
5. `2027_01_09_paytr_amounts.sql`
6. `2027_01_10_finance_settlements.sql`
7. `2027_01_11_service_support.sql`
8. `2027_01_12_lead_schedule.sql`

X08 şemasını API güncellemesinden önce uygulayın. Mobil sürümü birlikte güncelleyin. Eski taleplere ilçe, saat veya adres tahmin edilerek eklenmez. Saat içermeyen eski kayıtlar için otomatik rezervasyon oluşmaz. Yalnız başlangıcı olan eski randevuların çakışma kontrolünde bir saat kullanılır.

Mobil ve sunucu sözleşme sürümü birlikte `2026-12-15.2` olmalı. Önceki istemci erken başlama onayı gönderemez. Eski işlere onay veya banka uygunluğu yazılmaz. Ortamı belirtilmemiş kurulumlarda teklif ve ödeme uygunluğu kapalıdır. Eski kabul kayıtlarının gerçek aktarım için eşleştirilmesi finans incelemesi gerektirir. Sağlayıcı kabul bilgileri kullanıcı formundan alınmaz. `BANK_FILE` yalnızca mevcut banka dosyası kod yolunun adıdır. Canlı aktarım yöntemi seçilmedi.

Bu kontroller cihaz, gerçek SMS, banka veya canlı zamanlayıcı testinin yerine geçmez.
