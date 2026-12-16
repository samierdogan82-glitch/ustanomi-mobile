# X08 · İlçe, bütçe, randevu ve kesin adres

15 Aralık 2026 · Codex · `codex/p0-yerel-test` · `f7acc4b` ve yerel değişiklikler

Ana plan (`Ustanomi_Gorevler.md`) · Cihaz kayıtları (`Ustanomi_Test_Kayitlari.md`) · [Yerel test ve kurulum](../../docs/PILOT_TEST.md) · [Şema yükseltmesi](../../database/migrations/2027_01_12_lead_schedule.sql)

**Yerel sonuç başarılı.** Aynı ustaya iki müşteri aynı anda çakışan işler için ödeme gönderdi. Biri başarılı oldu, diğerine HTTP 409 döndü. Tek iş ve tek sahte tahsilat kaydedildi. Üretim veritabanı, ödeme sağlayıcısı ve gerçek adres kullanılmadı.

## T08 ve T30 sonuçları

| Kontrol | Yerel gözlem |
|---|---|
| Açık talep | Selçuklu’da iki doğrulanmış usta aynı talebe teklif verdi. Diğer müşteri talebi göremedi. |
| İlçe ve çalışma saati | Selçuklu profili Karatay talebini görmedi ve teklif veremedi. Çalışma saatinin dışında biten randevu eşleşmedi. |
| Özel talep | Hedef dışındaki usta talebi göremedi. Uygun olmayan hedef reddedildi. Süresi dolan talepte hedef korundu. |
| Bütçe | 2.600 TL, 260.000 kuruş olarak taşındı. Alt sınır 260.001 kuruş olduğunda sonuçtan çıkarıldı. Bütçesiz talep oluşturulabildi. |
| Çakışma | 11.00–12.00 ile 11.30–12.30 arasından tek rezervasyon kesinleşti. Bekleyen ödeme de saati tuttu. İadeden sonra saat boşaldı. |
| Erteleme | Önceki işin bitişiyle aynı anda yeni iş başlatılabildi. Dolu saate erteleme eski aralığı değiştirmedi. Başarılı ertelemede süre korundu. |
| Adres | Talep oluşturma ve listeleme yanıtlarında yoktu. Ödenmiş aktif işte müşteri ve seçilen usta görebildi. Başka usta, yönetim listesi, bekleyen ödeme, doğrulanmamış sağlayıcı kaydı, iade isteği ve iade sonrasında görünmedi. |
| Tekrar | Aynı müşteri istek anahtarıyla yeniden gönderilen talep, aynı kaydı ve tek özel adresi korudu. |

## Uygulama kararları

- [Talep formunda](../../flutter_app/lib/features/requests/lead_schedule_fields.dart) şehir ve ilçe, gün, başlangıç, bitiş ve özel adres yeni yerinde hizmet talepleri için zorunlu. Bütçe isteğe bağlı ve tercih niteliğinde. Teklif fiyatına zorunlu tavan getirilmedi.
- [Talep API’si](../../api/leads.php) saatleri Unix saniyesi olarak alır. Veritabanı UTC kullanır. Kullanıcı aynı gün içinde Türkiye saatine göre bir aralık seçer. Talep ömrü en fazla 14 gün, daha erken gelen randevu başlangıcında talep kapanır.
- [Eşleştirme](../../includes/lead-schedule.php) ustanın profilindeki şehir ve ilçe ile yerinde veya karma çalışma biçimini, doğrulanma durumunu, engelleri ve takvimi denetler. İlçesi boş profiller yeni randevulara eşleşmez. Mevcut mobil ilçe listesi bulunan şehirlerde seçim doğrulanır. Diğer şehirlerde ilçe elle yazılır.
- [Teklif](../../api/pro_offers.php), [ödeme](../../api/checkout.php) ve [erteleme](../../includes/paid-visits.php) aşamalarında ilgili kontroller tekrarlanır. Çakışmayı önlemek için ödeme ve erteleme onayı aynı ustanın kullanıcı kaydını kilitler. Bitişi kaydedilmemiş eski randevular için çakışma kontrolü bir saat varsayar. Tarihsiz eski taleplere saat atanmadı.
- Kesin adres ayrı tabloda saklanır. [İşlerim API’si](../../api/escrow_jobs.php) ödeme, sözleşme ve taraf kimliklerini kontrol eder. Herkese açık metinlerde adresin tekrarı ve bazı adres ifadeleri reddedilir. Serbest metne farklı yazılmış adresleri veya fotoğraftaki adresleri otomatik saptama garantisi yoktur.

