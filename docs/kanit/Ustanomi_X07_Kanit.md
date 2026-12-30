# X07 · Garanti koşulları ve saha desteği

15 Aralık 2026 · Yerel çalışma kopyası `codex/p0-yerel-test` · Temel sürüm `f7acc4b`

Ana plan (`Ustanomi_Gorevler.md`) · Test kayıtları (`Ustanomi_Test_Kayitlari.md`) · [Yerel çalıştırma](../../docs/PILOT_TEST.md) · [Şema geçişi](../../database/migrations/2027_01_11_service_support.sql)

**Yerel geliştirme ve testler tamamlandı.** Ürün ve hukuk onayı, destek operasyonu ve cihaz kabulü açık. Canlıya dağıtım, gerçek ödeme ve dışarıya bildirim yapılmadı.

## Pilot kararı

[Usta teklif formu](../../flutter_app/lib/features/requests/pro_offer_screen.dart) ve [teklif API’si](../../api/pro_offers.php) varsayılan olarak 12 aylık platform garantisi veriyordu. Formda 24 ay da seçilebiliyordu. Sunucu metni serbestçe kabul ediyordu. [Uygulamadaki sözleşme](../../flutter_app/lib/features/legal/legal_texts.dart) ise işçilik kusurunu gidermeyi ustaya yüklüyordu.

| Konu | Varsayılan teklif | Ustanın açık seçimi |
|---|---|---|
| Ek garanti veren ve süre | Ek garanti yok | Teklifi veren usta, teslimden itibaren 6 ay |
| Kapsam ve giderim | Özel giderim taahhüdü yok | Bu işteki işçilik kusurunu yeniden çalışarak giderme |
| Masraf | Ek masraf taahhüdü yok | Yeniden işçilik ve yol ustaya ait |
| İstisna | Ek kapsam yok | Malzeme kusurları ve kullanıcı kaynaklı hasar ek kapsam dışında |
| Başvuru | İşlerim → Destek | İşlerim → Destek |

