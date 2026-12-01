# Referans arayüz analizi → Ustanomi'ye aktarım

Kaynak: `tiktok-instagram-arayuz-analizi.pdf` (1 Aralık 2026, 31 ekran / 355 öğe) ve
paylaşılan 5 Instagram bağlantısı. Başka platformun adı, logosu veya özel terimi
uygulamada kullanılmaz (CLAUDE.md §4); buradan yalnız **kalıplar** alınır.

Durum işaretleri: ✅ yapıldı · 🔜 sırada (sunucu değişikliği gerekmez) · 🛠 sunucu işi gerekir ·
💳 ücretli servis / onay gerekir · ✖ alınmayacak.

## Paylaşılan bağlantılardan çıkan dersler
| Bağlantı | Öz | Bize karşılığı |
|---|---|---|
| webmorph_studio (otel sitesi) | "Sürükleyici" tek deneyim; görsel önce, metin sonra | Ana sayfa kartları görsel ağırlıklı, 4:5 medya, metin kısa ✅ |
| codescaptain (4 .md dosyası) | PRD / Design-System / Architecture / AGENTS dosyalarıyla tutarlı arayüz | `CLAUDE.md` (AGENTS), `.agents/design-system/MASTER.md` (tasarım), `docs/ROADMAP.md` (PRD) zaten var; mimari `CLAUDE.md` içinde ✅ |
| yasin.arsal (kat planından sanal tur) | Tadilatta önce/sonra görselleştirme | Fotoğraf gönderisi "önce / sonra" karuseli zaten var; 3B tur ücretli araç 💳 |
| skool_com (topluluk) | Topluluk + düzenli canlı yayın | Canlı yayın kararı bekliyor (aşağıda) 💳 |
| fss_films (kurgu) | Video kurgu aracı tanıtımı | Uygulama içi kurgu kapsam dışı ✖ |

