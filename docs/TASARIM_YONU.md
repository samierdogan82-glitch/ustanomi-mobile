# TASARIM_YONU — araştırma ve yön (taslak)

Durum: **Yön seçildi — B "Usta sıcaklığı"** (Sami Bey, 2026-12-05; önce C denmiş, aynı gün B maketi gösterilerek değiştirildi). Faz 2 bu yönün §4 değerleriyle ilerler.
Kaynak: `ui-ux-pro-max` yerel verisi (2026-08-13 doğrulamalı), `origin/master` @ `59c747f`. Web araması yapılmadı — yerel veri yetti.

## 1. Yerel veriden çıkanlar

Ustanomi tek bir ürün tipine oturmuyor; veri üç ayrı profilde eşleşti:

| Katman | Verideki profil | Önerilen stil | Palet mantığı | Bize uygunluğu |
|---|---|---|---|---|
| Pazaryeri / usta | Home Services (Plumber/Electrician), Booking & Appointment, Marketplace (P2P) | Flat Design + Soft UI Evolution, mikro etkileşim | Güven mavisi `#1E40AF` + **yalnız CTA'da** turuncu `#EA580C`; "güven rengi + kategori rengi + başarı yeşili" | Yüksek — teklif, fiyat, onay ekranlarının dili |
| Kısa video / sosyal | Social Media App, Video Streaming/OTT | Dark Mode (OLED) + Motion-Driven | Koyu zemin + içerik renkleri + tek marka vurgusu | Yalnız akış, hikâye, kamera yüzeylerinde |
| Ödeme / escrow | Banking/Traditional Finance, Fintech | Sade, yüksek kontrast | Lacivert `#0F172A` + altın `#A16207`; ya da koyu + amber `#F59E0B` | Yüksek — havuz, makbuz, itiraz anları |

Sonuç: **iki yüzeyli tek sistem.** İçerik yüzeyleri (akış, hikâye, kamera) her temada koyu ve kenarsız; iş yüzeyleri (Keşfet, talep, teklif, iş, profil) açık+koyu, sakin, düz. İkisi aynı yazı, köşe, ikon ve vurgu rengini paylaşır.

Veriden alınan tasarım kuralları (pazaryeri profili):
- Vurgu rengi **yalnız birincil eylemde**; ekran başına tek birincil düğme.
- Güven kanıtı görünür olmalı: onay rozeti, puan + yorum sayısı, tamamlanan iş, şeffaf fiyat. "Sertifika/iletişim gizli" karşı-örnek olarak işaretli.
- Düşük sürtünmeli form: adım göstergesi, alanın altında hata, gönderimde yükleniyor → başarı.
- Flat: gölge yok ya da tek kademe; geçişler 150–200 ms; dolu, basit şekiller. Soft UI Evolution: ince, tek yönlü gölge, 200–300 ms.
- Karşı-örnekler: ağır cam/degrade, her şeyde doygun renk, yalnız renkle anlam, emoji ikon.

Reddedilen veri önerileri:
- "Video pink on dark" (`#EC4899` + mavi, siyah zemin) ve "Vibrant rose" paletleri — bilinen kısa video ürünlerinin kimliğine fazla yakın; "başka platformun ayırt edici rengi kopyalanmaz" kuralı.
- `--design-system` çıktısındaki **Inter + Playfair Display** eşleşmesi — editoryal/lüks içindir, yanlış eşleşme; kullanılmayacak.
- Mor pazaryeri paleti (`#7C3AED`) — usta/tadilat sektörüyle bağı yok.

## 2. Bugünkü paletin ölçümü (WCAG kontrast)

| Çift | Koyu | Açık | Not |
|---|---|---|---|
| Metin / zemin | 18,26 | 18,26 | iyi |
| Soluk metin / zemin · yüzey · yükseltilmiş | 7,45 · 6,76 · 5,85 | 5,88 · — · 5,47 | iyi |
| Amber düğme (koyu metin / amber) | 8,90 | 8,90 | iyi |
| Mavi `accentPrimary` / zemin | **3,70** | 4,94 | koyu temada metin olarak **yetersiz** |
| "Onaylı" mavi · mercan · yeşil / zemin | 5,20 · 5,20 · 7,53 | — · 5,09 · 5,24 | sınırda geçer |
| Kenar / zemin · yüzey | **1,39 · 1,26** | **1,28 · 1,34** | kart ve giriş kenarları fiilen görünmez (3:1 altı) |

