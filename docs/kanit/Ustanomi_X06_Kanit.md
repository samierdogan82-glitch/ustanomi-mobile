# X06 · Vergi, banka neti ve kart itirazı

15 Aralık 2026 · Codex · Yerel `codex/p0-yerel-test` çalışma kopyası · Temel sürüm `f7acc4b`<br>
Ana plan (`Ustanomi_Gorevler.md`) · [Yeniden çalıştırma](../../docs/PILOT_TEST.md) · [Şema geçişi](../../database/migrations/2027_01_10_finance_settlements.sql)

**Yerel geliştirme geçti. X06 uzman ve sağlayıcı teyidi bekliyor.** Örnek verilerle tam ve kısmi iade, kesinti, belge kaydı, banka tutarı ve kart itirazı uzlaştırıldı. Canlı ödeme veya banka dosyası gönderimi yapılmadı.

## Deneme sonuçları

Tutarlar TL cinsindedir. Sağlayıcı masrafı sütunu yalnızca ustaya yansıtılan örnek masrafı gösterir. KDV, hizmet bedeline dahildir. Banka netinden ikinci kez düşülmez.

| Senaryo | Hizmet | İade | Kalan KDV | KDV hariç kalan | Komisyon | Usta payı | Tevkifat | Masraf | Banka neti |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| T13 · Mükellef | 2.500,00 | 0,00 | 416,67 | 2.083,33 | 300,00 | 2.200,00 | 20,83 | 25,00 | **2.154,17** |
| T17 · Kısmi iade | 500,00 | 140,00 | 60,00 | 300,00 | 43,20 | 316,80 | 3,00 | 5,00 | **308,80** |
| T17 · Tam iade | 500,00 | 500,00 | — | — | 0,00 | 0,00 | — | — | **0,00** |
| T28 · Belgeli istisna örneği | 500,00 | 0,00 | 83,33 | 416,67 | 60,00 | 440,00 | 0,00 | 5,00 | **435,00** |

**17 Aralık 2026 · G2 / H1** — T28 için 8.333 kuruş KDV ayrıca girildi. Test, KDV hariç tutarın 41.667 kuruş, tevkifatın sıfır ve banka netinin 43.500 kuruş olduğunu doğruladı. T17’nin 6.000 kuruş KDV girdisi korundu. Aşağıdaki önceki test dökümü 16 Aralık çalışmasına aittir.

- T13’te 134 TL taksit farkı hizmet bedeline veya kesinti hesabına eklenmedi. 2.500 TL, 300 TL komisyon, 20,83 TL tevkifat, 25 TL masraf ve 2.154,17 TL banka netine ayrıldı.
- T17’de müşteri iki ayrı işte itiraz açtı. Her işte iki farklı yetkiliyle birer test iadesi yapıldı. Tekrar denemesinde ikinci iade olmadı. Tam iadede banka paketi oluşmadı. Kısmi iadede 308,81 TL banka sonucu reddedildi, 308,80 TL kabul edildi.
- T28’de vergi durumu, istisna gerekçesi veya mali müşavir referansı eksikse kayıt tamamlanmadı. Önizleme banka hareketi oluşturmadı. Aynı ustaya ait tek transferin bir kısmını başarısız gösterme denemesi reddedildi.
- T29’da kısmi iadeli iş için 500 TL kart itirazı girildi. Tekrar bildiriminde tek dosya ve ilk sorumlu korundu. Önceki 140 TL iade ve banka referansı dosyaya bağlandı. 360,01 TL ek borç reddedildi. 360 TL kaydedilince dosya kapandı. Tekrar bildirimi dosyayı açmadı. Yeni iade ve yeni aktarım oluşmadı.

## Hesap ve belge kaydı

