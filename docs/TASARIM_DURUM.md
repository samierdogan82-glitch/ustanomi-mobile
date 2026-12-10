# TASARIM_DURUM — Ustanomi arayüz yeniden tasarım defteri

Kaynak: `origin/master` @ `59c747f` (2026-12-05). Yürüten komut: `/yeniden-tasarim`.
Her oturum: bu dosyayı oku → **ilk açık adımı** yap → kutuyu işaretle → dur.

## Kök nedenler (teşhis)
1. **Bileşen katmanı yok denecek kadar ince.** `ui_kit.dart` yalnız 4 parça (StatusChip, EmptyState, SectionHeader, ShortcutTile). Düğme, kart, liste satırı, giriş alanı, avatar, fiyat/puan, üst çubuk, alt pencere her ekranda elle kuruluyor.
2. **Yazı ölçeği yok.** 57 dosyada 268 sabit `fontSize`, 23 farklı değer (9, 10, 10.5, 11, 11.5, 12, 12.5, 13, 13.5 …). 45 dosyada 98 adet w800/w900: her şey kalın, hiyerarşi kayboluyor.
3. **Açık tema yarım.** `context.colors` var ama 16 dosyada 103 statik koyu belirteç (`UstanomiTokens.bg*/text*`) ve 29 dosyada 174 sabit renk kalmış; akış, hikâye, yükleme, kamera açık temada bozulur.
4. **Köşe/boşluk belirteçleri atlanıyor.** 14 farklı sabit köşe değeri (2–26), 310 sabit `EdgeInsets`; belirteçte 3 köşe, 6 boşluk var ama gölge/yükseklik ölçeği hiç yok.
5. **Durumlar eksik ve tutarsız.** 32 dosyada 51 çıplak dönen halka; iskelet 13, `EmptyState` 6 dosyada. Çevrimdışı durumu hiçbir ekranda yok; "Tekrar dene" ~25 ekranda.
6. **Marka kimliği zayıf.** Özel yazı tipi yok (sistem Roboto); amber birincil + mavi "onaylı" + yeşil + mercan + amber→mercan degrade aynı anda yarışıyor; güven/ödeme anlarının ayrı bir görsel dili yok.
7. **İkon dili karışık.** 383 ikon kullanımının 257'si farklı varyant (rounded/outlined/sharp) karışımı; itilen her sayfada geri oku yerine "ev" ikonu var.
8. **Erişilebilirlik ölçülmemiş.** 44 dosyada 121 `Semantics`/`tooltip`; 28 dosyada 61 çıplak `GestureDetector/InkWell` (48dp garantisi yok); yazı ölçeği 1.3 ve 320 px taraması, golden test (0 adet) yok.
9. **Yoğunluk dengesiz.** Keşfet tek ekranda 5 kontrol sırası (hikâye, arama, bölge, 3 sekme, çip şeridi); talep formu 12 çipi düz yığıyor; gelen kutusu ve profil boşlukta kalıyor.
10. **Yetim kod.** `features/home/` (`HomeScreen`, `PostCard`, 1.026 satır) hiçbir rotaya bağlı değil — taşınmadan önce silinsin mi, Sami Bey kararı.

