# X02–X04 · Ödenen iş, erken başlama ve ödeme uygunluğu

15 Aralık 2026 · Codex · Yerel `codex/p0-yerel-test` çalışma kopyası · Temel sürüm `f7acc4b`<br>
Ana plan (`Ustanomi_Gorevler.md`) · [Test sonuçları](Ustanomi_X02_Test_Sonuclari.txt) · [Tekrar çalıştırma ve şema sırası](../../docs/PILOT_TEST.md)

## X02 · Yerel geliştirme tamamlandı

İşlerim ekranında ücretli işi iptal etmek, itiraz açmak ve henüz teklif kabul edilmemiş bir talebi kapatmak ayrı işlemlerdir. Alınan ödeme, test sağlayıcısı iadeyi doğrulayana kadar havuzda kalır. İptal kaydıyla işe başlama durur. Finans ekibi iade talebi açar, ikinci bir yetkili onaylar. İade doğrulanınca iki taraf da uygulama içinde sonucu görür.

| Olay ve karar veren | Süre veya sınır | Tutar | Bildirim ve sonuç |
|---|---|---|---|
| Müşteri işi iptal eder | İş başlamadan, erteleme beklerken de mümkün | %100 iade, usta ve platform payı 0 | İki tarafa önce iptal, doğrulamadan sonra iade sonucu gider. |
| Usta gelmediğinde müşteri iptal eder | Kesin saat varsa o saatten itibaren ve iş başlamadan. İlk randevu serbest metinse müşterinin beyanı esas alınır. | %100 iade | Gerekçe finans ekranında görünür. İki taraf da talebi ve sonucu görür. |
| Müşteriyi bulamayan usta bildirir | Kesin saat varsa o saatten itibaren ve iş başlamadan | Anlık iade ve kesinti 0, tutar bekler | İki taraf bilgilendirilir. Yeni tarih kabul edilene kadar iş başlayamaz. Müşteri tam iadeyle iptal edebilir. |
| Taraflardan biri yeni tarih önerir | Yalnız ileri bir saat seçilebilir. Karşı taraf o saatten önce kabul eder. Öneren geri çekebilir, karşı taraf reddedebilir. | İade ve kesinti 0 | Öneri ve yanıt iki tarafa bildirilir. Açık öneri başlamayı engeller. Kabul yeni saati kesinleştirir. Ret veya geri çekme önceki durumu korur. |
| Müşteri itiraz açar | Başlama öncesinde iptal kaydı yokken veya iş devam ederken | Karara kadar ödeme bekler | Ayrı uyuşmazlık kaydı açılır. Kısmi iade ve banka neti T17 kapsamındadır. |
| Müşteri açık talebini kapatır | Teklif kabulünden önce | Ödeme ve iade yok | Bekleyen tekliflerin sahipleri bilgilendirilir. Kabul edilmiş talepte İşlerim ekranına yönlendirilir. |

**Pilot operasyon önerisi** — Finans, tam iade kuyruğunu ve destek ekibi yanıtsız gelmeme kayıtlarını ilk 24 saat içinde kontrol etsin. Saati geçen öneri reddedilerek veya geri çekilerek kapatılır. Otomatik ceza, hakediş veya yeni tarih oluşmaz. Bu süre ekip içi ilk inceleme hedefidir. Bankanın yansıtma süresi ve bağlayıcı hizmet süreleri C02 ve C03 kapsamında doğrulanacak.

### Doğrulama

- [Randevu testi](../../tests/e2e/appointment_http.php) aynı MySQL satırı üzerinde iki PHP sunucusu ve iki ayrı kullanıcı oturumu kullandı. Sekiz yarışın sekizinde bir istek başarılı oldu, diğeri HTTP 409 aldı. Çift sonuç oluşmadı.
- İki ayrı 500 TL test işinde müşteri iptali ve usta yokluğu sınandı. Her işte aynı yetkilinin onayı reddedildi. İkinci yetkiliyle test sağlayıcısına bir kez 50.000 kuruş iade gönderildi. Tekrar işleminde ikinci iade oluşmadı. İki kullanıcı için talep ve sonuç kayıtları sayıldı. İlk finans talebi test verisi olarak oluşturuldu. Yönetici tarayıcısından uçtan uca banka işlemi yapılmadı.
- Müşterinin yokluğu, geçmiş tarih, kendi önerisini kabul, eski öneri sürümü, ret, geri çekme, tekrar önerme, karşı tarafın kabulü ve saatten önce başlatma sınandı. [Sunucu kuralları](../../includes/paid-visits.php) · [Mobil işlemler](../../flutter_app/lib/features/jobs/visit_controls.dart)
- [Pilot testi](../../tests/e2e/pilot_http.php) kabul edilen talebin kapatılamadığını ve açık talebi kapatmanın para iadesi başlatmadığını doğruladı. Teslim ve itiraz regresyonları ayrıca geçti.

