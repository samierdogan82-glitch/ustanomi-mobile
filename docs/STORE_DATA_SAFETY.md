# Veri Güvenliği Beyanı (Play Data Safety / App Store App Privacy)

Mağaza formlarını doldururken kaynak. Kod tarafında ilgili uç noktalar parantezde.
Tüm veriler TLS ile iletilir; sunucu PHP 8.2 + MySQL, saatler UTC.

## Toplanan veriler

| Veri | Nereden | Amaç | Zorunlu | Paylaşım | Silme |
|---|---|---|---|---|---|
| Telefon numarası | OTP girişi (`send_otp.php`, `verify_otp.php`) | Hesap oluşturma/giriş, talep sahibini ustayla eşleştirme | Evet | Yok (teklif kabul edilince ustaya son 4 hane maskeli görünür) | Hesap silinince `delete_account.php` ile anonimleştirilir |
| Ad / görünen ad | Profil (`profile.php`) | Profil, teklif ve sohbette kimlik | Hayır (varsayılan "Müşteri 1234") | Diğer kullanıcılara görünür | Silmede "Silinmiş Kullanıcı" |
| Şehir | Talep ve profil | Yakın ustayla eşleştirme, filtre | Hayır | Diğer kullanıcılara görünür | Silmede temizlenir |
| Doğum tarihi / 18+ onayı, sözleşme sürümü, IP | Giriş (`includes/consent.php`) | Yaş sınırı ve KVKK/sözleşme kaydı (yasal yükümlülük) | Evet (onay), tarih isteğe bağlı | Yok | Yasal saklama süresince tutulur |
| KYC: kimlik numarası, IBAN, kimlik belgesi görüntüleri | Usta doğrulama (`auth_kyc.php`) | Usta kimlik doğrulama, escrow ödemesinin ustaya aktarımı | Usta için evet | Ödeme sağlayıcı (aktarım için IBAN) | Silmede belgeler silinir, mali kayıtlar yasal süre kadar |
| Kullanıcı içeriği: video, hikâye, poster, yorum, mesaj, talep/teklif metni | Yükleme (`video-upload.php`, `stories.php`, `social.php`, `dm_chat_escrow.php`) | Hizmetin kendisi (vitrin, pazarlık, sohbet) | Hayır | Herkese açık içerik (video/yorum) veya iki taraf (mesaj) | Kullanıcı tek tek silebilir; hesap silinince toplu temizlenir |
| Push bildirim belirteci | Cihaz (`notifications.php`) | Teklif, mesaj ve ödeme bildirimleri | Hayır | Google/Apple push servisi | Çıkışta ve hesap silmede kaldırılır |
| Oturum çerezi + CSRF belirteci | `session_interceptor.dart` | Oturum güvenliği | Evet | Yok | Çıkışta silinir |
| Güvenlik denetim kayıtları (olay, son 4 hane, IP) | `log_security_audit()` | Dolandırıcılık ve kötüye kullanım önleme | — | Yok | Süreli saklama |

Toplanmayan: konum (GPS), kişiler, takvim, sağlık, finansal hesap bakiyesi,
reklam kimliği, tarama geçmişi. Analitik/reklam SDK'sı yok; çökme raporu yok.

## Cihaz izinleri (iOS `Info.plist` Türkçe gerekçeleri mevcut)

| İzin | Gerekçe metni | Kullanım |
|---|---|---|
| Kamera | "Yaptığınız işi videoya çekip vitrininizde paylaşmak için kamera erişimi gerekir." | Video / hikâye çekimi |
| Mikrofon | "Çektiğiniz videoya ses kaydetmek için mikrofon erişimi gerekir." | Video sesi |
| Fotoğraf arşivi | "Galerinizdeki iş videolarını seçip paylaşmak için fotoğraf arşivi erişimi gerekir." | Galeriden video seçme |
| Bildirim | Sistem istemi | Teklif/mesaj bildirimi |

Android: `CAMERA`, `RECORD_AUDIO`, `READ_MEDIA_VIDEO`, `POST_NOTIFICATIONS`, `INTERNET`.

## Play Data Safety cevapları (özet)

- Veri toplanıyor mu: **Evet**. Şifreleme: **aktarımda evet**. Silme talebi: **evet**
  (uygulama içi "Hesabı sil" + e-posta).
- Kişisel bilgi: ad, telefon, kullanıcı kimlikleri, (usta) kimlik no. **Toplanır, paylaşılmaz.**
- Finansal bilgi: (usta) banka hesabı (IBAN). **Toplanır, ödeme sağlayıcıyla paylaşılır.**
- Fotoğraf ve video, mesajlar: **Toplanır** (uygulama işlevi). Herkese açık içerik.
- Uygulama etkinliği / cihaz kimlikleri: **push belirteci** (bildirim). Reklam kimliği: **hayır**.
- Konum: **hayır** (şehir kullanıcı tarafından seçilen metin).

## App Store App Privacy (özet)

- Contact Info: Phone Number, Name — Linked to user, App Functionality.
- User Content: Photos or Videos, Other User Content (mesaj, yorum) — Linked, App Functionality.
- Identifiers: User ID — Linked, App Functionality. Device ID: **No** (push token "Other Data Types" olarak bildirilebilir).
- Financial Info: Payment Info (IBAN, usta) — Linked, App Functionality.
- Sensitive Info: Government ID (usta KYC) — Linked, App Functionality.
- Location, Health, Browsing/Search History, Purchases (uygulama içi satın alma yok), Diagnostics: **No**.
- Tracking: **No**.