[Hesap kodu](../../includes/settlement.php) kuruşla çalışır. İade sonrası hizmet bedelinden faturadaki kalan KDV çıkarılır. Bu örneklerde komisyon ve sağlayıcı masrafı kesinti matrahını azaltmaz. %1 oranlı hesap, kuruşa yarım yukarı yuvarlanır. İstisna için gerekçe ve belge referansı istenir. Bunlar [GİB’in ilgili açıklaması](https://gib.gov.tr/mevzuat/kanun/433/ozelge/38738) ile [330 Seri No.lu Gelir Vergisi Genel Tebliği](https://www.gib.gov.tr/mevzuat/kanun/433/teblig/6659) doğrultusunda oluşturulmuş pilot varsayımlarıdır. Gerçek bir ustanın hukuki statüsü veya Ustanomi’nin yükümlülüğü bu testle belirlenemez.

[Finans ekranı](../../admin/admin-settlement.js) iş numarasıyla açılır. Hizmet faturası, komisyon faturası, sağlayıcı dökümü, mükellefiyet veya istisna belgesi, mali müşavir onay referansı ve hesap sürümü ayrı tutulur. [Finans API’si](../../api/admin/finance.php) ve [mutabakat işlemleri](../../includes/admin-settlements.php) oturum, yetki, CSRF, işin tarafları ve gerekçe kontrollerini uygular. Belge numaraları finans görevlisinin beyanıdır. Harici belgenin gerçekliği otomatik doğrulanmaz. Sistem fatura düzenlemez.

Banka dosyasına ve ödeme bildirimine kesinti sonrası tutar gider. Eski kayıtlara varsayımsal bir vergi durumu yazılmaz. Kart itirazı dosyası dışarıda gerçekleşmiş hareketin kaydını tutar. Aynı ödeme için farklı ikinci bir dosya referansı otomatik birleştirilmez, inceleme gerekir.

## Açık doğrulamalar

| Sorumlu | 16 Aralık 2026 için önerilen kontrol |
|---|---|
| Mali müşavir | Mükellefiyet, istisna, geçerli oran, matrah, yuvarlama, iade dönemi ve iki fatura için yazılı örnek doğrulaması |
| Finans ve sağlayıcı | Sağlayıcı masrafının kime ait olduğu, kesintinin hangi tarafta yapıldığı, önceki iadeyle çakışan kart itirazı ve gerçek banka satırının eşleşmesi. [PayTR transfer belgesi](https://dev.paytr.com/platform-transfer-talebi/transfer-talimatinin-verilmesi) |
| Ürün ve kalite | Yetkili tarayıcı oturumunda panel denemesi, eski kayıtların eşleştirilmesi, hatalı belgenin düzeltilmesi ve T13, T17, T28, T29 cihaz kabulü (`Ustanomi_Test_Kayitlari.md`) |

## Teknik doğrulama

[56 yerel işlem kontrolü](../../tests/e2e/settlement_http.php) ve [16 hesaplama kontrolü](../../tests/php/settlement_test.php) geçti. Banka paketi onaylı örnek veriyle oluşturuldu. Yönetici oturumları geçici test veritabanında tanımlandı. Gerçek banka bağlantısı, PayTR kart itirazı bildirimi, GİB belge doğrulaması ve tarayıcı üzerinden uçtan uca akış denenmedi.

| Kontrol | Sonuç |
|---|---|
| PHP 8.2 ve MySQL 8.0.46 | Yeni şema ve yükseltme denendi. Beş senaryoda 206 kontrol geçti. |
| PHP | 80 test dosyası geçti. 16 hesaplama kontrolü bu dosyalara dahil. |
| JavaScript | 74 test geçti. [Üç yeni panel testi](../../tests/admin-settlement.test.mjs) dahil. |
| Kod kontrolü | Biome 39 dosyada, PHP sözdizimi 8 dosyada ve Git fark kontrolü başarılı. |

### Son X06 denemesinin başarılı kontrol satırları

```text
PASS full customer opens dispute
PASS full repeat refused
PASS full one provider refund
PASS finance_job A HTTP 200
PASS full refund leaves no pro share or commission
PASS partial customer opens dispute
PASS partial repeat refused
PASS partial one provider refund
PASS finance_job A HTTP 200
PASS partial settlement uses corrected fee and prior refund
PASS record_settlement C HTTP 403
PASS record_settlement A HTTP 403
PASS payout_create A HTTP 409
PASS record_settlement A HTTP 409
PASS record_settlement A HTTP 409
PASS record_settlement A HTTP 409
PASS preview_settlement A HTTP 200
PASS preview does not finalize money
PASS record_settlement A HTTP 200
PASS record_settlement A HTTP 200
PASS same settlement replay
PASS record_settlement A HTTP 409
PASS finance_job A HTTP 200
PASS partial gross conserved
PASS record_settlement A HTTP 200
PASS finance_job A HTTP 200
PASS exception visible with no withholding
PASS record_settlement A HTTP 200
PASS finance_job A HTTP 200
PASS T13 fees and tax exclude installment difference
PASS payouts A HTTP 200
PASS bank rows recheck evidence
PASS payout_create A HTTP 409
PASS open_chargeback A HTTP 409
PASS payout_mark_paid B HTTP 422
PASS one kurus mismatch cannot mark paid
PASS payout_mark_paid B HTTP 200
PASS payout_mark_paid B HTTP 409
PASS open_chargeback A HTTP 200
PASS open_chargeback B HTTP 200
PASS same case different operator retains owner
PASS open_chargeback B HTTP 409
PASS payouts A HTTP 200
PASS one open case visible in queue
PASS finance_job A HTTP 200
PASS case matches bank and refund
PASS close_chargeback B HTTP 409
PASS close_chargeback A HTTP 409
PASS close_chargeback A HTTP 200
PASS close_chargeback A HTTP 200
PASS close replay ignored
PASS open_chargeback B HTTP 200
PASS repeat after closure cannot reopen
PASS payouts A HTTP 200
PASS closed case removed from queue
PASS one closed case, no new refund or transfer
```
