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

Açma: migration `2026_12_28_feed_affinity.sql`, sonra `USTANOMI_FEED_RANK=1` ile birlikte `USTANOMI_FEED_PERSONAL=1`. Bu adımda yalnız veri ve hesap var; akışa bağlanması sıradaki adımda.

## Sıradaki adımlar

Akışın kurulması (aday havuzu, kişisel yeniden sıralama, çeşitlilik, keşif payı), "İlgilenmiyorum" ve kişiselleştirme ayarı, izleme süresi ve ölçüm.
