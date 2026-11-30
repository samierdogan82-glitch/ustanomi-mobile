# İlham referansı: hizmet pazaryerleri ve canlı yayın hediyeleri

Kaynaklar: kullanıcının paylaştığı armut.com ekran görüntüleri (2026-11-30; site
otomatik tarayıcıya 403 verdiği için doğrudan okunmadı), yabancı benzerler
(Thumbtack, TaskRabbit, Angi) hakkında herkese açık değerlendirmeler, TikTok LIVE
hediye ekonomisi hakkında herkese açık anlatımlar. Hiçbir metin, görsel, ikon
veya veri kopyalanmadı; yalnızca genel iş akışı fikirleri alındı.

## Hukuki sınırlar

**Alınabilir (fikir / genel desen):** iş akışı, adım adım form, kategori kartı,
puan/yorum sayısı gösterimi, "nasıl çalışır" anlatımı, doğrulama rozeti.

**Alınmaz:**
- Marka unsurları: "Armut" adı, armut logosu, yeşil marka kimliği, "Hizmet Piş,
  Ağzıma Düş" sloganı ve benzeri sloganlar (6769 SMK).
- Metinler (başlıklar, kart açıklamaları, "Kaliteli Hizmet Al / Zaman Kazan /
  Garantide Ol / Kolayca Kullan" kalıbının birebir ifadesi), fotoğraflar, çizimler (5846 FSEK).
- Sitedeki sayılar (profesyonel sayısı, yorum sayısı, puanlar) ve listeler —
  veri çekilmez, kendi verimiz gösterilir (FSEK veri tabanı hakkı, KVKK).
- Ayırt edici görünüm bütününü taklit (TTK 54-55 haksız rekabet).
- Rakip markayı reklam anahtar kelimesi / karşılaştırmalı reklamda kullanmak
  (ayrı hukuki inceleme).

## Ekran görüntülerinden doğrulanan desenler → Ustanomi

| Desen | Ustanomi'de durum | Uyarlama (kendi tasarımımızla) |
|---|---|---|
| Ana ekranda tek arama kutusu "hangi hizmet?" | Keşfet'te arama var | Akış dışında, girişte büyük arama + meslek önerileri |
| Üstte kategori menüsü (temizlik, tadilat, nakliyat…) | 6 meslek kümesi var | Küme çipleri; tüm meslekleri kapsar |
| "Trend hizmetler" kartları: görsel + uzman sayısı + puan + yorum sayısı | Yok | Kendi verimizden; sayı azken sayıyı gizle |
| 3 adım: birkaç soruda anlat → teklif al → karşılaştır ve seç | Talep formu tek ekran | Kümeye özel 3-5 soru sihirbazı; tarih/saat seçici |
| "İletişim bilgilerini gizli tut" seçeneği | Telefon maskeleme var (KVKK) | Talep formunda açık seçenek olarak göster |
| Dört güven vaadi (kalite, zaman, garanti, kolaylık) | Escrow var ama anlatılmıyor | Kendi cümlelerimizle: "Para, iş onaylanınca uzmana geçer" |
| "Hizmet veren olarak katıl" bölümü | "Profesyonel hesaba geç" var | Giriş ekranında ve Keşfet'te görünür çağrı |
| Popüler hizmetler link listesi (SEO) | Yok (mobil) | Web sürümünde şehir+meslek sayfaları |

## Benzer uygulamalardan dersler

Herkese açık değerlendirmelerde en sık şikâyetler: uzmanın gelmemesi, gelince
fiyatın yükselmesi, anlaşmazlıkta destek eksikliği, agresif satış/abonelik.
Ustanomi'nin karşılığı:
- Escrow: para iş onaylanana kadar bekler (var).
- Teklif fiyatı bağlayıcı; değişiklik ancak müşteri onayıyla (öneri).
- Anlaşmazlık akışı (var: `/jobs/:id/dispute`), süre taahhüdüyle.
- Gelmeyen uzmana otomatik ceza/puan düşüşü (öneri).

## Canlı yayın hediyeleri (meslek kümesine göre)

`includes/live_gifts.php`: her kümeye 4 basamak (ucuzdan efsaneye) + 2 genel hediye.
Örnek oto: Buji (10) → Seramik Disk (100) → Twin Turbo (400) → **Altın Piston** (1000 jeton).
İsimler ve çizimler Ustanomi'ye ait olmalı; TikTok vb. hediye çizimleri kullanılmaz.

Uyulacak kurallar:
- Jeton App Store / Google Play uygulama içi satın almayla satılır (dijital ürün).
- Hediye göndermek göndericinin jeton bakiyesinden düşer; bakiye yoksa gönderilemez.
  Bu cüzdan yapılana kadar gönderim kapalı (503 `LIVE_GIFTS_UNAVAILABLE`).
- Rastgele ödül / kutu açma yok (kumar benzeri).
- Jeton satın alma 18+; yayıncı ödemesi KYC + fatura/vergi sürecinden geçer;
  jetonun paraya dönüşümü için 6493 sayılı Kanun açısından hukukçu görüşü alınır.

## Bizim farkımız (korunacak)
Video/hikâye akışı, tüm meslekler, Instagram/TikTok derinliğinde profil, iş başında canlı yayın.
