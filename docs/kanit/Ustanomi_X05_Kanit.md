# X05 · PayTR tutar kontrolü

15 Aralık 2026 · Codex · Yerel `codex/p0-yerel-test` çalışma kopyası · Temel sürüm `f7acc4b`<br>
Ana plan (`Ustanomi_Gorevler.md`) · [Test senaryosu](../../tests/e2e/payments_http.php) · [Çalıştırma adımları](../../docs/PILOT_TEST.md)

**Sonuç** — Yerel geliştirme tamamlandı. Yedi ayrı test işinde yalnızca bedeli eşleşen ve taksit farkı bağımsız sorguyla doğrulanan iki iş başlatılabildi. İki işin her birinde 500 TL hizmet bedeli üzerinden 60 TL komisyon ve 440 TL usta payı kaydedildi. Usta payı, banka neti hesabından önceki tutardır.

| Senaryo | Tahsilat | Doğrulanan taksit farkı | Sonuç ve gün sonu kaynağı |
|---|---:|---:|---|
| Tutar eşit | 500,00 TL | 0,00 TL | İş başlayabilir · `SIGNED_CALLBACK` |
| Bir kuruş eksik | 499,99 TL | — | İnceleme · `UNDERPAID` |
| Bir kuruş fazla, sorguyla eşleşmedi | 500,01 TL | — | İnceleme · `UNEXPLAINED_EXCESS` |
| Üç taksit, durum sorgusuyla eşleşti | 513,40 TL | 13,40 TL | İş başlayabilir · `PAYTR_STATUS_INSTALLMENT` |
| Sorgu yanıtı yok | 513,40 TL | — | İnceleme · `UNEXPLAINED_EXCESS` |
| Süre dolduktan sonra tahsilat | 499,99 TL | — | Geç ödeme kuyruğu · `LATE_CALLBACK` |
| İş kaydı 501 TL, ödeme siparişi 500 TL | 500,00 TL | — | İnceleme · `JOB_PRICE_CONFLICT` |

Boş fark, tutarın taksit farkı olarak doğrulanmadığını gösterir. Geç tahsilatta iade incelemesine gerçek tahsilat tutarı taşındı. Otomatik iade yapılmadı.

## İşleyiş

[PayTR bildirim belgesi](https://dev.paytr.com/iframe-api/iframe-api-2-adim) ve [durum sorgusu](https://dev.paytr.com/durum-sorgu) esas alındı. İmzalı bildirimde toplam kuruş olarak gelir. Fazla tahsilatta sunucu aynı siparişi ayrıca sorgular. Sipariş tutarı, tahsilat, taksit sayısı, para birimi, ortam ve varsa iade bilgisi kontrol edilir. Tutarlar ondalık yuvarlama olmadan kuruşa çevrilir. Bildirimde tek başına gönderilen taksit beyanı kabul edilmez.

- [Sunucu kararı](../../includes/payments/paytr_callback.php) ve [tutar dökümü](../../includes/payments/paytr_amounts.php) aynı veritabanı işleminde kaydedilir. Durum sorgusu sırasında satır kilitlenmez. Sonuç kullanılmadan sipariş ve ödeme durumu tekrar kontrol edilir.
- İnceleme bekleyen kayıt `AMOUNT_REVIEW` durumundadır. İş başlayamaz, pay kaydı oluşmaz, zaman aşımı işlemi kaydı kapatmaz. Tekrar gelen bildirim ilk sonucu değiştirmez.
- Yönetim panelinde havuz listesi inceleme bekleyenleri öne alır. Finans ekranındaki **PayTR gün sonu CSV** seçilen İstanbul gününe ait kayıtları verir. Gün, sunucunun bildirimi kaydettiği zamana göre belirlenir. CSV tutarları kuruş, zaman damgası UTC cinsindendir. Sağlayıcı ve banka raporuyla karşılaştırma K05 kapsamında sürüyor.
- Mevcut test şemasına [2027_01_09_paytr_amounts.sql](../../database/migrations/2027_01_09_paytr_amounts.sql) bir kez uygulanır. Yeni kurulum şemasında alanlar bulunur. Geçmiş işlemlere tahmini fark yazılmadı.

## Doğrulama ve sınırlar

PHP 8.2 ve MySQL 8.0.46 üzerinde geçici veritabanında şema geçişi denendi. Test formu sentetik anahtarla imzalandı, doğrulayıcı ve bildirim işleyicisi doğrudan çalıştırıldı. Durum sorgusu yanıtları yerel örneklerdi. İş başlatma izinleri HTTP üzerinden kontrol edildi.

| Kontrol | Sonuç |
|---|---|
| X05 ödeme senaryosu | 43 kontrol geçti |
| Önceki uçtan uca senaryolar | Pilot 47, randevu 40, teslim 20 kontrol geçti |
| PHP ve JavaScript | 79 PHP test dosyası ve 71 JavaScript testi geçti |
| Kod kontrolü | Biome 37 dosyada, PHP sözdizimi 8 dosyada, Git fark kontrolü çalışma kopyasında geçti |

Gerçek sağlayıcı, kart, banka hesabı veya canlı sunucu kullanılmadı. Yetkili kullanıcıyla tarayıcıdan CSV indirme, PayTR’nin uç noktaya gerçek bildirim göndermesi ve iki mobil platformdaki sürüm kabulü ayrıca doğrulanmalı. Durum sorgusu başarısız olduğunda ödeme incelemede kalır. İncelemeyi otomatik yeniden deneyen veya kapatan bir işlem bu adımda eklenmedi. T16 ve T27 cihaz kayıtları açık. Sonraki kontrol için 16 Aralık 2026 önerildi.

### Son ödeme testi çıktısı

Geçici şema yüklendikten sonraki başarılı kontroller aşağıdadır.

```text
PASS exact verified form
PASS exact duplicate ignored
PASS exact amount and source
PASS exact one ledger split based on order
PASS exact start permission
PASS short verified form
PASS short duplicate ignored
PASS short amount and source
PASS short no ledger
PASS short start permission
PASS excess verified form
PASS excess duplicate ignored
PASS excess amount and source
PASS excess no ledger
PASS excess start permission
PASS valid verified form
PASS valid duplicate ignored
PASS valid amount and source
PASS valid one ledger split based on order
PASS valid start permission
PASS offline verified form
PASS offline duplicate ignored
PASS offline amount and source
PASS offline no ledger
PASS offline start permission
PASS late verified form
PASS late duplicate ignored
PASS late amount and source
PASS late no ledger
PASS late start permission
PASS late charge exact refund basis
PASS conflict verified form
PASS conflict duplicate ignored
PASS conflict amount and source
PASS conflict no ledger
PASS conflict start permission
PASS only excess triggers provider inquiry
PASS one audit per disputed amount
PASS review survives expiry worker
PASS Istanbul day boundary
PASS reject invalid calendar day
PASS no payable rows for reviewed payments
PASS day report preserves split and reason
```