## Fazlar
- [x] Faz 0 — Envanter ve teşhis (bu dosya)
- [x] Faz 1a — Araştırma: `ui-ux-pro-max` yerel verisi + HIG/M3 15 satır özeti → `docs/TASARIM_YONU.md` taslağı (web araması gerekmedi; yeni paket gerekmiyor)
- [x] Faz 1b — Üç yön (A/B/C) palet/kontrast/yazı/ölçü tabloları → `docs/TASARIM_YONU.md` §4 (kontrastlar hesaplandı; tüm metin çiftleri ≥ 4,5)
- [x] Faz 1c — HTML maketler `docs/tasarim/yon-{a,b,c}.html` (+ `.png` önizleme) ve öneri (`docs/TASARIM_YONU.md` §7–§9)
- [x] **KAPI — Sami Bey yön seçer** → önce C (2026-12-05), aynı gün **B "Usta sıcaklığı"** olarak değiştirildi (B maketinin ekran görüntüsüyle "bunu yapalım"). Geçerli yön: **B**.
- [x] Faz 2.1 — Belirteçler **B değerleriyle** (`/anahtar-teslim` T1, 2026-12-05): `C:/Projeler/ustanomi-wt-tasarim`, dal `feat/design-tokens`, 6 dosya +289/−141, yerelde analyze temiz + 709 test geçti. Commit `627ac05`, PR #106 birleşti (`1846c2a`, 2026-12-05).
- [x] Faz 2.2 — `ui_kit` bileşenleri I (`/anahtar-teslim` T2, 2026-12-05): `AppButton` (birincil/ikincil/metin/yıkıcı, meşgul durumu), `AppCard`, `AppListRow`, `AppTextField` (etiket üstte), `AppChip`, `CountBadge`, `PriceText`, `RatingLabel`; `UserAvatar` + `name` (baş harf); eski 4 bileşen yazı ölçeğine bağlandı. Aynı çalışma ağacında, 2.1'in üstünde: `ui_kit.dart` +377/−16, `avatar_repository.dart` +12/−3, yeni `test/ui_kit_components_test.dart` (185 satır, 10 test). Yerelde analyze temiz + 719 test geçti. Yerelde iki yığılı commit: `feat/ui-kit-1a` `1f6905d` (düğme/kart/satır/giriş/avatar, 714 test) → `feat/ui-kit-1b` `3834381` (çip/rozet/fiyat/puan, 719 test). `1a` PR #107 (`e7ed39c`) ve `1b` PR #109 (`c261d8b`) birleşti (2026-12-05); defter ve maketler PR #108 ile `master`'da. Varsayılan tema koyu kalır (Sami Bey, 2026-12-05). Henüz hiçbir ekran bu bileşenleri kullanmıyor (Faz 3).
- [x] Faz 2.3 — `ui_kit` bileşenleri II (üst çubuk, sekme, alt menü, alt pencere, boş/hata/çevrimdışı/iskelet, kapak görseli) — **2a bitti** (2026-12-05, dal `feat/ui-kit-2a`): `ErrorState`, `OfflineState`, `SkeletonRow`, `AppSheet` + `showAppSheet` (kök Navigator, tutamaç, başlık + Kapat); `EmptyState` eylemi `AppButton` oldu, `color` aldı. `ui_kit.dart` +174/−5, yeni `test/ui_kit_states_test.dart` (119 satır, 6 test); yerelde analyze temiz + 725 test geçti. 2a PR #110 birleşti (`08d7781`). **2b bitti** (2026-12-05, dal `feat/ui-kit-2b`): `AppTopBar` (geri oku, `goBackOrHome`), `AppIconButton` (48, tonal), `AppTabs` (≤3 eşit, >3 kayar), `CoverImage` (`PosterImage` üstünde, temalı yer tutucu), `FloatingNavItem.badge` (alt menü okunmamış rozeti; sayıyı bağlamak G1.3). `ui_kit.dart` +135, `floating_nav.dart` +25/−13, yeni `test/ui_kit_nav_test.dart` (152 satır, 5 test); yerelde analyze temiz + 730 test geçti.
- [x] Faz 2.4 — Debug bileşen kataloğu + açık/koyu golden testleri (2026-12-06, dal `feat/ui-kit-catalog`): `lib/app/ui_catalog.dart` (`UiCatalogScreen`, 5 bölüm: düğmeler / kart ve liste / giriş ve seçim / gezinme ve alt pencere / durumlar; sayfaya özel açık-koyu düğmesi), rota `/debug/ui` yalnız `kDebugMode`, giriş Ayarlar'ın en altında "Geliştirici" (yalnız debug). `test/ui_catalog_test.dart` 12 test: 10 golden (`test/goldens/ui_kit_<bölüm>_<light|dark>.png`, 390 px), 320 px + yazı ölçeği 1.3 taşma taraması, katalog duman testi. Golden'lar Linux CI çıktısıdır (CI artifact `golden-failures` → `*_testImage.png`); karşılaştırıcı Linux'ta %0,5, diğer ana makinelerde %4 piksel farkına izin verir (Windows metin kutularının üst/alt satırını farklı çizer, ölçülen %0,6–2,6). Yerelde analyze temiz + 742 test geçti; CI'da geçti. PR #112 birleşti (`ac2a39c`, 2026-12-06); Faz 2.3 2b PR #111 aynı gün birleşti (`3744eec`). CI test adımı kırılırsa `flutter_app/test/failures` klasörünü `golden-failures` artifact'i olarak yükler.
- [ ] Faz 3 — Ekranlar (aşağıdaki tablo, grup grup)
- [ ] Faz 4 — Cila