Altı ay, mevcut usta seçeneğinden alınmıştır. Masraf, kapsam, süre başlangıcı ve istisnalar pilot önerisidir. Ek garanti seçimi tüketicinin yasal haklarını sınırlamaz. Metin kontrolünde [Ticaret Bakanlığının ayıplı hizmet açıklaması](https://tuketici.ticaret.gov.tr/yayinlar/tuketici-bilgi-rehberi/ayipli-mal-ve-hizmetler-hakkinda-bilgilendirme) ve [6502 sayılı Kanun’un 15. maddesi](https://tuketici.ticaret.gov.tr/data/5e81982d13b876a1b04c7a42/00-T%C3%9CKET%C4%B0C%C4%B0N%C4%B0N%20KORUNMASI%20HAKKINDA%20KANUN.pdf#page=6) esas alındı. Uygulamaya özgü şartlar için yazılı hukuk onayı bekleniyor.

[Sunucu kuralları](../../includes/service-warranty.php) tanımsız etiketleri ve açıklamaya yazılan belirli garanti ifadelerini reddeder. Serbest metin kontrolü sözcük temellidir. Eskiden verilmiş, yeni seçeneklerle eşleşmeyen bekleyen teklifler geri çekilip yeniden verilmelidir. [Ödeme işlemi](../../api/checkout.php) bu teklifler için tahsilat başlatmaz. Kabul edilmiş eski sözleşmeler değiştirilmez. Yeni bir koşul kaydı bulunmayan eski işlerde destek ekibi asıl belgeye yönlendirilir.

Mobil ve sunucu metin sürümü `2026-12-15.2`. Aynı gün yapılan ikinci değişiklik için sürüme sıra numarası eklendi. Eski istemciler güncellenmeli ve metinler yeniden onaylanmalıdır. Onay ekranından açılan [ön bilgi ve sözleşme](../../flutter_app/lib/features/legal/legal_screen.dart) seçilen teklifin şartlarını gösterir. Genel web belgeleri şablondur. Ödeme anında [koşullar ve özet değeri](../../includes/consent.php) kaydedilir. [Makbuz](../../flutter_app/lib/features/jobs/receipt.dart) ve [destek](../../api/service_support.php) bu kopyayı kullanır.

## Üç örnek destek kaydı

Aynı tamamlanmış örnek işte üç başvuru açıldı. Gerçek bir olay veya müşteri verisi kullanılmadı.

| Kayıt | Denenen sonuç | Kontrol |
|---|---|---|
| Hasar | Hasarın giderildiği ve başvuranın doğruladığı örnek sonuç | Tekrar bildiriminde ikinci kayıt oluşmadı. |
| Yaralanma | Güvenlik ekibine iletim ve geri dönüşün yapıldığı örnek sonuç | Başvuru sırada önce gösterildi. Tıbbi sonuç kaydedilmedi. |
| Yeniden işçilik | İşin yeniden yapıldığı ve bildirenin doğruladığı örnek sonuç | Kapanışta ikinci ödeme veya iade oluşmadı. |

[Destek paneli](../../admin/admin-support.js) ve [yönetim API’si](../../api/admin/service_support.php) sonuç doğrulamasını kaydeder. Yönlendirme, geri dönüş ve fiili giderim ekiplerin dışarıda yürüttüğü işlemlerdir. Form sağlık belgesi veya serbest metin toplamaz. Kayıt açmak ödeme itirazı başlatmaz. Usta ve müşteri birbirinin başvurularını göremez. İşin tarafı olan yönetici dosyayı kapatamaz. Üç kapanış için üç denetim kaydı oluştu. Tekrar denemesi yeni hareket yaratmadı.

## Doğrulama

| Denetim | Sonuç |
|---|---|
| [Pilot HTTP senaryosu](../../tests/e2e/pilot_http.php) ve [destek kayıtları](../../tests/e2e/service_support.php) | Geçici MySQL ve sahte ödeme ile önceki adımlar dahil 93 kontrol geçti. 32 satır X07 etiketi taşıyor. |
| [PHP koşulları](../../tests/php/service_warranty_test.php) | 81 PHP test dosyası geçti. 12 PHP dosyasının sözdizimi denetlendi. |
| [Flutter garanti ve destek ekranları](../../flutter_app/test/service_warranty_test.dart) | Teklif, sözleşme, oturum onayı, makbuz ve iş akışlarını kapsayan 11 dosyada 78 test geçti. Demo makbuzu da ek garantisiz varsayılanı kullanıyor. |
| [Yönetim paneli](../../tests/admin-support.test.mjs) | 75 JavaScript testi geçti. Biome 41 dosyada ve Git fark denetiminde hata yok. |

## Kapanış için beklenenler

- Ürün ve hukuk ekibi süre başlangıcını, kapsamı, malzeme ve yol masraflarını, istisnaları ve sözleşme metnini onaylamalı.
- Destek ekibi hasar, yaralanma ve yeniden işçilik için gerçek muhatabı, yanıt sürelerini ve geri dönüş kanıtını belirlemeli. Yönetim ekranı yetkili tarayıcı oturumunda denenmeli.
- Android ve iOS üzerinde T32 garanti akışı kaydedilmeli. Mesleki belge süresi X10 kapsamında ayrıca sınanmalı. Bu turda gerçek cihaz ve tarayıcı kabulü yapılmadı.

## Geçici pilotun kontrol çıktısı

```text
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
PASS pro_offers HTTP 400 INVALID_WARRANTY
PASS X07 invalid warranty rejected
PASS pro_offers HTTP 400 INVALID_WARRANTY
PASS X07 invalid warranty rejected
PASS pro_offers HTTP 400 INVALID_WARRANTY
PASS X07 invalid warranty rejected
PASS pro_offers HTTP 400 INVALID_WARRANTY
PASS X07 invalid warranty rejected
PASS pro_offers HTTP 400 INVALID_WARRANTY
PASS pro_offers HTTP 201
PASS X07 explicit pro warranty
PASS X07 no platform promise on stale offer
PASS checkout HTTP 409
PASS X07 stale offer has no payment
PASS checkout HTTP 400 CONSENT_REQUIRED
PASS checkout HTTP 409
PASS X04 stale merchant cannot create a payment
PASS checkout HTTP 200
PASS T13 fake payment 2500 = 300 + 2200
PASS checkout HTTP 200
PASS retry returns same transaction
PASS leads HTTP 409 LEAD_HAS_ACCEPTED_OFFER
PASS X02 accepted lead cannot cancel a paid job
PASS escrow_jobs HTTP 409
PASS escrow_jobs HTTP 200
PASS T26 separate consent required
PASS escrow_jobs HTTP 403
PASS escrow_jobs HTTP 409
PASS escrow_jobs HTTP 409
PASS escrow_jobs HTTP 200
PASS escrow_jobs HTTP 409
PASS escrow_jobs HTTP 200
PASS escrow_jobs HTTP 200
PASS T26 stored consent readable after start
PASS escrow_jobs HTTP 200
PASS escrow_jobs HTTP 200
PASS reviews HTTP 201
PASS reviews HTTP 403
PASS one review and one approved fake transaction
PASS X07 original paid terms preserved
PASS service_support HTTP 404
PASS service_support HTTP 400
PASS service_support HTTP 200
PASS X07 DAMAGE linked to the original contract
PASS service_support HTTP 200
PASS X07 INJURY linked to the original contract
PASS service_support HTTP 200
PASS X07 REWORK linked to the original contract
PASS service_support HTTP 200
PASS X07 duplicate ignored
PASS X07 reporter isolation
PASS X07 FINANCE support HTTP 403 expected 403
PASS X07 SUPPORT support HTTP 200 expected 200
PASS X07 injury first and only necessary terms disclosed
PASS X07 SUPPORT support HTTP 403 expected 403
PASS X07 SUPPORT support HTTP 200 expected 200
PASS X07 own case hidden from staff
PASS X07 SUPPORT support HTTP 403 expected 403
PASS X07 SUPPORT support HTTP 409 expected 409
PASS X07 SUPPORT support HTTP 400 expected 400
PASS X07 SUPPORT support HTTP 200 expected 200
PASS X07 SUPPORT support HTTP 200 expected 200
PASS X07 SUPPORT support HTTP 200 expected 200
PASS X07 SUPPORT support HTTP 200 expected 200
PASS service_support HTTP 200
PASS X07 three distinct resolutions and no reopen
PASS X07 SUPPORT support HTTP 200 expected 200
PASS X07 queue empty and audit once per resolution
PASS X07 no financial changes
PASS leads HTTP 201
PASS pro_offers HTTP 201
PASS X07 no automatic warranty
PASS pro_offers HTTP 201
PASS X07 no automatic warranty
PASS T08 two independent bids on open lead
PASS leads HTTP 200
PASS X02 closing an open lead has no refund
PASS X04 fake funds excluded
PASS X04 checkout and acceptance match
PASS X04 local test cannot authorize export
PASS X04 only the matching batch can export
PASS X04 revoked acceptance blocks approved batch
PASS A02 API flow
```
