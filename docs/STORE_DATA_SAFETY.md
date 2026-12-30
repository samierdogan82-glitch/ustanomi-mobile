# Veri Güvenliği Beyanı (Play Data Safety / App Store App Privacy)

Mağaza formlarını doldururken kaynak. Kod tarafında ilgili uç noktalar parantezde.
Sürüm uygulaması API’ye HTTPS ile bağlanır. Bu belge Flutter sürümünün teknik envanteridir. Mağaza formları ve kullanılan SDK sürümleri gönderim öncesinde birlikte kontrol edilir.

## Toplanan veriler

| Veri | Nereden | Amaç | Zorunlu | Paylaşım | Silme |
|---|---|---|---|---|---|
| Telefon numarası | OTP girişi (`send_otp.php`, `verify_otp.php`) | Hesap oluşturma/giriş, talep sahibini ustayla eşleştirme | Evet | Yok (teklif kabul edilince ustaya son 4 hane maskeli görünür) | Hesap silinince `delete_account.php` ile anonimleştirilir |
| Ad / görünen ad | Profil (`me.php`) | Profil, teklif ve sohbette kimlik | Hayır (varsayılan "Müşteri 1234") | Diğer kullanıcılara görünür | Silmede "Silinmiş Kullanıcı" |
| Şehir | Talep ve profil | Yakın ustayla eşleştirme, filtre | Hayır | Diğer kullanıcılara görünür | Silmede temizlenir |
| Doğum tarihi / 18+ onayı, sözleşme sürümü, IP | Giriş (`includes/consent.php`) | Yaş sınırı ve KVKK/sözleşme kaydı (yasal yükümlülük) | Evet (onay), tarih isteğe bağlı | Yok | Yasal saklama süresince tutulur |
| Açık hizmet ve atölye adresi | Talep, profil ve iş akışı (`lead_models.dart`, `leads.php`, `me.php`) | Hizmetin verileceği yeri belirleme | Hizmet türüne göre | İlgili tarafa yetki ve ödeme denetimiyle gösterilir | Hesap silmede ilgili talep adresleri ve atölye kopyaları kaldırılır |
| TCKN, kimlik ve meslek belgesi görüntüleri | Usta başvurusu (`me.php`, `action=become_pro`) | Kimlik ve yeterlilik incelemesi | Usta başvurusu sırasında | Yetkili inceleme ekibi | TCKN özet ve maske olarak saklanır. Belge imhası hesap silme ve saklama kurallarına bağlıdır |
| Unvan, TCKN/VKN ve IBAN | `pro_payout_profile.php` | Hakediş, ödeme ve mali kayıtlar | Teklif veren usta için | Ödeme akışında yetkili taraflar | Ödeme profili silinir. Zorunlu mali kayıtlar korunur |
| İş, teklif, ödeme ve iade geçmişi | `leads.php`, `pro_offers.php`, `checkout.php`, `escrow_jobs.php` | Hizmet alımı ve uyuşmazlık çözümü | İşlem yapılırsa | İşin tarafları ve ödeme sağlayıcı, kendi yetkileri kapsamında | Mali ve sözleşmesel kayıtlar hesap silmeyle topluca kaldırılmaz |
| Mesajlar ve mesaj ekleri | `dm_chat_escrow.php` | Taraflar arası iletişim | Mesaj gönderilirse | Yazışmanın tarafları | Silinen hesabın gönderdiği mesajların metni ve medya bağlantısı temizlenir |
| Fotoğraf, video, hikâye, yorum, talep ve teklif metni | `talent_feed.php`, `stories.php`, `social.php`, `leads.php` | Vitrin, talep ve işin kanıtı | Özelliğe göre | Vitrin kitlesi veya yetkili iş tarafları | İçerik türüne göre silme, karantina ve saklama uygulanır |
| Bildirim belirteci ve platform | `notifications.php`, `push_transport.dart` | Cihaza teklif, mesaj ve ödeme bildirimi iletme | Bildirim etkinse | Firebase Cloud Messaging ve iOS için APNs | Belirteç kaydı kaldırılabilir, hesap silmede temizlenir |
| Çökme verileri | `crash_reporter.dart` → `client_log.php` | Hata türü, proje içi kaynak konumları, sürüm ve platformla arıza giderme | Yapılandırılmış uygulamada hata oluşursa | Kendi API’miz | `retention.php` 90 günlük eşik tanımlar. Silme görevin çalışmasına bağlıdır |
| Oturum çerezi + CSRF belirteci | `session_interceptor.dart` | Oturum güvenliği | Evet | Yok | Çıkışta silinir |
| Güvenlik denetim kayıtları (olay, son 4 hane, IP) | `log_security_audit()` | Dolandırıcılık ve kötüye kullanım önleme | — | Yok | Süreli saklama |