## Ekran defteri
Sütunlar: ekran · rota · dosya (`lib/` altı) · en önemli 3 kusur · durum.
Kanıt: **G** = ekran görüntüsünden, **K** = koddan (sayılar: sabit yazı boyutu / sabit renk / statik koyu belirteç).

### G0 — Kabuk
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Alt menü + "+" | kabuk | `app/floating_nav.dart`, `app/router.dart` | G: etiketler `noScaling` ile yazı ölçeğine kapalı · "+" degradesi markanın geri kalanından kopuk · okunmamış rozeti yok | [ ] |
| Oluştur alt penceresi | sheet | `app/create_sheet.dart` | K: düz ListTile listesi, görsel öncelik yok · ortak alt pencere bileşeni yok · tutamaç/başlık standardı yok | [ ] |
| Sunucu ayarlı değil | kapı | `app/server_gate.dart` | K: ham metin sayfası · marka yok · eylem yok | [ ] |
| Tema seçimi | sheet | `app/theme_mode.dart` | K: önizleme yok · ortak seçim satırı yok · açık tema zaten yarım | [ ] |

### G1 — Akış
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Video akışı | `/feed` | `features/feed/feed_screen.dart` | G: "Ara" etiketi arama ikonunun altında yüzüyor · sağ ray 5 eylem + metin, "Teklif al" ile çakışacak kadar sıkışık · 23 sabit renk + 9 statik belirteç, üst/alt okunurluk perdesi zayıf | [ ] |
| Akış "Diğer" menüsü | sheet | `feed_screen.dart:404`, `feed_feedback.dart` | K: düz liste · yıkıcı eylem ayrışmıyor · ortak bileşen yok | [ ] |
| Fotoğraf karuseli | akış içi | `features/feed/photo_carousel.dart` | K: 4 sabit renk · sayfa göstergesi elle · Semantics tek | [ ] |
| Yorumlar | sheet | `features/social/comments_sheet.dart` | K: 8 sabit yazı boyutu · 3 çıplak halka, boş durum yok · klavye üstü giriş alanı elle | [ ] |
| Hediye penceresi | sheet | `features/gifts/post_gifts.dart` | K: 11 sabit yazı boyutu · 4 sabit renk · "demo cüzdan" durumu belirsiz anlatılıyor | [ ] |
| Canlı hediye kataloğu | `/live/gifts` | `features/live/live_gifts.dart` | K: 2 sabit renk · ızgara elle · boş/hata yok | [ ] |
| Etiket sayfası | `/tag/:tag` | `features/social/hashtag_screen.dart` | K: çıplak halka · başlık hiyerarşisi yok · boş durum metni düz | [ ] |
| Tam ekran video (ızgaradan) | push | `features/social/video_grid.dart` | K: 11 sabit renk · kapak yer tutucusu düz · oynat ikonu kontrastsız (G: profil ızgarası) | [ ] |
| ~~Ana sayfa (gönderi akışı)~~ | rota yok | `features/home/*` | Yetim kod (bkz. kök neden 10) — karar bekliyor | [ ] |

### G2 — Keşfet / arama / filtre
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Keşfet (3 sekme) | `/explore` | `features/explore/explore_screen.dart` (2.174 satır) | G: 5 üst üste kontrol sırası, içerik ekranın yarısında başlıyor · kapaksız ilanlar gri ikon kutusu · fiyat sağda kırpılan başlıkla yarışıyor; K: 30 sabit yazı boyutu | [ ] |
| Sıralama menüsü | popup | `explore_screen.dart:1118` | G: "Trend" çipi devre dışı gibi soluk · popup platform stili · seçili durum yok | [ ] |
| Filtre sayfası | sheet | `explore_screen.dart:1567` | K: ortak alt pencere yok · uygula/temizle düzeni elle · sonuç sayısı önizlemesi yok | [ ] |
| Bölge seçici (il/ilçe) | sheet | `features/explore/area_picker.dart` | K: 3 sabit yazı boyutu · arama alanı elle · boş sonuç durumu yok | [ ] |
| Meslek seçici | bileşen | `app/profession_picker.dart` | K: düz açılır liste · arama yok · ikon yok | [ ] |
| Hikâye çubuğu | Keşfet üstü | `features/stories/stories_bar.dart`, `story_ring.dart` | G: baş harfli halkalar, ad kırpılıyor · halka degradesi tek marka anı · kendi hikâyen girişi belirsiz | [ ] |