## 1. Gezinme ve ana sayfa
| Kalıp | Durum | Not |
|---|---|---|
| Ana sayfa = gönderi akışı; videolar ayrı sekme (IG) | ✅ | `features/home/`: Akış · Videolar · Takip üst sekmeleri; ilk sekme artık "Ana Sayfa" |
| Hikâye şeridi ana sayfanın üstünde | ✅ | `StoriesBar` ana sayfaya taşındı (Keşfet'te de duruyor) |
| Üstte oluştur / bildirim girişleri | ✅ | Bildirim + mesaj rozetleri başlıkta; oluştur ortadaki + |
| Aynı sekmeye tekrar dokununca yenile | ✅ | Üst sekmeler ve alt sekme |
| Hızlı işlemler (rol bazlı) | ✅ | Müşteri: Talep oluştur / Usta bul / İşlerim · Usta: Açık talepler / İşlerim / Hikâye |

## 2. Gönderi ve etkileşim
| Kalıp | Durum | Not |
|---|---|---|
| Kart: başlık (avatar, ad, doğrulanmış, kategori · şehir, puan), medya, beğen/yorum/gönder + kaydet sağda, açıklama | ✅ | `PostCard` |
| Çift dokunuşla beğeni | ✅ | kart ve tam ekran |
| Üç nokta menüsü: paylaş, kopyala, profile git, şikâyet | ✅ | kendi gönderide düzenle/sil |
| Yorum: beğen, sabitle, yanıtla | ✅ (vardı) | `comments_sheet.dart` |
| Yorumda hızlı emoji tepkileri | ✅ | yorum kutusunun üstünde 8 emoji; dokununca kutuya yazılır, gönder ayrı |
| Yorumda fotoğraf/GIF | 🛠 | yorum için medya alanı yok |
| Repost / yeniden paylaş | 🛠 | `talent_posts` için repost tablosu gerekir |
| Ortak gönderi (Collab) | 🛠 | çok yazarlı gönderi modeli yok |
| "Neden görüyorsun" / İlgilenmiyorum | 🛠 | öneri geri bildirimi uç noktası yok |
| Sabitlenmiş gönderi (profil) | 🛠 | `talent_posts.pinned_at` + API |
| Beğeni sayısını gizleme | 🔜 | ayar + kartta sayıyı gizle |

## 3. Keşfet, arama, gelen kutusu
| Kalıp | Durum | Not |
|---|---|---|
| Kategori şeridi (Tümü, Elektrik, Tesisat…) | ✅ (vardı) | Keşfet'te Filtre · Sırala · meslek kümesi çipleri · Şu an açık · Onaylı |
| Arama sonuç sekmeleri (Ustalar / Videolar / Etiketler) | 🛠 | `search_marketplace.php` yalnız usta döndürür |
| Gelen kutusu süzgeci | ✅ | Bildirimler: Tümü · Yorum & takip · Teklif & iş · Mesaj · Sistem (`NotificationFilter`) |
| Mesaj istekleri ayrı kuyruk | ✅ (vardı) | `/messages/requests` |
| Sesli mesaj, GIF, çıkartma | 🛠 / ✖ | ses için yükleme + MIME; çıkartma mağazası alınmayacak |
| Notlar, Yayın kanalı | ✖ | pazar yeri ürünü için gürültü |

## 4. Profil ve ayarlar
| Kalıp | Durum | Not |
|---|---|---|
| Profil sekmeleri: Gönderiler / Kaydedilenler / Beğenilenler / Taslaklar | ✅ (vardı) | |
| Öne çıkanlar halkaları | ✅ (vardı) | `highlights.dart` |
| Profili paylaş | ✅ (vardı) | QR için `qr_flutter` (BSD) radar kararı bekliyor 🔜 |
| Ayarlar gruplama | ✅ (vardı) | Hesap · Gizlilik · Aktivite · Destek · Giriş başlıkları |
| Hesap gizliliği (gizli hesap), Kısıtla, Gizli kelimeler | 🛠 | takip onayı ve yorum süzme sunucu işi |
| Verini indir (KVKK erişim hakkı) | 🛠 | `me.php export` + e-posta ile paket |
| Ekran süresi / genç denetimi | ✖ | 18+ ürün |

## 5. Oluşturma
| Kalıp | Durum | Not |
|---|---|---|
| Oluştur menüsü: Video / Fotoğraf / Hikâye / Talep | ✅ (vardı) | `create_sheet.dart` |
| Kamera: çevir, flaş, zamanlayıcı, hız | 🔜 kısmen | `recorder_screen.dart` çevir/flaş var; hız ve zamanlayıcı yok |
| Düzenleyici: kırp, metin, ses, altyazı, efekt | 🛠 / 💳 | kırpma istemci (ffmpeg_kit lisansı LGPL → yasak); ses kitaplığı telif ister |
| Gönderi ekranı: kapak seç, etiket, konum, gizlilik | 🔜 kısmen | kapak + açıklama var; konum = şehir alanı |
| Taslaklar | ✅ (vardı) | |
| Hikâye çıkartmaları: anket, soru, geri sayım, konum, bahset | 🛠 kısmen | `story_sticker.dart` temel; anket/soru sunucu yanıt tablosu ister |

## 6. Canlı yayın ve hediyeler (tt-live, ig-create → Canlı)
Bugün hediye kataloğu + seviye ekranı var (`/live/gifts`, Ayarlar → "Hediyeler ve seviyeler"); yayın, izleyici, sohbet, moderasyon ve ödeme yok.

**Hediyeler yalnız canlı yayında değil (✅ tasarlandı, cüzdan bekliyor):** bir paylaşım, arkasındaki iş kanıtlandıkça hediye alabilir (`includes/post_gifts.php`, `api/post_gift.php`, `features/gifts/post_gifts.dart`):
| Seviye | Eşik (beğeni **veya** tamamlanan iş) | Açılan hediye katmanı |
|---|---|---|
| Bronz | 100 / 5 | standart |
| Gümüş | 1.000 / 25 | + pro |
| Altın | 10.000 / 100 | + efsane |
Kimliği onaylanmamış profesyonel hiçbir seviyeye ulaşmaz. Katalog canlı yayınla aynı (alan başına 4 hediye + 2 evrensel, Sanat & Yaratıcılık dahil), bölüşüm %85 / %15 kuruş-tam (`post_gift_split`). Akış kartında seviye rozeti + hediye düğmesi; sayfa, kilitli hediyeleri hangi seviyede açılacağıyla gösterir ve bir sonraki seviyeye kaç beğeni/iş kaldığını söyler. Defter `post_gift_transactions` INSERT-only; `talent_posts.total_gift_coins` toplam. **Gönderim kapalı** (`post_gifts_sending_enabled()` = canlıyla aynı kapı, 503): jeton cüzdanı IAP/Play Billing ile gelince açılır; gerçek sunucuda düğme `USTANOMI_GIFTS=true` bayrağıyla görünür, demo sürümde oyun bakiyesi (2.000 jeton) ile denenir.
Gerçek yayın bir medya sunucusu/CDN ister (Agora, LiveKit, Mux ya da kendi SRS) → **ücretli servis, onay kapısı**.
Değişmezler: 18 altı kapalı; hediye/ödeme yalnız IAP/Play Billing, varsayılan kapalı bayrakla.
Seçenekler (karar bekliyor):
- (a) sağlayıcıyla gerçek canlı yayın: konu seçimi, planlı yayın + hatırlatma, sohbet, sabit yorum, moderatör, yayın özeti;
- (b) servis gerektirmeyen "Canlı" sekmesi: planlı video prömiyerleri + sohbet.

## 7. Yaratıcı paneli (Studio / Profesyonel panel)
| Kalıp | Durum | Not |
|---|---|---|
| Usta istatistikleri: görüntülenme, beğeni, takipçi, teklif dönüşümü | 🛠 | `views` sayılıyor; panel uç noktası yok |
| Gönderi/yorum yönetimi tek yerden | 🔜 | kendi gönderi menüsü var; toplu liste yok |
| Abonelik / markalı içerik / mağaza | ✖ | pazar yeri modeliyle çakışır |
