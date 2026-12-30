# Mağaza İnceleme Notları (App Store / Google Play)

Bu şablon, "Notes for Reviewer" / "App access" alanına yapıştırılır. Yer tutucuları
(`<...>`) yayından önce doldurun; **kodu bu dosyaya yazmayın**, yalnızca mağaza
konsoluna girin.

## Sunucu tarafı ayar

İnceleme hesapları SMS almaz; sabit bir kodla giriş yapar. `ustanomi.env`:

```
USTANOMI_REVIEW_PHONES=+905550000001,+905550000002   # virgülle ayrılmış E.164
USTANOMI_REVIEW_OTP=<6 haneli kod>                   # yalnızca bu numaralar için geçerli
```

- `send_otp.php` bu numaralar için SMS göndermez (`OTP_REVIEW_ACCOUNT` denetim kaydı).
- `verify_otp.php` sabit kodu **sadece** bu numaralar için kabul eder; başka bir
  numarayla aynı kod reddedilir. Kod hiçbir günlüğe yazılmaz.
- Yardımcılar: `includes/otp-login.php` (`is_review_phone`, `review_otp_for`,
  `review_login_allowed`), testleri `tests/php/review_phone_test.php`.
- İnceleme bittikten sonra kodu değiştirin veya `USTANOMI_REVIEW_PHONES`'u boşaltın.

### İnceleme hesabı kapatma planı (MR-D7)

- **Sorumlu:** Sami Bey
- **Kapanış tarihi:** App Store ve Google Play onaylarının tamamlanmasından itibaren **en geç 24 saat içinde**; her hâlükârda gönderim tarihinden **en fazla 14 gün sonra (02.01.2027)** sabit kod ve inceleme numaraları kapatılır.
- **Doğrulama:** Üretim `ustanomi.env` dosyasından `USTANOMI_REVIEW_PHONES` ve `USTANOMI_REVIEW_OTP` kaldırılır, sunucu ortamı yenilenir ve `+905550000001` / `+905550000002` ile sabit kod girişinin reddedildiği (`401`/`400`) doğrulanır.

## İncelemeciye verilecek metin (İngilizce, mağaza konsoluna)

```
Ustanomi is a marketplace where customers post repair/renovation requests and
verified tradespeople ("usta") send offers. Sign-in is phone + SMS code; the
accounts below receive no SMS and accept a fixed code.

CUSTOMER account
  Phone: +90 555 000 00 01
  Code:  <USTANOMI_REVIEW_OTP>
  Flow:  Explore -> "Talep oluştur" -> fill title/category -> enter phone and
         code -> accept age (18+) and terms -> the request appears under
         "Taleplerim".

PRO ("usta") account
  Phone: +90 555 000 00 02
  Code:  <USTANOMI_REVIEW_OTP>
  This account is pre-provisioned with the MASTER role, so after sign-in the
  app opens in pro mode: the Requests tab lists open customer requests and
  "Teklif ver" sends an offer; Profile shows the pro's handle and videos.
  (Pro mode is a server-side role; the same login screen is used.)

Payments: Ustanomi facilitates physical, real-world on-site services in Konya
(custom furniture & interior design, renovation, HVAC, and auto detailing).
Under Apple Guideline 3.1.3(e) and Google Play Payments policy, payments are
processed through a licensed third-party payment institution rather than
In-App Purchase (this release contains no digital goods, coins, subscriptions,
or virtual gifts). The offer-acceptance screen shows the payment breakdown
(88% pro / 12% platform). The review build connects to the production API
(https://ustanomi.com); reviewers can inspect the full browse, request, offer,
messaging, and account-deletion flows without completing a real card charge.
Age gate: the sign-in form requires confirming 18+ and accepting the terms
(KVKK).
Account deletion: Profil -> Ayarlar -> "Hesabımı sil" (confirmation checkbox).
Note: accounts with an active/in-progress paid job intentionally return
HTTP 409 and block deletion until the job is completed or cancelled/refunded.
```

## Yayın öncesi kontrol

- Release build `--dart-define=USTANOMI_API_BASE=https://...` ile derlendi.
  Adres yoksa uygulama "Sunucu yapılandırılmadı" sayfasında durur (demo veri
  yalnızca debug/profile derlemelerinde).
- İnceleme sırasında üretim akışı ve Keşfet sekmesinde Konya pilot alanlarına
  ait aktif gerçek içerik bulunduğu doğrulandı (boş akış Apple 2.1 riski).
- Gizlilik, Kullanım Koşulları ve Hesap Silme adreslerinin tamamı canlıda
  `HTTP 200` döndürüyor (`MR-E4` ve `MR-E5`).
- İki inceleme numarası `users` tablosunda var; ikincisinin `role = "MASTER"`
  ve `is_verified_master = 1`. (Yoksa ilk girişte CUSTOMER olarak oluşturulur;
  admin konsolundan rolü MASTER yapın.)
- `USTANOMI_REVIEW_OTP` konsola girildi, bu dosyada **yok**.