### G3 — Usta profili
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Usta profili | `/pro/:handle` | `features/social/pro_profile_screen.dart` | G: geri yerine "ev" ikonu · amber avatar + amber meslek + amber düğme, birincil eylem ("Teklif al") ikincil görünüyor · güven sinyalleri (onay, puan, iş sayısı) dağınık | [ ] |
| Usta ayrıntıları (fiyat, hizmet) | profil içi | `features/social/pro_details.dart` | K: 4 sabit yazı boyutu · fiyat gösterimi ortak değil · boş durum yok | [ ] |
| İşletme kartı + kategori seçimi | bileşen + sheet | `features/social/business_card.dart` | K: 8 sabit yazı boyutu · Semantics yok · kart stili tek seferlik | [ ] |
| Yorumlar bölümü + yanıt diyaloğu | profil içi + dialog | `features/reviews/reviews_section.dart` | G: yorum kartında yıldız, tarih, bayrak tek satırda sıkışık · yanıt kutusu kontrastsız · çıplak halka | [ ] |
| Engelle onayı / profil menüsü | dialog + popup | `social/block_actions.dart`, `pro_profile_screen.dart:59,155` | K: platform AlertDialog · yıkıcı eylem rengi yok · ortak onay bileşeni yok | [ ] |
| Takip/takipçi listesi | `/profile/follows` | `features/social/follow_list_screen.dart` | K: çıplak halka · satır bileşeni elle · boş durum düz | [ ] |

### G4 — Talep formu
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Yeni talep | `/requests/new` | `features/requests/request_form_screen.dart` | G: 12 kategori çipi düz yığın, alan/meslek ayrımı yok · adım/ilerleme hissi yok, tek uzun form · "Ne zaman?" seçili durumu kahverengi, kontrast zayıf | [ ] |
| Fotoğraf şeridi | form içi | `features/requests/lead_photo_strip.dart` | G: tek boş kutu, 5 yuva görünmüyor · ilerleme/yükleme durumu yok · sil hedefi küçük | [ ] |

### G5 — Teklif listesi / karşılaştırma
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Teklifler | `/requests/:leadId/offers` | `features/requests/offers_screen.dart` | K: 17 sabit yazı boyutu · teklif kartı tek seferlik, fiyat/puan/süre hizasız · karşılaştırma görünümü kart yığını | [ ] |
| Ödeme onayı (ön bilgilendirme + mesafeli) | sheet | `offers_screen.dart:531` | K: hukuki onay ile tutar özeti aynı ağırlıkta · %88/%12 dağılımı düz metin · güven dili yok | [ ] |

### G6 — Talepler ve usta paneli
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Talepler (müşteri) | `/requests` | `features/requests/requests_screen.dart` | K: durum çipi tonları ekranlar arası tutarsız · kart düzeni elle · misafir boş durumu düz | [ ] |
| Usta paneli (4 sekme) | `/requests` | aynı dosya | K: 4 sekme 320 px'de taşma riski · "Sana özel" rozeti tek seferlik · sekme başına boş durum farklı | [ ] |
| Talep iptal onayı | dialog | `requests_screen.dart:315` | K: platform AlertDialog · yıkıcı renk yok | [ ] |
| Teklif ver (usta) | `/requests/:leadId/offer` | `features/requests/pro_offer_screen.dart` | K: tutar girişi sıradan alan, net/komisyon önizlemesi zayıf · çıplak halka · onay diyaloğu platform stili | [ ] |

