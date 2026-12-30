# Sosyal Özellikler — Hukuki Risk Azaltılmış Entegrasyon Planı

> Durum: taslak (2026-12-04). Hukuki danışmanlık değildir; yayın öncesi KVKK/fikri mülkiyet avukatı onayı gerekir.
> Kaynak: büyük bir sosyal platformun yardım merkezindeki özellik kategorileri (Özellikler, Giriş/Güvenlik, Hesap, Güvenlik, Gizlilik/Bildirme, Koşullar, kısa metin ve mesaj ürünleri, üretici araçları, yapay zekâ, reklamlar). Yalnız **fikir/işlev** esas alınır.

## 1. Alınmayacaklar (her özellikte geçerli)
- Marka, logo, ürün adı ve özel terimler (başka platformun kısa video, kısa metin, mesaj, düzenleme, yapay zekâ ürün adları). Bizde genel Türkçe adlar: Akış, Hikâye, Mesaj, Not.
- Yardım merkezi/koşul metinleri, ikonlar, animasyonlar, birebir ekran düzeni (trade dress). Metin ve görsel özgün yazılır.
- Telifli müzik/efekt kataloğu. Ses yalnız kullanıcının kendi kaydı.
- Başka platformdan içerik/veri kazıma (scraping), onların API'si ile entegrasyon.

## 2. Ortak hukuk katmanı (özellikten önce hazır olmalı)
| # | İş | Dayanak | Not |
|---|---|---|---|
| H1 | Bildir-kaldır akışı + admin kuyruğu + kayıt | 5651 | Mevcut raporla/admin kuyruğu genişletilir |
| H2 | Yorum/mesaj filtresi (küfür, nefret, dolandırıcılık) | Mağaza UGC kuralları | Sunucu tarafı; istemciye güvenilmez |
| H3 | Yaş kapıları (13/18), 18 altı kısıtları | KVKK, mağaza kuralları | 18 altı: canlı, hediye, ödeme, çekim, DM'e yabancı kapalı |
| H4 | Aydınlatma + ayrı açık rıza (konum, kamera, rehber, reklam) | KVKK m.5-6, m.10 | Zaman damgalı kayıt; varsayılan kapalı |
| H5 | VERBİS, saklama/imha politikası, yurt dışı aktarım | KVKK m.9, VERBİS | Üçüncü taraf SDK'lar listelenir |
| H6 | Sponsorlu/ticari içerik etiketi | Ticari Reklam Yönetmeliği | Her zaman görünür etiket |
| H7 | İYS: pazarlama izni ayrı, işaretsiz kutu | 6563 / İYS | OTP'ye eklenmez |
| H8 | Hesap silme (uygulama içi) + veri indirme | KVKK m.11, mağaza | Silme var; indirme eklenir |

## 3. Özellik planı (öncelik sırasıyla)
Durum: ✅ var · 🟡 kısmen · ⬜ yok.

| Sıra | Özellik | Durum | Yapılacak | Hukuk önkoşulu |
|---|---|---|---|---|
| 1 | Moderasyon altyapısı (bildir, engelle, filtre, kuyruk) | 🟡 | H1+H2 tamamla, istemcide tek tip akış | — |
| 2 | Yaş kapıları ve gençlik koruması | 🟡 | Doğum yılı/yaş beyanı, 18 altı kısıtları | H3 |
| 3 | Sponsorlu içerik + iş birliği (iki tarafın onayı, "iş birliği" etiketi) | ⬜ | Sunucu: onay durumu; istemci: etiket | H6 |
| 4 | Doğrulanmış usta rozeti ("Onaylı usta") | 🟡 | Rozeti yalnız KYC onayına bağla; yanıltıcı kullanım yok | Admin kararı (`kyc.php`) |
| 5 | Akış, hikâye, mesaj, profil, takip/beğeni/yorum | ✅ | Yalnız H1-H4 uyumu denetlenir | H1-H4 |
| 6 | Hesap güvenliği (oturum listesi, cihaz çıkışı, veri indirme) | 🟡 | Oturum listesi + veri dışa aktarma | H8 |
| 7 | Kısa not/duyuru ("Not") | ⬜ | Metin gönderi tipi, aynı moderasyon | H1-H2 |
| 8 | Üretici içgörüleri (yalnız kendi hesabı) | ⬜ | İzlenme/etkileşim özeti | Kişisel veri yok → düşük risk |
| 9 | Mağaza/ürün vitrini (pazar yeri) | 🟡 | Satıcı kimliği, ön bilgilendirme, cayma | Mesafeli sözleşme, aracı hizmet sağlayıcı |
| 10 | Düzenleme araçları (kırpma, kapak, filtre) | 🟡 | Yalnız MIT/BSD kütüphane; `OPEN_SOURCE_RADAR.md` | Lisans kontrolü |
| 11 | Yapay zekâ yardımcı (içerik önerisi/özet) | ⬜ | Üretilen içerik etiketi; açık rıza olmadan eğitime veri yok | KVKK m.9 |
| 12 | Hediye/abonelik/jeton | 🟡 iskelet | Yalnız Play Billing/IAP; varsayılan kapalı bayrak; 18+ | Mağaza kuralları, hukuk görüşü |
| 13 | Canlı yayın | ⬜ | Canlı moderasyon, kayıt saklama, 18+ | H1-H3 + ayrı hukuk görüşü |

Not: 12 ve 13 en riskli kalemlerdir; para akışı veya canlı yayın açılmadan önce yazılı hukuk görüşü alınır (CLAUDE.md onay kapıları: ödeme/mağaza gönderimi).

## 4. Çalışma kuralı
- Sırayla ilerlenir; bir özellik, hukuk önkoşulu bitmeden "tamam" sayılmaz.
- Her özellik: özgün ad + özgün metin + testli moderasyon yolu + KVKK rızası.
- Yeni bağımlılık yalnız MIT/Apache-2.0/BSD, ilgili özellik yapılırken.

## 5. Açık sorular (Sami Bey)
1. Hukuk danışmanı (KVKK/fikri mülkiyet) kim? H4-H5 ve 12-13 ondan geçmeden başlamayacak.
2. Hedef kullanıcı yaşı: 13+ mı, yalnız 18+ mı? (H3'ü belirler.)
3. Canlı yayın ve jeton ilk sürümde gerekli mi, yoksa ertelenebilir mi?
