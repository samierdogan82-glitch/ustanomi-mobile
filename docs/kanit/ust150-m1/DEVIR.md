# UST150 M1 · Antigravity için entegrasyon devri
30 Aralık 2026 · Yerel çalışma · başlangıç 1e9adce107d6a62b122a3289ae50188540b4eddc

## İlk işlem
**AG, 098–105 işini ve bekleyen router, ekran, önizleme, test değişikliklerini kendi alanında tut.** Bu paket mevcut RC1 üzerine yazmaz. 098–105 için her numarada mobil genişlikte gerçek görüntü, eylem öncesi/sonrası, odak, geri davranışı, hatalı işlem ve yeniden açılışta kalıcılık kaydı bekleniyor. Örnek veriyi ve gerçek API davranışını ayrı sütunlarda tut. Hesap silme yalnızca sahte hesapta simüle edilmeli.

1. Önce [matriste](UST150.csv) kendi satırlarını ve [yerel kanıtı](KANIT.md) incele. Renderın bitmesi işlevsel kabul sağlamaz. Kayıtlı tabanın, henüz kaydedilmemiş dosyaların ve yeni görev sahiplerinin listesini yeniden çıkar. Çakışırsa aktarımı durdur ve aynı dosyayı tek yazara bırak.
2. Değişiklikleri yalnız yeni bir inceleme kopyasında, [dosya listesi](DOSYALAR.csv) üzerinden değerlendir. M1 üç parçaya ayrıldı. Önce K3 ve T10 test düzeltmesini, sonra bildirim dilimini, son olarak kanıtları incele. Teslim paketleri ayrı tutulur. Mevcut kirli RC1 üzerinde uygulama, dal değiştirme veya IDE Accept/Reject yapma.
3. AG 098–105 kilidini kapatıp yeni inceleme tabanını bildirince giriş noktalarını AG doğrulasın. Codex API, yetki ve veri sözleşmesi regresyonunu yeni tabana göre tekrarlasın. Özellikle ekran çağrılarında değişen ReportRepository.report dönüşünü ve demo beklentilerini kontrol et. Menüdeki eski “Şikâyet et” etiketi korunuyor. Ayarlara veya desteğe takip kısayolunu ancak ekran sahibi eklesin.
4. Birleştirme kararı için tam Flutter, PHP, Node, E2E, Biome, sır taraması ve erişilebilirlik çıktısını aynı sürüme bağla. Görsel farkları ayrıca onaya sun. Otomatik aktarım, dış paylaşım, canlı ödeme ve yayın bu pakete dahil değil.

## Kilometre taşı · Müşteri ve usta aynı iş durumunu görür
Amaç, misafir keşfinden teklife, randevuya, teslim ve itiraza kadar bir hizmet kaydını iki rol ve iki oturum boyunca tutarlı kılmak. Ekran sayısını sürüm kriteri olarak kullanma. Aşağıdaki sahiplik, devam eden AG ve M1 kapsamı dışında öneridir.

| Sıra ve kapsam | Sahip ve önkoşul | Kabul için gerekli kanıt |
|---|---|---|
| 0 · 001–010, 088–105 | AG kabuk ve hesaplar. Codex oturum sözleşmesi. AG kilidi kapanmalı | OTP, rıza, misafir, askıya alma, çevrimdışı, hesap değişimi ve geri. Hesap B’de A’ya ait taslak, medya veya bildirim görünmez. 004–006 ve 009 için eksik Chrome kayıtlarını kapat. |
| 1 · 011–042 ve 106–125 | AG içerik ve medya arayüzü. Codex arama, sahiplik ve medya servisleri. Önce oturum sınırı | Konya, Meram, birden fazla ilçe, kategori, eski eş adlar, boş sonuç. Dosya izni reddi, yeniden deneme, EXIF, süresi dolan hikâye, engel sonrası önbellek. 016–017 kapalı, 022 arşiv. |
| 2 · 043–064, 126–132 | Codex talep, teklif, KYC ve hakediş uygunluğu. AG ekran bağları. Önce profil yetkisi | Müşteri → iki usta → revizyon → seçim. offerVersion ve totalKurus eskiyse 409 ve yeniden oku. Yanlış ilçe, meslek, yetkisiz belge ve profil reddedilir. Özel adres ödeme öncesi gizli kalır. |
| 3 · 065–080 | Codex sahte ödeme, iş ve muhasebe sözleşmesi. AG durum ekranları. Önce imzalı teklif sürümü | İki cihazda bir kazanan, bir işlem ve doğru tutar. 3DS güvenli dönüş, belirsiz durumda yeniden sorgu, çift çekim yok. Keşif/başlangıç, çok gün, müşteri/atölye, teslim, uyuşmazlık, kısmi iade. |
| 4 · 081–087 ve 133–138 | Codex 135–136 ve API. AG giriş, mesaj ve destek bağlantısı. Hukuk ve operasyon genel destek türünü belirler | İçerik, iş itirazı ve genel destek ayrı. DM alıcı kontrolü, hesap değişiminde kapanma, eski kayda erişim, kapalı hesap için yardım. 138, BG numarası kullanamaz. |
| 5 · 139–144 | Operasyon ve güvenlik incelemesi, mobil yönetim ürün onayı bekler | Uygulama ADMIN rolünden yönetici oturumu türetme. En dar izin, CSRF, işlem sahibi, gerekçe, farklı onaylayan, denetim izi. 141 kararından sonra 136 yalnız genel sonucu gösterir. |
| Ayrı karar · 145–150 | Ürün sahibi | Canlı atölye ve fiziksel ürün siparişi pilot dışı. Mevcut senkronizasyon veya hizmet ödeme yolunu açma. |

## Katmanlar ve kabul kapıları
- AG navigasyon, görsel bileşenler ve odak sırasını yönetir. Ekran → Riverpod repository → oturumlu ApiClient → PHP izin/doğrulama → PDO işlem sınırı. Demo sağlayıcı açıkça işaretlenir. Kimlik veya yetki istek gövdesinden türetilmez. Hesap değişiminde bekleyen yanıtın önceki kullanıcıya ait olması halinde görünümü kapat.
- İş durumu sunucudan gelir. Bildirim, iş, teklif ve finans ayrı kimlikler kullanır. Tutar tamsayı kuruş, tarih ve saat dilimi açık, sürüm uyuşmazlığı tekrar okuma gerektirir. 401/403 için oturumu kontrol et, 404 ile başkasının varlığını gizle, 409 ile yeniden oku, 429 için bekle. Ağ kesintisinde başarı gösterme.
- Erişilebilirlik hedefleri 320/390/430 dp, yüzde 200 metin, 48 dp hedefler, odak sırası, klavye ve ekran okuyucu ile duyurulan hatalar. Açık zemin, marka dosyaları ve numaralı referans esas. Cihaz çerçevesi ile sunum açıklamaları ürün içeriği değil.
- Performans kabul önerisi, aynı cihazda soğuk ve sıcak ölçüm, kare süreleri, bellek, ağ istek sayısı, API p95 ve DB planını tabanla karşılaştırmak. Büyük medya için görünmeyen oynatıcıları durdur. Liste sorgularında sınırlı sayfalama kullan. Bildirim sorgusu tek PK satırı, yeni kayıt kilidi aynı kullanıcıyla sınırlı. Yük testi yapılmadı.
- Açık risk listesine önceki Claude devrindeki UC-B-01 ve UC-B-02 iddialarını ekle. Güncel sürümde bağımsız doğrulanana dek kapatma. Finans veya otomatik serbest bırakma kodunu bu paketle taşıma.
