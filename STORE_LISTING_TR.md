# Ustanomi — Google Play & Apple App Store Mağaza Yayın Paketi

Bu dosya Google Play Console ve Apple App Store Connect formlarını dakikalar içinde eksiksiz doldurabilmeniz için hazırlanmıştır.

---

## 1. İmzalı Mağaza Derlemesi ve Yükleme Hattı (`flutter_app/`)

Güncel mobil uygulama **`flutter_app/`** altındadır. Kökteki eski Capacitor sarmalayıcısı (`android/`, `ios/`, `www/`) ve `.github/workflows/build-mobile.yml` mağaza yayını için **kullanılmaz**.

- Secret Adresi: `https://github.com/samierdogan82-glitch/ustanomi-mobile/settings/secrets/actions`
- Yerel Şifreli Yedek: Repo dışındaki `ustanomi_signing_private\ustanomi-upload.keystore`
- Derleme / Yükleme İş Akışı: GitHub Actions sekmesinden **`.github/workflows/store-upload.yml`** iş akışını **`workflow_dispatch`** ile (`validate` veya `internal`) elle tetikleyin. İş akışı `flutter_app/` içinden imzalı sürüm üretir ve derleme öncesi `USTANOMI_API_BASE` depo değişkeni ile imzalama anahtarı secret'larının (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) tanımlı olmasını doğrular. Ayrıntı: `docs/STORE_UPLOAD.md`.

> **Önemli:** `ustanomi-upload.keystore` dosyasını mutlaka güvenli bir yerde (örneğin şifreli Google Drive / parola yöneticisi) yedekleyin. Google Play güncellemeleri için gelecekte de aynı upload anahtarı gerekir.

---

## 2. Zorunlu Canlı Mağaza Bağlantıları (Henüz Yayında Değil • 19.12.2026 GET = HTTP 404 — MR-E4 & Tam Web Yayını Bekliyor)

| Mağaza Alanı | Canlı URL |
| :--- | :--- |
| **Gizlilik Politikası (Privacy Policy URL)** | `https://ustanomi.com/legal/gizlilik.html` |
| **Kullanım Koşulları (Terms of Use URL)** | `https://ustanomi.com/legal/kullanim-kosullari.html` |
| **Hesap Silme URL'si (Google Play Data Safety & Apple 5.1.1)** | `https://ustanomi.com/legal/hesap-silme.html` |
| **Destek / İletişim E-Postası** | `destek@ustanomi.com` *(MR-D6: posta kutusu varlığı gönderim öncesi teyit edilecek)* |
| **Package Name / Bundle ID** | `com.ustanomi.app` |

> **Durum Notu (MR-E5, 19.12.2026):** `ustanomi.com` kök alanında şu an yalnız tek sayfalık "Yakında" sayfası (`W06-KOK`) yayındadır. Yukarıdaki üç `/legal/*.html` adresine yapılan salt okunur `GET` istekleri **`HTTP 404`** döndü. Mağaza gönderiminden önce şirket bilgileri (`MR-E4`) doldurulup tam web yayını onayıyla üç adresin de **`HTTP 200`** döndüğü yeniden doğrulanmalıdır.

---

## 3. Google Play & App Store Hazır Türkçe Metinler

- **Uygulama Adı (App Name — 8/30 krk):**
  `Ustanomi`

- **Google Play Kısa Açıklama (Short Description — 76/80 krk):**
  `Teklifleri karşılaştır. Ödemen iş onaylanana kadar ödeme kuruluşunda bekler.`

- **Apple App Store Alt Başlık (Subtitle — 29/30 krk):**
  `İş onayına dek bekleyen ödeme`

- **Apple App Store Anahtar Kelimeler (Keywords — 95/100 krk sınırı):**
  `usta,mobilya,iç mimar,tadilat,dekorasyon,klima,kombi,oto detailing,seramik kaplama,konya,teklif`

