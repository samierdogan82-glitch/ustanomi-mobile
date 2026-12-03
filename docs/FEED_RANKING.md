# "Senin için" sıralaması

Kod: `includes/feed-rank.php`. Testler: `tests/php/feed_rank_test.php`, `tests/php_db/feed_rank_test.php`.

## 1. Kalite puanı (`talent_posts.rank_score`)

Herkes için aynı sayı; kişisel veri kullanmaz.

```
puan = 1000 × oran × hacim × yenilik × usta × şikâyet × keşif
```

| Çarpan | Ne yapar |
|---|---|
| oran | (beğeni×1 + yorum×2 + kaydetme×3 + teklif isteği×5) / izlenme. Az izlenmiş video ortalamaya çekilir (50 izlenme, %8); üst sınır 0,6 |
| hacim | 1 + ln(1 + toplam ağırlıklı etkileşim) / 5 |
| yenilik | 72 saatte yarılanır; puanın %25'i hiç düşmez |
| usta | onaylı +%15; en az 3 değerlendirmeyle 3,0 üstü puan +%20'ye kadar |
| şikâyet | açık şikâyet başına bölen 0,5 artar |
| keşif | 30'dan az izlenmiş ve 48 saatten yeni videoya ×1,5 |

Puanı olmayan (0) videolar kendi aralarında eski `trending_score` sırasını korur.

## Açma

1. Migration: `database/migrations/2026_12_27_feed_rank_score.sql`.
2. `ustanomi.env`: `USTANOMI_FEED_RANK=1`. Varsayılan kapalıdır; kapalıyken akış eski sıradadır.
3. İsteğe bağlı cron (10 dakikada bir): `scripts/feed-rank.php`. Cron yoksa akış isteği, puanlar 10 dakikadan eskiyse kendisi yeniler (aynı anda tek istek).

Önizleme: `php scripts/feed-rank.php --dry-run` ilk 20 videoyu puanıyla yazar, hiçbir şey kaydetmez.

## 2. Kişisel ilgi (`includes/feed-affinity.php`)

Giriş yapmış izleyici için, son 30 günde yaptıklarından çıkarılır ve 30 dakika önbellekte tutulur (`user_cluster_affinity`, `user_feed_profiles`). Hesap silinince birlikte silinir.

| Sinyal | Ağırlık |
|---|---|
| izleme | 0,2 |
| beğeni | 1 |
| yorum | 1,5 |
| kaydetme | 2 |
| takip | 3 |
| teklif isteği (bir videodan veya ustaya doğrudan) | 5 |

Ağırlıklar 14 günde yarılanır; en güçlü kategori 1,0 olacak şekilde ölçeklenir, en çok 8 kategori tutulur. Kendi videoların sayılmaz. Ev şehri: son talebin şehri, yoksa ustanın kendi profil şehri.

Bir videoya etkisi (kalite puanıyla çarpılır): kategori ilgisi +%60'a kadar, aynı şehir ×1,25, takip edilen usta ×1,15, daha önce görülmüş ×0,35.

Açma: migration `2026_12_28_feed_affinity.sql`, sonra `USTANOMI_FEED_RANK=1` ile birlikte `USTANOMI_FEED_PERSONAL=1`. Akışa bağlanması 3. bölümde.

## 3. Akışın kurulması (`includes/feed-assembly.php`)

Giriş yapmış izleyici için, `USTANOMI_FEED_RANK=1` ve `USTANOMI_FEED_PERSONAL=1` iken:

1. Kalite puanına göre en iyi 300 video aday alınır (engelleme, askıya alma, kategori ve etiket filtreleri aynen geçerli).
2. Her aday `kalite × kişisel çarpan` ile yeniden sıralanır.
3. Çeşitlilik: aynı ustadan art arda en çok 2, aynı kategoriden art arda en çok 3 video.
4. Keşif: her 10. sıra, izleyicinin ilgi göstermediği bir kategoriden, henüz görmediği en kaliteli videoya verilir.

Hiçbir video atılmaz; kurallar sağlanamıyorsa kalan en iyi video alınır.

Sıra ilk sayfada kurulur ve 30 dakika oturumda saklanır; sonraki sayfalar aynı sıradan okunur. Böylece izlenen video aşağı kaydığı için kaydırma sırasında tekrar ya da atlama olmaz. Arada gizlenen video sayfadan düşer.

Misafirler ve bayrak kapalıyken herkes: yalnız kalite sırası.

## 4. İzleyicinin kontrolü

- **"İlgilenmiyorum"** (ana sayfadaki gönderi menüsü): gönderi o izleyiciye bir daha gösterilmez ve kategorisine eksi puan yazar. Geri alınabilir. Tablo: `post_not_interested`. API: `talent_feed.php` `action=not_interested` `{talentPostId, on}`.
- **"Kişiselleştirilmiş akış"** (Ayarlar > Gizlilik): `users.feed_personal`. Kapatınca ilgi kayıtları (`user_cluster_affinity`, `user_feed_profiles`) silinir, yeniden üretilmez ve izleyici yalnız kalite sırasını görür. "İlgilenmiyorum" işaretleri kapalıyken de geçerlidir. API: `notifications.php` `prefs.feedPersonal`, `action=set_feed_personal`.