### G7 — İşler, ödeme, 3D Secure, makbuz, itiraz
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| İşler (güvenli havuz) | `/jobs` | `features/jobs/jobs_screen.dart` | K: escrow durum makinesi görsel zaman çizgisi olarak yok · 7 sabit yazı boyutu · eylem düğmeleri kart başına farklı | [ ] |
| İş eylem menüsü / serbest bırakma onayı | sheet ×2 | `jobs_screen.dart:157,535` | K: geri dönüşsüz para eylemi sıradan pencere · tutar vurgusu yok · ortak onay bileşeni yok | [ ] |
| Makbuz | sheet | `features/jobs/receipt.dart` | K: 7 sabit yazı boyutu · belge görünümü yok · paylaş/kaydet eylemi belirsiz | [ ] |
| 3D Secure | push | `features/payments/three_d_secure_screen.dart` | K: çıplak webview · yükleme/hata/zaman aşımı durumu yok · güven çerçevesi yok | [ ] |
| Uyuşmazlık merkezi | `/jobs/:jobId/dispute` | `features/jobs/dispute_screen.dart` | K: 9 sabit yazı boyutu · gerekçe/kanıt/karar tek uzun sayfa · karar durumu tonları elle | [ ] |
| Değerlendirme | sheet | `features/reviews/review_sheet.dart` | K: yıldız hedefleri küçük olabilir · ortak pencere yok · gönderim durumu yok | [ ] |

### G8 — Gelen kutusu, sohbet, bildirimler
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Gelen kutusu (sekme) | `/inbox`, `/messages` | `features/messages/inbox_screen.dart`, `inbox_badges.dart` | G: sekmede başlık "Mesajlar", sekme adı "Gelen kutusu" · tek satırlık listede ekran boş kalıyor, talepler/bildirim girişleri görünmüyor · avatar kahverengi-amber, kontrast düşük | [ ] |
| Mesaj istekleri | `/messages/requests` | `inbox_screen.dart:268` | G: giriş kartı uyarı gibi amber çerçeveli · K: satır bileşeni kopya | [ ] |
| Sohbet | `/messages/:code`, `/messages/new/:userId` | `features/messages/chat_screen.dart` | K: 10 sabit yazı boyutu · balon/teklif kartı stilleri elle, boş ve hata durumu yok · 4 çıplak dokunma alanı | [ ] |
| Sohbet menüsü / sil onayı / ek seçimi | popup + dialog + sheet | `chat_screen.dart:391,429,530` | K: üç ayrı platform stili · yıkıcı renk yok | [ ] |
| Bildirimler | `/notifications` | `features/messages/notifications_screen.dart` | K: Semantics 0 · tür ikonları/tonları elle · okunmuş/okunmamış ayrımı zayıf | [ ] |

### G9 — Profil, düzenleme, ayarlar, hesap
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Profil (misafir / müşteri / usta) | `/profile` | `features/profile/profile_screen.dart` | G: "Ödeme bilgileri" satırı alt menünün altında kesiliyor · kazanç kartı, kısayollar, doğrulama kartı üç ayrı kart stili · 3 çıplak halka | [ ] |
| Kendi gönderilerim (ızgara, menü, sil) | profil içi + sheet + dialog | `features/social/own_posts.dart` | K: boş durum düz · menü platform stili | [ ] |
| Usta doğrulama kartı | profil içi | `features/pro_onboarding/kyc_status_card.dart` | G: "Onaylı" rozeti yeşil-üstü-yeşil düşük kontrast · K: Semantics 0 | [ ] |
| Profil düzenle | `/profile/edit` | `features/profile/profile_edit_screen.dart` | K: Semantics 0 · avatar yükleme durumu çıplak halka · kaydet konumu standart değil | [ ] |
| Usta ayrıntılarını düzenle + fiyat kalemi | `/profile/pro-details` + sheet | `features/social/pro_details_edit_screen.dart` | K: 5 sabit yazı boyutu · kalem satırı elle · tutar girişi ortak değil | [ ] |
| Ayarlar + çıkış/sil onayı | `/settings` + dialog | `features/settings/settings_screen.dart` | K: Semantics 0 · hesap silme sıradan satır · bölüm başlıkları elle | [ ] |
| Bildirim tercihleri | `/settings/notifications` | `features/settings/notification_prefs.dart` | K: Semantics 0 · İYS pazarlama izni diğer anahtarlarla aynı görünüyor · çıplak halka | [ ] |
| Engellenenler | `/profile/blocked` | `features/social/blocked_users_screen.dart` | K: Semantics 0 · satır kopya · boş durum düz | [ ] |
| Hesap değiştir / hesap ekle | sheet ×2 | `features/auth/account_sheets.dart` | K: ortak pencere yok · etkin hesap vurgusu zayıf | [ ] |