- **Tam Açıklama (Full Description — Google Play & App Store):**
```text
Ustanomi ev ve araç sahiplerini, işletmeleri ve doğrulanmış uzmanları güvenli bir keşif, teklif ve iş takibi platformunda buluşturur.

Konya'da Selçuklu, Meram ve Karatay'da öne çıkan hizmetleri keşfedin.

ÖNE ÇIKAN ÖZELLİKLER:
• Gerçek Uygulama Videoları & Hikâyeler: Özel Mobilya & İç Mimari, Tadilat & Dekorasyon, Klima & İklimlendirme ve Oto Detailing & Kaplama alanlarında çalışan uzmanların gerçek iş videolarını, vitrin profillerini ve müşteri değerlendirmelerini inceleyin.
• Şeffaf Talep & Teklif Karşılaştırma: Kişisel telefon numaranızı herkese açık paylaşmadan fotoğraflı iş talebi oluşturun, uzmanlardan gelen fiyat ve süre tekliflerini tek ekranda karşılaştırın.
• Onaylı Ödeme Akışı: Ödemen iş onaylanana kadar lisanslı ödeme kuruluşunda bekler. Uyuşmazlık durumunda iki taraf da fotoğraflı kanıt ekleyerek inceleme başlatabilir.
• Korumalı Mesajlaşma: İş kesinleşene kadar telefon numarası, e-posta ve IBAN bilgilerini otomatik maskeleyen güvenli uygulama içi sohbet ile iletişim kurun.
• Kolay Hesap ve Gizlilik Yönetimi: Yorum filtreleme, kullanıcı engelleme, içerik bildirme ve uygulama içinden (Profil → Ayarlar → Hesabımı sil) onay adımlı kalıcı hesap silme kontrollerine istediğiniz an erişin.
```

---

## 4. Görsel & Veri Güvenliği (Data Safety / App Privacy) Özet Tablosu

- **Hazır Pazarlama Görselleri (`store-assets/`, tamamı alfa kanalsız RGB PNG):**
  - Google Play Uygulama İkonu (`512×512`): `store-assets/google-play-icon-512.png`
  - Google Play Özellik Grafiği (`1024×500`): `store-assets/google-play-feature-graphic-1024x500.png`
  - Apple App Store İkonu (`1024×1024`): `store-assets/apple-app-store-icon-1024.png`
  - Google Play Telefon Ekran Görüntüleri (`5 adet • 1080×1920`): `store-assets/screenshots/android/` (`01_kesfet.png`, `02_talepler.png`, `03_isler.png`, `04_mesajlar.png`, `05_profil.png`)
  - Apple App Store 6.9" Ekran Görüntüleri (`5 adet • 1320×2868`): `store-assets/screenshots/ios-6.9/` (`01_kesfet.png`, `02_talepler.png`, `03_isler.png`, `04_mesajlar.png`, `05_profil.png`)
  - Apple App Store 6.7" Ekran Görüntüleri (`5 adet • 1290×2796`): `store-assets/screenshots/ios-6.7/` (`01_kesfet.png`, `02_talepler.png`, `03_isler.png`, `04_mesajlar.png`, `05_profil.png`)
- **Google Play Veri Güvenliği / Apple App Privacy Beyanı:**
  - *Ayrıntılı kaynak:* `docs/STORE_DATA_SAFETY.md` ve `flutter_app/ios/Runner/PrivacyInfo.xcprivacy`.
  - *Toplanan Veriler:* Ad/görünen ad, telefon numarası, hesap kimliği, açık hizmet/atölye adresi, usta kimlik doğrulama bilgileri ve belgeleri (isteğe bağlı başvuru), ödeme hesabı (IBAN) ve hizmet/ödeme geçmişi, uygulama içi özel mesajlar, fotoğraf/videolar ve kullanıcı içerikleri, bildirim belirteci, çökme verileri (kullanıcıyla bağlantılı). Hassas GPS konumu ve reklam kimliği toplanmaz.
  - *Veri Şifreleme:* Aktarım sırasında HTTPS/TLS ile şifrelenir.
  - *Hesap Silme:* Uygulama içi (`Profil → Ayarlar → Hesabımı sil`, onay kutulu) ve web (`https://ustanomi.com/legal/hesap-silme.html` — MR-E4 sonrası yayında) üzerinden sağlanır.
  - *Üçüncü Taraflarla Paylaşım / Reklam:* Veri satılmaz; reklam takibi (IDFA / AdID) yapılmaz.