Migration: `2026_12_29_feed_controls.sql`. `USTANOMI_FEED_PERSONAL=1` açılmadan önce 27, 28 ve 29 numaralı migration'ların üçü de uygulanmış olmalı.

### KVKK aydınlatma metni için öneri (hukuki onay gerekir, metne henüz eklenmedi)

> **Akışın kişiselleştirilmesi.** "Senin için" akışındaki gönderilerin sırasını belirlemek için uygulama içindeki şu işlemlerinizi kullanırız: izlediğiniz, beğendiğiniz, kaydettiğiniz ve yorum yaptığınız gönderiler, takip ettiğiniz ustalar, açtığınız talepler ve "İlgilenmiyorum" işaretleriniz. Bunlardan, hangi hizmet alanlarıyla ilgilendiğinize dair bir puan ve son talebinizin şehri türetilir. Bu bilgi yalnızca akış sırasını belirlemek için kullanılır, üçüncü kişilerle paylaşılmaz ve reklam amacıyla kullanılmaz. Son 30 günün işlemleri dikkate alınır. Kişiselleştirmeyi Ayarlar > Gizlilik > Kişiselleştirilmiş akış bölümünden kapatabilirsiniz; kapattığınızda türetilen ilgi kaydı silinir ve herkesle aynı sırayı görürsünüz. Hesabınızı sildiğinizde bu kayıtlar da silinir.

Metin `legal_texts.dart` ve sunucudaki politika dosyasına eklenince sürüm numarası artar ve kullanıcılardan yeniden onay istenir; bu yüzden hukuki onaydan sonra ayrı bir değişiklik olarak yapılmalı.

## 5. İzleme süresi (`includes/feed-watch.php`)

Uygulama, tam ekran oynatıcıda bir gönderinin ekranda gerçekten göründüğü süreyi toplar (uygulama arka plandayken saymaz) ve gönderiden çıkılınca, uygulama gizlenince ve oynatıcı kapanınca bildirir: `talent_feed.php` `action=record_watch` `{talentPostId, watchedMs}`.

- 1 saniyeden kısa süre izleme sayılmaz; 10 dakikadan fazlası 10 dakika kabul edilir.
- İzleyici başına gönderi başına günde tek satır; en uzun süre geçerli (`talent_post_watches`). Tekrar bildirim iki kez sayılmaz.
- "Sonuna kadar izlendi" kararını sunucu verir: videonun kayıtlı süresinin %90'ı. Fotoğraf gönderisi ve süresi bilinmeyen videoda 5 saniye.
- Ustanın kendi gönderisi ve gizli gönderi sayılmaz. Misafir oturum başına sayılır.

Etkisi:
- **Kalite puanı:** bitirme oranı (10 izlemelik %30 ön kabule çekilir) puanı en çok yaklaşık ±%20 oynatır. Teklif isteği hâlâ daha ağır basar.
- **Kişisel ilgi:** sonuna kadar izlenen gönderi, kategorisine 0,6 ağırlık ekler (izlemenin 0,2'sine ek).

Migration: `2026_12_30_feed_watch.sql`. Uygulanmadan önce gelen bildirimler kabul edilir ama saklanmaz; puan ve ilgi hesabı bu veriyi yok sayar.

## 6. Ölçüm (`includes/feed-stats.php`, admin "Akış & Algoritma")

Admin panelinde **Genel > Akış & Algoritma** (yetki: `dashboard.view`). API: `api/admin/feed_stats.php?action=overview`. Yalnız toplamlar döner; izleyici tanımlanamaz.

- **Durum:** bayraklar açık mı, kaç gönderi puanlandı, son puanlama zamanı, ilgi kaydı olan izleyici sayısı, kişiselleştirmeyi kapatanların sayısı.
- **Günlük sonuçlar (son 14 gün, UTC):** izlenme, bitirme oranı, profil ziyareti, teklif isteği (bir videodan veya ustaya doğrudan açılanlar), beğeni, kaydetme, yorum, takip, "İlgilenmiyorum"; ayrıca 1.000 izlenme başına profil ziyareti ve teklif isteği. O gün izlenme yoksa oran boş gösterilir, sıfır değil.
- **En üstteki gönderiler:** puan sırasıyla ilk 10 ve arkasındaki sayılar.

Profil ziyareti: bir usta profilini başkası açtığında günlük sayaç bir artar (`feed_daily_counters`, migration `2026_12_31_feed_daily_counters.sql`). Usta kendi profilini açınca sayılmaz. Misafirler ve botlar da sayılır; tekilleştirme yoktur.

Bir sıralama değişikliğini değerlendirirken bakılacak sayı: **1.000 izlenme başına teklif isteği**. Bayrağı açmadan önceki ve sonraki günleri karşılaştırın; az veride günlük dalgalanma büyüktür, tek güne bakarak karar vermeyin.

## 7. Keşfet sıralaması

`USTANOMI_FEED_RANK=1` iken `api/search_marketplace.php` de kalite puanını kullanır: varsayılan "Trend" sırası `rank_score` ile başlar, diğer sıralamalarda (fiyat, en hızlı, puan, en çok iş alan, en çok beğenilen) yalnız eşitlik bozucu olur. "En yeni" değişmez. Kullanıcının seçtiği ölçüt hiçbir zaman ezilmez; Keşfet'te kişiselleştirme yoktur. Keşfet isteği puanları yenilemez (akış isteği veya cron yeniler).