### G10 — Giriş, OTP, karşılama
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Karşılama | `/onboarding` | `features/onboarding/onboarding.dart` | K: görsel/çizim yok, metin sayfaları · atla/ilerle hedefleri standart değil · marka anı zayıf | [ ] |
| Giriş (telefon) + OTP | `/login` | `features/auth/otp_login_screen.dart`, `apple_sign_in.dart` | K: 5 sabit yazı boyutu · OTP kutuları elle, hata/kilit durumu tonu standart değil · klavye açıkken düğme görünürlüğü doğrulanmamış | [ ] |
| Rıza penceresi (giriş) / yeniden rıza | sheet ×2 | `otp_login_screen.dart:335`, `features/legal/consent_widgets.dart` | K: işaret kutusu hedefleri · bağlantı metinleri küçük · iki ayrı pencere stili | [ ] |
| Hesap askıda | `/suspended` | `features/auth/suspended_screen.dart` | K: düz metin · destek eylemi ikincil görünüyor · Semantics 0 | [ ] |

### G11 — Yükleme, kamera, taslaklar, hikâyeler
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Video yükle | `/upload` | `features/upload/upload_screen.dart` | K: 13 statik koyu belirteç (açık temada bozuk) · ilerleme çıplak halka · iptal yok | [ ] |
| Kamera | push | `features/upload/recorder_screen.dart` | K: 9 sabit renk · kayıt düğmesi/süre elle · vazgeç diyaloğu platform stili | [ ] |
| Klip düzenle | push | `features/upload/clip_edit_screen.dart` | K: 8 statik belirteç · Semantics 0 · kırpma tutamaçları küçük | [ ] |
| Fotoğraf yükle | `/upload/photo` | `features/upload/photo_upload_screen.dart` | K: 12 statik belirteç · sıra değiştirme belirsiz · çıplak halka | [ ] |
| Taslaklar + sil onayı | `/drafts` + dialog | `features/upload/drafts_screen.dart` | K: 6 statik belirteç · boş durum düz · platform diyaloğu | [ ] |
| Hikâye yükle + çıkartma seçimi/düzenleme | `/stories/new` + sheet + dialog | `features/stories/story_upload_screen.dart`, `story_sticker.dart` | K: 9 statik belirteç + 15 sabit renk · araç çubuğu elle · 2 çıplak halka | [ ] |
| Hikâye izleyici (+ görenler, yanıt, menü, sil) | kök push + sheet ×2 + dialog ×2 | `features/stories/story_viewer_screen.dart` | K: 20 sabit renk + 11 statik belirteç · 7 çıplak halka · ilerleme çubukları elle | [ ] |
| Öne çıkanlar düzenleyici (+ ad, seçim, sil) | `/profile/highlights/new`, `/profile/highlights/:id` + dialog ×2 + sheet | `features/stories/highlights.dart` | K: 5 çıplak halka · 7 sabit renk · üç ayrı pencere stili | [ ] |
| Yakın arkadaşlar | `/profile/close-friends` | `features/stories/close_friends_screen.dart` | K: Semantics 0 · 2 çıplak halka · satır kopya | [ ] |

### G12 — Usta başvurusu, ödeme bilgisi
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Usta ol (3 adım) | `/become-pro` | `features/pro_onboarding/become_pro_screen.dart` | K: 8 sabit yazı boyutu · adım göstergesi elle · belge yükleme durumu çıplak halka, Semantics 1 | [ ] |
| Ödeme bilgisi (IBAN) + bilgi penceresi | `/profile/payout` + sheet | `features/pro_onboarding/payout_profile_screen.dart` | K: Semantics 0 · IBAN alanı biçim/maske görseli yok · güvenlik güvencesi düz metin | [ ] |

### G13 — Hukuki metinler, raporla/engelle
| Ekran | Rota | Dosya | Kusurlar | ☐ |
|---|---|---|---|---|
| Hukuki metin | `/legal/:slug` | `features/legal/legal_screen.dart` | K: okuma ölçüsü/satır aralığı ayarsız · içindekiler yok · Semantics 0 | [ ] |
| Raporla | sheet | `features/moderation/report_sheet.dart` | K: Semantics 0 · 2 sabit renk · gönderildi durumu zayıf | [ ] |