Toplanmayan: konum (GPS), kişiler, takvim, sağlık, finansal hesap bakiyesi,
reklam kimliği, tarama geçmişi. Çökme göndericisi oturum çerezini eklemez. Sunucu oturum varsa kullanıcı kimliğini kaydedebildiği için tanılama verisi bağlantılı beyan edilir.

## Cihaz izinleri (iOS `Info.plist` Türkçe gerekçeleri mevcut)

| İzin | Gerekçe metni | Kullanım |
|---|---|---|
| Kamera | "İş videoları, hikâyeler veya talep ve kanıt fotoğrafları çekip paylaşmak için kamera erişimi gerekir." | Video, hikâye ve iş fotoğrafı çekimi |
| Mikrofon | "Çektiğiniz iş ve vitrin videolarına ses kaydetmek için mikrofon erişimi gerekir." | Video sesi |
| Fotoğraf arşivi | "Galerinizdeki iş videolarını, profil fotoğrafını veya talep/kanıt fotoğraflarını seçip yüklemek için fotoğraf arşivi erişimi gerekir." | Galeriden video ve fotoğraf seçme |
| Bildirim | Sistem istemi | Teklif/mesaj bildirimi |

Android’de uygulamanın ana izinleri `CAMERA`, `RECORD_AUDIO`, `POST_NOTIFICATIONS` ve `INTERNET`. Birleşik pakette ayrıca `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `com.google.android.c2dm.permission.RECEIVE` ve uygulamaya özel dinamik alıcı izni bulunur. Galeri seçimi sistem seçicisini kullanır. Genel video okuma ve eski harici depolama izinleri pakette yoktur.

## Play Data Safety için teknik eşleme

- Kişisel bilgiler ad, telefon, hesap kimliği, açık adres ve başvuru sahibinin kimlik bilgilerini kapsar. Kullanıcı adres girer. GPS izni istenmez.
- Finansal bilgiler ödeme hesabını ve hizmet satın alma geçmişini kapsar. Ödeme sağlayıcısına aktarılan alanları sağlayıcı sözleşmesiyle karşılaştırın.
- Uygulama içi mesajlar, fotoğraf ve videolar ile diğer kullanıcı içeriklerini ayrı bildirin. Özel yazışmalar herkese açık içerikten ayrıdır.
- Cihaz veya diğer kimlikler kapsamında bildirim belirtecini, uygulama bilgileri ve performans kapsamında çökme kayıtlarını bildirin. Reklam kimliği kullanılmaz.
- Kullanıcı Profil → Ayarlar ve gizlilik → Hesabımı sil yolundan silme talep edebilir. Açık işler ve mali yükümlülükler silmeyi sınırlayabilir.

## App Store App Privacy ve PrivacyInfo.xcprivacy

Aşağıdaki türlerin amacı uygulama işlevselliğidir. Manifest kullanıcıyla bağlantılı toplama bildirir. İzleme ve takip alan adları kapalıdır.

| Apple veri türü | Uygulamadaki karşılığı |
|---|---|
| Name, Phone Number, Physical Address | Görünen ad, OTP telefonu, hizmet ve atölye adresi |
| Emails or Text Messages | Uygulama içi özel yazışmalar |
| Photos or Videos, Other User Content | Görseller, videolar, belge görüntüleri, yorumlar ve iş metinleri |
| User ID, Device ID | Hesap kimliği ve cihaz bildirim belirteci |
| Sensitive Info | Usta kimlik doğrulama bilgileri ve belgeleri |
| Payment Info, Purchase History | IBAN, gerçek hizmet alımları ve ödeme geçmişi |
| Crash Data | Yakalanmamış hataların teknik özeti |

Beyan alanları için [Apple veri türleri](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacycollecteddatatypes/nsprivacycollecteddatatype) kullanıldı. Firebase ve diğer SDK’ların kendi manifestlerini de imzalı arşivde inceleyin.