Çıkarım: sorun kontrasttan çok **rol karmaşası** (amber birincil ama `accentPrimary` mavi; 5 vurgu rengi yarışıyor) ve **görünmez kenarlar**. Yeni palette kenar ≥ 3:1 (etkileşimli) ya da yüzey farkı + gölgeyle ayrım.

## 3. Platform kuralları — bu uygulamayı bağlayan 15 satır

Kaynak: iOS HIG ve Material 3'ün yerleşik kuralları ile skill verisindeki HIG/MD atıfları; bu oturumda web'den yeniden doğrulanmadı.

1. **Dokunma alanı:** en az 48×48 dp (iOS 44 pt'yi de kapsar); görsel küçükse isabet alanı büyütülür; hedefler arası ≥ 8 dp.
2. **Güvenli alan:** çentik, Dynamic Island, ana ekran çubuğu altına dokunulabilir öğe konmaz; alt menü ve sabit eylem çubuğu alt güvenli alanı kendi iç boşluğuna ekler.
3. **Kaydırılan içerik** sabit üst/alt çubukların altında kalmaz; liste sonuna çubuk yüksekliği kadar boşluk.
4. **Alt menü:** 3–5 üst düzey hedef, ikon + etiket birlikte, seçili durum renk **ve** biçimle; etiketler yazı ölçeğine uyar.
5. **Geri:** itilen her sayfada sol üstte geri oku; iOS kenardan kaydırma ve Android öngörülü geri engellenmez; geri, kaydırma konumunu ve filtreyi korur.
6. **Tam ekran / modal:** kapat düğmesi her zaman görünür; alt pencere tutamaçla aşağı çekilerek kapanır; kaydedilmemiş değişiklikte onay.
7. **Ekran başına tek birincil eylem**; yıkıcı eylem kırmızı ve diğerlerinden ayrı; geri dönüşsüz para eylemi ayrı onay adımı.
8. **Yazı ölçeği:** sistem ölçeği desteklenir (en az 1,3 kırılmadan, 2,0 kullanılabilir); kritik metin 12 sp altına inmez, gövde 14–16 sp; kırpma yerine sarma.
9. **Yazı rolleri:** M3'ün beş rolü (display, headline, title, body, label) × 3 boy; ağırlık hiyerarşisi 400 gövde / 500–600 etiket / 600–700 başlık — 800–900 yalnız tek vitrin başlığında.
10. **Renk:** anlamsal belirteç (primary, on-primary, surface, on-surface, outline, error); bileşende ham renk yok; anlam yalnız renkle verilmez (ikon/metin eşlik eder).
11. **Kontrast:** normal metin ≥ 4,5:1, büyük metin ve anlamlı ikon/kenar ≥ 3:1; açık ve koyu ayrı ayrı ölçülür.
12. **Koyu tema:** saf siyah yerine koyu yüzey kademeleri; yükseklik gölgeyle değil daha açık yüzeyle; vurgu renkleri koyuda bir ton açılır/doygunluğu düşer. (İçerik yüzeyleri saf siyah olabilir.)
13. **Hareket:** ortak süre/eğri belirteçleri; giriş yavaşlayarak, çıkış hızlanarak ve girişin ~%60–70'i sürede; yalnız `transform`/`opacity`; "hareketi azalt" açıkken animasyon kapanır ya da kısalır.
14. **Geri bildirim:** dokunuşa ≤ 100 ms görsel yanıt; > 1 sn beklemede iskelet; hata mesajı neden + çözüm + "Tekrar dene"; dokunsal geri bildirim yalnız onay ve önemli eylemde.
15. **Erişilebilirlik:** ikon düğmelerinde Türkçe `Semantics` etiketi, süs ikonları ağaçtan gizli, odak sırası görsel sırayla aynı, sayı/rozet değişimleri anlamlı cümleyle duyurulur.

## 4. Üç yön — tam tanım (Faz 1b)

Üçü de §1'deki iki yüzeyli sistemi ve §3'teki kuralları paylaşır. Renkler `context.colors` altında aynı anlamsal adlarla yaşar; yön değişse de ekran kodu değişmez.

**Karakter cümleleri**
- **A — "Güven mavisi":** İşini bilen, hesabı şeffaf bir usta bürosu; düz, net, mavi — turuncu yalnız "Teklif al"da.
- **B — "Usta sıcaklığı":** Atölye sıcaklığında, yuvarlak hatlı, amberi olgunlaştırılmış bir mahalle ustası; bugünkü kimliğin devamı.
- **C — "Gece vitrini":** İşi videonun anlattığı, koyu ve sinematik bir vitrin; tek altın vurgu, gerisi içerik.

### 4.1 Ortak belirteçler (üç yönde aynı)

| Konu | Değer |
|---|---|
| Boşluk ölçeği | 4 · 8 · 12 · 16 · 20 · 24 · 32 · 48 (4'ün katı; başka değer yok) |
| Dokunma alanı | en az 48×48; düğme yüksekliği 48 (küçük 40 + isabet alanı 48); hedef arası ≥ 8 |
| Medya yüzeyi (akış, hikâye, kamera) | zemin `#000000`, metin `#FFFFFF` (21,00), ikincil metin %72 beyaz (≈ 10,6); alt/üst okunurluk perdesi %0→%60 siyah degrade; üzerindeki tek dolu düğme yönün CTA rengi |
| Perde (modal arkası) | açıkta %40, koyuda %60 siyah |
| Devre dışı | %38 opaklık + `Semantics(enabled: false)` |
| Odak halkası | 2 px, "Birincil" rengi, 2 px boşlukla |
| Rakam | fiyat, puan, sayaç her yerde tabular (`tnum`) |
| Hareketi azalt | açıkken süreler 0–80 ms, kaydırma/ölçek animasyonu yok, yalnız opaklık |

### 4.2 Yazı tipi ve ölçek (boy / satır yüksekliği · ağırlık, sp)

| Rol | Nerede | A — Plus Jakarta Sans | B — Outfit (başlık) + Figtree (gövde) | C — Manrope |
|---|---|---|---|---|
| Display | tek vitrin başlığı (karşılama, kazanç) | 32/40 · 700 | 34/40 · 700 Outfit | 30/36 · 800 |
| Headline | sayfa başlığı | 24/32 · 700 | 26/32 · 600 Outfit | 22/28 · 700 |
| Title L | bölüm, kart başlığı | 20/28 · 600 | 20/26 · 600 Outfit | 18/24 · 700 |
| Title M | liste satırı başlığı | 16/24 · 600 | 17/24 · 600 Figtree | 15/22 · 600 |
| Body L | okuma metni, giriş alanı | 16/24 · 400 | 16/24 · 400 | 15/22 · 500 |
| Body M | ikincil metin | 14/20 · 400 | 14/20 · 400 | 13/18 · 500 |
| Label L | düğme, sekme | 14/20 · 600 | 15/20 · 600 | 14/20 · 700 |
| Label M | çip, rozet, alt menü | 12/16 · 600 | 12/16 · 600 | 12/16 · 600 |
| Caption | zaman, sayaç | 12/16 · 400 | 12/16 · 400 | 12/16 · 500 |
| Fiyat | teklif, makbuz | 20/28 · 700 tnum | 22/28 · 700 Outfit tnum | 20/24 · 800 tnum |

Bugünkü 23 farklı boy 9 role iner; en küçük boy 12. 800–900 ağırlık yalnız C'de Display ve Fiyat'ta.

### 4.3 Köşe, gölge, yoğunluk

| Konu | A | B | C |
|---|---|---|---|
| Köşe: küçük / orta / büyük | 6 / 10 / 14 | 12 / 16 / 24 | 6 / 10 / 14 |
| Çip ve rozet | 8 | hap (tam yuvarlak) | 6 |
| Alt pencere üst köşesi | 16 | 28 | 14 |
| Sayfa kenar boşluğu | 16 | 20 | 16 |
| Kart iç boşluğu | 16 | 20 | 12–16 |
| Bölüm arası | 24 | 32 | 24 |
| Gölge 0 (kart) | yok; 1 px süs kenarı | `0 1 2 /6%` + `0 4 12 /6%` (koyuda yok, yüzey kademesi) | yok; yüzey kademesi |
| Gölge 1 (yüzen düğme, alt menü) | `0 2 8 /10%` | `0 8 24 /10%` | yok; 1 px süs kenarı |
| Gölge 2 (alt pencere, diyalog) | `0 8 24 /12%` | `0 16 40 /14%` | `0 12 32 /40%` |
| Gölge rengi | `#0F1B2D` | `#1F1A14` (sıcak) | `#000000` |

### 4.4 Bileşen görünümü

| Bileşen | A | B | C |
|---|---|---|---|
| Birincil düğme | Mavi dolgu, beyaz metin, köşe 10, yükseklik 48 | Amber dolgu, koyu metin, hap, yükseklik 52 | Koyuda altın dolgu + koyu metin; açıkta siyah dolgu + beyaz metin; köşe 10 |
| "Teklif al" (CTA) | **Turuncu** dolgu — uygulamadaki tek turuncu | Birincille aynı amber; ikon + kalın etiket | Birincille aynı; medya üstünde altın |
| İkincil düğme | 1,5 px etkileşimli kenar, mavi metin | Yükseltilmiş yüzey dolgusu (tonal), koyu metin | Yükseltilmiş yüzey dolgusu, metin rengi |
| Metin düğmesi | Mavi metin, altı çizgisiz | Koyu amber metin (`Birincil`) | Altın metin (koyu) / koyu altın (açık) |
| İkon düğmesi | 48 alan, 24 ikon, basılıyken yüzey tonu | 48 alan, yuvarlak tonal zemin | 48 alan, zeminsiz |
| Kart | Yüzey + 1 px süs kenarı, köşe 14, gölgesiz | Yüzey, kenarsız, köşe 24, gölge 0 | Yükseltilmiş yüzey, kenarsız, köşe 14; görsel karta sıfır |
| Liste satırı | 64–72 yükseklik, 1 px ayırıcı | 72, ayırıcısız, satır arası 8 | 64, ayırıcısız, sıkı |
| Giriş alanı | Yüzey + etkileşimli kenar; odakta 2 px mavi; etiket üstte | Yükseltilmiş yüzey dolgu, kenarsız; odakta 2 px amber | Yükseltilmiş yüzey dolgu; odakta 1,5 px altın |
| Çip (seçili) | Mavi %12 zemin + mavi metin + onay ikonu | Amber dolgu + koyu metin | Metin rengi dolgu + zemin rengi metin (ters) |
| Durum rozeti | Ton zemin (%12) + renkli metin + ikon | Aynı, hap | Yalnız renkli nokta + metin |
| Güven bloğu (onaylı · puan · iş) | Tek satır, mavi onay rozeti başta | Üç küçük tonal kutucuk | Tek satır, altın yıldız |
| Fiyat | Metin rengi, 700 tnum; "başlayan" soluk | Metin rengi, Outfit 700 | Altın, 800 |
| Alt menü | Düz yüzey, üstte 1 px kenar, etiketli 4 sekme + ortada mavi "+" | Yüzen hap çubuk, gölge 1, amber "+" | Siyah, kenarsız; seçili sekme beyaz, "+" altın çerçeve |
| Boş durum | Çizgisel ikon + başlık + tek eylem | Yumuşak iki renkli çizim + başlık + tek eylem | Büyük başlık + tek eylem, görselsiz |

### 4.5 İkon ve hareket

| Konu | A | B | C |
|---|---|---|---|
| İkon ailesi | Yerleşik Material **outlined**; seçili sekmede dolu | Yerleşik Material **rounded**; seçili sekmede dolu | Yerleşik Material **outlined**; seçili durumda dolu |
| İkon boyu | 24 (liste 20) | 24 (liste 22) | 22 (liste 20) |
| Hareket ilkesi | "Hızlı ve görünmez": yalnız opaklık + 8 px kayma; yay yok | "Yumuşak ve canlı": basınca 0,97 ölçek, hafif yay, listede 40 ms kademeli giriş | "İçerik taşır": kapaktan videoya paylaşılan öğe geçişi; formda yalnız opaklık |
| Süreler (hızlı / temel / yavaş) | 120 / 200 / 280 ms | 150 / 240 / 360 ms | 100 / 220 / 400 ms |
| Eğri | giriş `easeOutCubic`, çıkış `easeInCubic` | giriş `easeOutBack` (hafif), çıkış `easeInCubic` | giriş `easeOutQuart`, çıkış `easeIn` |
| Dokunsal | yalnız ödeme onayı ve hata | onay, beğeni, sekme değişimi (hafif) | beğeni ve ödeme onayı |

Mevcut `motion.dart` (`fast 150 / base 260 / slow 420`, `Pressable`, `ShimmerBox`, `SkeletonList`) korunur; seçilen yönün süreleri yalnız sabitleri günceller.

### 4.6 Paletler ve kontrast

Tüm değerler `C:\Projeler\.tmp\tasarim\kontrast.py` ile hesaplandı; metin çiftlerinin tamamı ≥ 4,5, etkileşimli kenarların tamamı ≥ 3,0. "Kenar (süs)" yalnız ayırıcıdır (≈ 1,3–1,4); anlam taşımaz, etkileşimli öğede kullanılmaz.

#### A — belirteçler

| Belirteç | Açık | Koyu |
|---|---|---|
| Zemin | `#F6F8FB` | `#0B1220` |
| Yüzey | `#FFFFFF` | `#121B2E` |
| Yükseltilmiş yüzey | `#EDF1F7` | `#1B2740` |
| Metin | `#0F1B2D` | `#F1F5F9` |
| Soluk metin | `#51607A` | `#9AA7BD` |
| Kenar (süs) | `#D5DCE8` | `#263450` |
| Kenar (etkileşimli) | `#7C8AA3` | `#6B7A99` |
| Birincil | `#1D4ED8` | `#7AB2FF` |
| Birincil üstü | `#FFFFFF` | `#0B1220` |
| Ana eylem (CTA) | `#C2410C` | `#FB923C` |
| CTA üstü | `#FFFFFF` | `#1A0F05` |
| Başarı / güven | `#047857` | `#34D399` |
| Uyarı | `#92400E` | `#FBBF24` |
| Hata / yıkıcı | `#B91C1C` | `#F87171` |
| Bilgi / onaylı | `#1D4ED8` | `#7AB2FF` |

#### A — kontrast (WCAG; metin ≥ 4,5 · etkileşimli kenar/dolgu ≥ 3,0)

| Çift | Açık: zemin · yüzey · yükseltilmiş | Koyu: zemin · yüzey · yükseltilmiş |
|---|---|---|
| Metin | 16,25 · 17,28 · 15,25 | 17,09 · 15,69 · 13,59 |
| Soluk metin | 5,97 · 6,36 · 5,61 | 7,70 · 7,07 · 6,12 |
| Birincil (metin olarak) | 6,30 · 6,70 · 5,91 | 8,59 · 7,89 · 6,83 |
| Başarı | 5,15 · 5,48 · 4,84 | 9,74 · 8,94 · 7,74 |
| Uyarı | 6,66 · 7,09 · 6,25 | 11,22 · 10,29 · 8,92 |
| Hata | 6,08 · 6,47 · 5,71 | 6,77 · 6,21 · 5,38 |
| Bilgi / onaylı | 6,30 · 6,70 · 5,91 | 8,59 · 7,89 · 6,83 |
| Kenar (etkileşimli) | 3,28 · 3,49 · 3,08 | 4,34 · 3,98 · 3,45 |
| CTA dolgusu | 4,87 · 5,18 · 4,57 | 8,27 · 7,59 · 6,58 |
| Birincil üstü / birincil | 6,70 | 8,59 |
| CTA üstü / CTA | 5,18 | 8,33 |
| Beyaz / siyah medya zemini · %72 beyaz / siyah | 21,00 · 10,59 | aynı |

#### B — belirteçler

| Belirteç | Açık | Koyu |
|---|---|---|
| Zemin | `#FAF7F2` | `#15120E` |
| Yüzey | `#FFFFFF` | `#1F1B16` |
| Yükseltilmiş yüzey | `#F1ECE3` | `#2A251E` |
| Metin | `#1F1A14` | `#F7F2EA` |
| Soluk metin | `#655C51` | `#B3A898` |
| Kenar (süs) | `#E2D9CB` | `#3A3329` |
| Kenar (etkileşimli) | `#8F8372` | `#8A7E6D` |
| Birincil | `#9A4A06` | `#F9B84A` |
| Birincil üstü | `#FFFFFF` | `#1F1A14` |
| Ana eylem (CTA) | `#D17306` | `#F9A826` |
| CTA üstü | `#1F1A14` | `#1F1A14` |
| Başarı / güven | `#2F6B4F` | `#6FCF9F` |
| Uyarı | `#7A4A00` | `#F5C97A` |
| Hata / yıkıcı | `#B42318` | `#FF9A8A` |
| Bilgi / onaylı | `#1D4E89` | `#8FBEF5` |

#### B — kontrast (WCAG; metin ≥ 4,5 · etkileşimli kenar/dolgu ≥ 3,0)

| Çift | Açık: zemin · yüzey · yükseltilmiş | Koyu: zemin · yüzey · yükseltilmiş |
|---|---|---|
| Metin | 16,16 · 17,27 · 14,68 | 16,75 · 15,36 · 13,64 |
| Soluk metin | 6,14 · 6,56 · 5,57 | 7,98 · 7,31 · 6,49 |
| Birincil (metin olarak) | 5,86 · 6,26 · 5,32 | 10,65 · 9,77 · 8,67 |
| Başarı | 5,89 · 6,29 · 5,35 | 9,87 · 9,05 · 8,03 |
| Uyarı | 7,00 · 7,48 · 6,36 | 12,02 · 11,02 · 9,78 |
| Hata | 6,15 · 6,57 · 5,59 | 9,11 · 8,35 · 7,41 |
| Bilgi / onaylı | 7,85 · 8,39 · 7,13 | 9,65 · 8,85 · 7,85 |
| Kenar (etkileşimli) | 3,47 · 3,71 · 3,15 | 4,70 · 4,31 · 3,83 |
| CTA dolgusu | 3,19 · 3,41 · 2,89 | 9,47 · 8,69 · 7,71 |
| Birincil üstü / birincil | 6,26 | 9,85 |
| CTA üstü / CTA | 5,07 | 8,76 |
| Beyaz / siyah medya zemini · %72 beyaz / siyah | 21,00 · 10,59 | aynı |

#### C — belirteçler

| Belirteç | Koyu | Açık |
|---|---|---|
| Zemin | `#07090D` | `#F7F7F5` |
| Yüzey | `#10141B` | `#FFFFFF` |
| Yükseltilmiş yüzey | `#1A202A` | `#ECEDEA` |
| Metin | `#F4F6F8` | `#0C0F14` |
| Soluk metin | `#9BA5B4` | `#555E6B` |
| Kenar (süs) | `#232B38` | `#DADCD8` |
| Kenar (etkileşimli) | `#6E7A8C` | `#7F8794` |
| Birincil | `#E8B04A` | `#7A4F00` |
| Birincil üstü | `#14100A` | `#FFFFFF` |
| Ana eylem (CTA) | `#E8B04A` | `#0C0F14` |
| CTA üstü | `#14100A` | `#FFFFFF` |
| Başarı / güven | `#4ADE80` | `#166534` |
| Uyarı | `#F5C97A` | `#7A4F00` |
| Hata / yıkıcı | `#F87171` | `#B91C1C` |
| Bilgi / onaylı | `#7DB3FF` | `#1D4ED8` |

#### C — kontrast (WCAG; metin ≥ 4,5 · etkileşimli kenar/dolgu ≥ 3,0)

| Çift | Koyu: zemin · yüzey · yükseltilmiş | Açık: zemin · yüzey · yükseltilmiş |
|---|---|---|
| Metin | 18,39 · 17,03 · 15,10 | 17,89 · 19,19 · 16,33 |
| Soluk metin | 8,00 · 7,41 · 6,57 | 6,12 · 6,56 · 5,58 |
| Birincil (metin olarak) | 10,19 · 9,44 · 8,36 | 6,65 · 7,13 · 6,07 |
| Başarı | 11,43 · 10,59 · 9,39 | 6,65 · 7,13 · 6,07 |
| Uyarı | 12,83 · 11,88 · 10,53 | 6,65 · 7,13 · 6,07 |
| Hata | 7,20 · 6,67 · 5,91 | 6,03 · 6,47 · 5,51 |
| Bilgi / onaylı | 9,26 · 8,58 · 7,60 | 6,25 · 6,70 · 5,70 |
| Kenar (etkileşimli) | 4,58 · 4,24 · 3,76 | 3,38 · 3,62 · 3,08 |
| CTA dolgusu | 10,19 · 9,44 · 8,36 | 17,89 · 19,19 · 16,33 |
| Birincil üstü / birincil | 9,69 | 7,13 |
| CTA üstü / CTA | 9,69 | 19,19 |
| Beyaz / siyah medya zemini · %72 beyaz / siyah | 21,00 · 10,59 | aynı |

**Paletlerle ilgili açık notlar**
- **A:** "Bilgi/onaylı" birincille aynı mavi — onay rozeti markanın rengiyle bütünleşir; ayrı bir "onaylı mavisi" kalmaz.
- **B:** Açık temada amber dolgu (`#D17306`) beyaz yüzeyde 3,41 ama yükseltilmiş yüzeyde 2,89 — kural: **CTA düğmesi yükseltilmiş yüzeyin üstüne konmaz** (zemin ya da yüzey üstünde durur). Amber metin olarak kullanılmaz; bağlantı/metin için koyu ton `#9A4A06` (Birincil). "Uyarı" amberle karışmasın diye her zaman ikon + ton zeminle verilir.
- **C:** Açık temada altın dolgu yok (kontrast tutmuyor); birincil düğme siyah, altın yalnız metin/ikon vurgusu (`#7A4F00`). Yani C'nin açık teması koyudan belirgin biçimde farklı görünür.
- Üç yönde de bugünkü amber→mercan degrade ve ayrı "mercan" vurgu kalkar; hata rengi yalnız hata/yıkıcı eylemdedir.

### 4.7 Yönlerin bugünkü kusurlara etkisi

| Kök neden (defter) | A | B | C |
|---|---|---|---|
| 5 vurgu rengi yarışıyor | En güçlü çözüm: 1 marka + 1 CTA | Amber tek marka; CTA ayrışmaz | Tek altın; en sade |
| Görünmez kenarlar | Etkileşimli kenar 3,1–4,3 | Kenar yerine gölge + dolgu | Kenar yerine yüzey kademesi |
| Açık tema yarım | Açık öncelikli tasarlanır | Açık öncelikli tasarlanır | Açık tema ikincil kalır |
| Her şey kalın | 400/600/700 | 400/600/700 | 500/600/700/800 (en kalın) |
| Güven sinyali dağınık | En net (mavi = güven) | Sıcak ama güven rengi ayrı (yeşil) | Güven içerikle verilir; form ekranlarında zayıf |
| Geçiş maliyeti (bugünkü koddan) | Orta: amber → mavi, koyu → açık varsayılan | **En düşük:** amber ve hap düğmeler kalır | Düşük-orta: koyu kalır, amber → altın |

## 5. Yazı tipi adayları

Hepsi SIL OFL 1.1, Google Fonts'ta etkin, `latin-ext` alt kümesi var (ğ, ş, ı, İ, ö, ü, ç). Kaynak: yerel `google-fonts.csv` + `google-font-licenses.json`.

| Aile | Değişken eksen | Karakter | Not |
|---|---|---|---|
| Plus Jakarta Sans | wght 200–800 | Dostça, modern, geniş | Tek aile yeter; rakamları belirgin |
| Figtree | wght 300–900 | Sade, yuvarlak hatlı | Gövdede çok okunaklı |
| Outfit | wght 100–900 | Geometrik, iddialı başlık | Yalnız başlıkta; gövdede yorar |
| Manrope | wght 200–800 | Teknik-zarif, sıkı | Koyu temada iyi durur; tabular rakam var |
| Inter | wght 100–900, opsz | Nötr, güvenli | Yedek; karakteri en az olan |
| Lexend + Source Sans 3 | wght | Erişilebilirlik odaklı | Verideki "Corporate Trust" eşleşmesi; B planı |

Maketlerde doğrulanacak: noktalı İ / noktasız ı, `₺` simgesi, tabular rakam (`tnum`), 12 sp'de okunurluk.

## 6. Yeni bağımlılık gerekir mi?

- **Yazı tipi:** paket gerekmez. Değişken TTF dosyası `flutter_app/assets/fonts/` altına gömülür (aile başına ~100–300 KB), `OFL.txt` depoya eklenir ve `LicenseRegistry` ile lisans sayfasında görünür. `google_fonts` paketi **önerilmez** (çalışma anında ağdan indirir).
- **İkon:** paket gerekmez. Flutter'ın yerleşik Material ikonlarından **tek varyant** seçilip (outlined ya da rounded) tüm uygulamada kullanılır. Phosphor (`phosphor_flutter`, MIT) daha karakterli ama yeni bağımlılık + 383 kullanımın değişmesi demek; yalnız Sami Bey isterse.
- **Golden test:** yerleşik `flutter_test` yeter; yeni paket yok.

## 7. Maketler (Faz 1c)

| Yön | Maket | Önizleme (varsayılan tema) |
|---|---|---|
| A — Güven mavisi | [`tasarim/yon-a.html`](tasarim/yon-a.html) | [`tasarim/yon-a.png`](tasarim/yon-a.png) (açık) |
| B — Usta sıcaklığı | [`tasarim/yon-b.html`](tasarim/yon-b.html) | [`tasarim/yon-b.png`](tasarim/yon-b.png) (açık) |
| C — Gece vitrini | [`tasarim/yon-c.html`](tasarim/yon-c.html) | [`tasarim/yon-c.png`](tasarim/yon-c.png) (koyu) |

Her dosyada aynı 4 ekran (akış · Keşfet · usta profili · talep ve teklifler), 390×844 çerçevede; sağ üstteki **Açık / Koyu** düğmesi temayı değiştirir (`?tema=acik` / `?tema=koyu` ile de açılır).

Nasıl okunmalı:
- **Akış** üç yönde de koyu medya yüzeyidir; fark düğme biçimi, alt menü ve yazıdadır.
- **Keşfet** yönlerin en çok ayrıştığı ekran: A yatay liste satırı, B büyük kapaklı kart, C iki sütunlu video ızgarası. Üçünde de bugünkü 5 kontrol sırası korunmuş ama sıkılaştırılmıştır (bölge başlığa, filtre çip sırasına taşındı); 3 sekme (Uzmanlar / Kategoriler / Hızlı erişim) yerinde.
- **Usta profili**: güven bloğu (puan · tamamlanan iş · kimlik) öne alındı, "Teklif al" altta sabit tek birincil eylem.
- **Talep ve teklifler**: talep özeti + 4 adımlı aşama çubuğu + "Güvenli havuz" güvencesi + teklif kartları; ekranda tek dolu düğme "Kabul et ve öde".

Doğrulananlar (Chrome, 6 kombinasyon = 3 yön × 2 tema): yazı tipleri ve ikonlar yüklendi; çerçeve dışına taşan ya da kırpılan metin yok; Türkçe karakterler (İ, ı, ş, ğ) ve `₺` görüntüleniyor. Önizlemelerden 4 tanesi gözle incelendi (A açık, B açık, C koyu tam; C açık, A koyu, B koyu birer-ikişer ekran).

Doğrulanmayanlar: yazı ölçeği 1,3; 320 px genişlik; `₺` glifinin yazı tipinin kendisinden mi yedekten mi geldiği; gerçek cihaz. Bunlar Faz 2'de Flutter'da ölçülecek. Maketler yer tutucu çizim ve örnek kişi/fiyat içerir; yazı tipleri ve ikonlar Google Fonts'tan yüklenir (çevrimdışı açılırsa sistem yazı tipine düşer, ikonlar gizlenir).

Üretici betikler depo dışında: `C:/Projeler/.tmp/tasarim/maket.py` (HTML), `kontrast.py` (renkler + kontrast), `cek.cjs` (denetim + ekran görüntüsü).

## 8. Öneri

**B — "Usta sıcaklığı"**: markanın bugünkü amber kimliğini (ikon, açılış ekranı, tanıdık düğmeler) koruyup açık temayı birinci sınıf yaptığı, form ve ödeme ekranlarında en sıcak ve okunaklı sonucu en düşük geçiş maliyetiyle verdiği için.

Gerekçe, dürüst karşılaştırmayla:
- **A** güveni en net anlatan yön ve "tek turuncu = Teklif al" kuralı çok güçlü; ama marka rengini maviye çevirmek uygulama ikonu, açılış ekranı ve mağaza görsellerini de değiştirmeyi gerektirir ve görünüm rakip pazaryerlerine yaklaşır.
- **C** akış ve Keşfet'te en etkileyici olan; ama açık teması ikinci sınıf kalıyor, talep formu / teklif / ödeme gibi iş ekranları koyu zeminde yorucu ve sistem "güven"i renkle değil yalnız içerikle taşıyor.
- **B**'nin zayıf yanı: birincil düğme ile "Teklif al" aynı renk (A'daki ayrım yok) ve amber dolgu yükseltilmiş yüzeyde 2,89:1 — düğme yalnız zemin/yüzey üstüne konur kuralıyla yönetilir.

Karma seçenek de mümkün: **B + C'nin Keşfet video ızgarası** (B'nin renk/yazı/köşe sistemi, Keşfet'te iki sütunlu kapak ızgarası). Yön harfiyle birlikte söylenmesi yeter.

## 9. Sami Bey'den beklenen kararlar
- [x] **Yön:** **B** (2026-12-05)
- [ ] **Yazı tipi:** seçilen yönün ailesi depoya gömülsün mü (OFL; yeni paket yok, aile başına ~100–300 KB)
- [ ] **İkon:** yerleşik Material tek varyant (önerilen; yeni paket yok) mi, Phosphor paketi (MIT, yeni bağımlılık) mi
- [ ] **Varsayılan tema:** açık mı koyu mu (bugün koyu; B açık öncelikli)
- [ ] `features/home/` yetim kodu: sil / geri bağla / dokunma
- [ ] Bu belgeler ve maketler hangi dalda commit edilsin (çalışma ağacı master'ın 187 commit gerisinde)