## Sayım
Rota 37 (`router.dart`) · rotasız tam ekran 5 (hikâye izleyici, kamera, klip düzenle, tam ekran video, 3D Secure) · alt pencere/diyalog/menü çağrısı 57 (satırlarda ilgili ekranla birlikte) · toplam defter satırı 70.

## Sami Bey'den beklenen kararlar
- [ ] `features/home/` yetim kodu: sil / geri bağla / dokunma
- [ ] Marka yazı tipi: Manrope (OFL) depoya gömülsün mü — TTF indirme izni gerekir; onaya kadar sistem yazı tipi, gövde ağırlığı w400
- [ ] İkon: yerleşik Material outlined (varsayılan) / Phosphor paketi
- [x] Yön seçimi: **B** (2026-12-05; önce C denmişti)
- [ ] Varsayılan tema: B açık öncelikli — açık mı koyu mu (bugün koyu)
- [ ] `feat/design-tokens` commit + PR onayı; bu belgeler ve maketler hangi dalda commit edilsin

## Notlar
- **Sonraki oturum (Faz 3, G0 kabuk) başlarken:** Faz 2 bitti, `C:/Projeler/ustanomi-wt-tasarim` içinde yığın kalmadı; yeni dal `origin/master`'dan açılır. Golden'ı etkileyen bir `ui_kit` değişikliğinde görüntüler Windows'ta üretilmez: push → CI artifact `golden-failures` → `*_testImage.png` dosyaları `flutter_app/test/goldens/` üstüne. `flutter_app/tablolar.md` başıboş not, commit'e girmez. `dart` PATH'te yok: `/c/Projeler/flutter/bin/dart format`.
- Çalışma ağacındaki `feat/payment-receipt` dalı master'ın 187 commit gerisinde; tasarım dalları **`origin/master`'dan** açılmalı.
- `docs/ekran/son-hali/` görselleri 780×1688 web demo çekimi (koyu tema); açık tema ve 320 px çekimi yok.
- Faz 2.1 sonrası durum (B): `primary`/`onPrimary` = amber metin/ikon/odak + Material birincili (açık `#9A4A06`/beyaz, koyu `#F9B84A`/koyu); **dolgu** `cta`/`onCta` (= eski `accentAmber`/`onAccent`; açık `#D17306`, koyu `#F9A826`, üstü `#1F1A14`). `FilledButton` = `cta` dolgu, hap, 52 yükseklik; tonal düğme = `bgElevated`. Köşe 12/16/24 + `radiusSheet` 28; gölge `shadowCard/shadowFloat/shadowSheet` (sıcak, yalnız açıkta); çip hap, seçili = amber dolgu. `UstanomiType` B ölçeği (sistem yazı tipi, en kalın w700). Eski adlar (`accentAmber`, `accentCoral`, `accentSecondary`, `accentPrimary`, `amberText`, `onAccent`) duruyor; Faz 3'te taşınır, en son kaldırılır.
- **B kuralı:** amber `cta` dolgusu açık temada `bgElevated` üstüne konmaz (2,89:1); zemin ve yüzeyde ≥ 3 (testte). Giriş alanı B gereği kenarsız `bgElevated` dolgu: açık zeminde alan sınırı zayıf (≈1,1:1) — Faz 2.2'de giriş bileşeninde etiket/yer tutucu ile ya da ince kenarla çözülecek.
- `brandGradient` amber parlaması (`primary → cta → #D17306`); üstündeki **beyaz** ikon/metin (`floating_nav` "+", `otp_login` amblem, `receipt` rozet, `GradientPill`) düşük kontrastlı. Faz 2.2'de `GradientPill` birincil düğmeye, ikonlar `onCta`'ya taşınacak. Hareket: 150/240/360 ms, kademe 40 ms, `Pressable` 0,97 + `Motion.spring` (`easeOutBack`); `Motion.enter` taşmasız kalır (opaklık/sayaç sürüyor).
- Web demo için `flutter build web --profile` gerekir; `--release` sunucu adresi yoksa "Sunucu yapılandırılmadı" kapısını gösterir.
- `scrollUntilVisible` zaten kurulmuş ama ekran dışındaki hedefte kare pompalamaz; ardından `tester.pump()` gerekir (`upload_test.dart` `tapPublish`).