## X03 · Erken başlama kodu tamamlandı, hukuk incelemesi açık

[Ön bilgilendirme](../../legal/on-bilgilendirme.html) ve [mesafeli sözleşme](../../legal/mesafeli-sozlesme.html) aynı [mobil kaynaktan](../../flutter_app/lib/features/legal/legal_texts.dart) üretildi. [Sunucu kaydı](../../includes/consent.php) ve mobil sürüm `2026-12-15`. Ödeme ekranındaki iptal açıklaması kayıt metniyle eşleşiyor. Erken ifa atfı [Ticaret Bakanlığı, Mesafeli Sözleşmeler Yönetmeliği, m.15/1-h](https://tuketici.ticaret.gov.tr/data/5e819a8e13b876a1b04c7a4a/Mesafeli%20S%C3%B6zle%C5%9Fmeler%20Y%C3%B6netmeli%C4%9Fi.pdf#page=8) üzerinden kontrol edildi.

Pilot varsayımı olarak yeni hizmet işlerinde sözleşme kabulünden itibaren 14 gün boyunca erken başlatma ayrı müşteri onayı gerektirir. Ödeme onayı bu izni vermez. Eski işlere geriye dönük izin yazılmaz. Sunucu farklı metni, eski sürümü, usta adına onayı ve ikinci gönderimi reddetti. İş başladıktan sonra iş ve müşteri kimliği, kabul metni, sürümü ve UTC zamanı iş listesindeki `visit.consent` alanından tekrar okundu. Ekranda metin, sürüm ve tarih açılabilir.

**16 Aralık 2026 için kontrol** — Ürün ve hukuk ekibi şirket unvanını, adresini ve iletişim bilgisini doğrulamalı. Hizmet türleri, süre hesabı, istisnalar, eksik bilgilendirme, cayma kanalları ve eski işler için kural onaylanmalı. Yer tutucular korunuyor. Metinler yayıma hazır sayılmıyor.

## X04 · Tahsilat ve banka kontrolleri eklendi, sağlayıcı kabulü açık

- [Teklif](../../api/pro_offers.php) ve [ödeme](../../api/checkout.php) uygunluğu ayrı kontrol ediyor. Geçici kimlik yalnız açıkça ayrılmış sahte test profilinde kullanılabilir. Alıcıdan gelen anahtar tek başına yeterli olmaz. Teklif sonrası alt satıcı değişiminde ödeme kaydı oluşmadı.
- Gerçek akış için aktif PayTR profili, geçerli alt satıcı anahtarı, kabul referansı, kabul tarihi ve desteklenen tek aktarım yolu aranıyor. Hesap düzenlemesi eski kabulü geçersiz kılıyor. [Banka eşleştirmesi](../../includes/bank-eligibility.php) ödeme anındaki kabulü işlem ve partiyle karşılaştırıyor. Eski, sahte veya kabulü geri alınan kayıtlar banka dosyasına geçemiyor.
- Testte geçici veritabanında sentetik kabul bilgisi kullanıldı ve işlem geri alındı. Yerel ortam banka dosyası üretemedi. Sağlayıcı yönetim sisteminden gerçek bir kabul yüklenmedi. Mevcut banka dosyası kod yolu finans kararı anlamına gelmiyor.
- **16 Aralık 2026 için kontrol** — Finans ekibi sağlayıcı kabul belgesini ve tek aktarım yöntemini doğrulamalı. Kabul verisini güvenilir kaynaktan alma, eski kayıtları eşleştirme, başarısız satırı yeniden işleme ve aynı işte banka sonucunu gösterme açık.

## Test özeti

| Kontrol | Sonuç |
|---|---|
| PHP 8.2 ve MySQL 8.0.46 | Üç izole senaryo geçti. Şema yüklemesinden sonra randevu 40, pilot 47, teslim 20 kontrol. |
| PHP | 79 test dosyası geçti. Değişen ve yeni 34 PHP dosyası sözdizimi kontrolünden geçti. |
| JavaScript | 71 test geçti. Biome 37 dosyayı hatasız kontrol etti. |
| Flutter | İşler, itiraz, ödeme onayı, teklifler, hukuki metinler, kullanıcı onayı ve makbuz için 58 test geçti. Statik analiz temiz. |
| Sürüm kabulü | Android ve iOS kayıtları (`Ustanomi_Test_Kayitlari.md`) bekliyor. T17, T26 ve T28 kapanmadı. Gerçek ödeme, SMS, banka aktarımı, dağıtım ve cihaz bildirimi yapılmadı. |

Üretime geçmeden önce şema geçişleri ve uyumlu mobil sürüm birlikte planlanmalı. Önceki istemci ayrı erken başlama onayı gönderemez. Yerel testte sağlayıcıdan belirsiz yanıt alınması veya iade sonrasında sunucu kesintisi canlandırılmadı.