## Test kapsamı

| Kontrol | Sonuç |
|---|---|
| [Pilot](../../tests/e2e/pilot_http.php) ve [X08 testi](../../tests/e2e/lead_schedule_http.php) | İki yerel PHP sunucusu ve geçici MySQL ile önceki adımlar dahil 173 kontrol geçti. Bunlardan 45’i X08 etiketli. |
| Diğer işlem senaryoları | Teslim 20, randevu 40, ödeme 43 ve finans 56. Pilotla birlikte toplam 332 kontrol geçti. |
| [Flutter](../../flutter_app/test/lead_schedule_test.dart) | 8 dosyada 62 test geçti. Form, hedefli talep, takvim, tutar, adres ve iş akışları denendi. |
| [PHP](../../tests/php/lead_schedule_test.php) ve JavaScript | 82 PHP test dosyası ve 75 JavaScript testi geçti. |
| Kod kontrolleri | 15 Dart dosyasının analizinde sorun bulunmadı. 13 PHP dosyasında sözdizimi, 41 dosyada Biome ve Git fark denetimi geçti. |

## Saha ve sürüm kabulü

A04 tablosundaki (`Ustanomi_Ilk_Pilot.md`) Karatay ve Selçuklu örnektir. Hizmet ve ilçe kararı, fiilî usta kapasitesi ve çalışma saatleri saha ekibince doğrulanmalı. Önce test veritabanına yükseltme uygulanmalı ve yeni mobil form API ile birlikte sunulmalı. Eski istemciler yeni zorunlu alanları gönderemez. Android ve iOS üzerinde T08 ve T30 sürüm adayı kayıtları henüz alınmadı. Gerçek ödeme kapalı kalmalı.

## Pilot çıktısından T08 ve X08 satırları

```text
PASS X08 address absent from lead response
PASS X08 district budget start end
PASS X08 private delivery never widens
PASS X08 customer has address after payment
PASS X08 hired pro has address
PASS X08 other pro cannot read address
PASS X08 no address before confirmation
PASS T08 two independent bids on open lead
PASS X08 invalid schedule rejected
PASS X08 invalid schedule rejected
PASS X08 invalid schedule rejected
PASS X08 invalid schedule rejected
PASS X08 invalid schedule rejected
PASS X08 invalid schedule rejected
PASS X08 invalid schedule rejected
PASS X08 retry keeps a single private address
PASS X08 lead lookup
PASS X08 unanswered targeted lead expires without widening
PASS X08 lead lookup
PASS X08 outside district hidden
PASS X08 lead lookup
PASS X08 whole interval must fit working hours
PASS X08 optional budget
PASS X08 optional budget
PASS X08 lead lookup
PASS X08 other customer cannot see open lead
PASS X08 lead lookup
PASS X08 pro sees public schedule without address
PASS X08 lead lookup
PASS X08 lead lookup
PASS X08 budget filter
PASS X08 two concurrent checkouts return 200 and 409
PASS X08 admin list excludes address
PASS X08 unverified provider hides address
PASS X08 refund request hides address
PASS X08 only one confirmed job and charge
PASS X08 lead lookup
PASS X08 overlapping lead no longer matched
PASS X08 lead lookup
PASS X08 pending payment also holds slot
PASS X08 optional budget
PASS X08 adjacent allowed and conflicting move preserves original window
PASS X08 successful move retains duration
PASS X08 lead lookup
PASS X08 refunded slot released
PASS X08 no address after refund
```
