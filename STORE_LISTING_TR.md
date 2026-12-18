# Ustanomi — Google Play & Apple App Store Mağaza Yayın Paketi

Bu dosya Google Play Console ve Apple App Store Connect formlarını dakikalar içinde eksiksiz doldurabilmeniz için hazırlanmıştır.

---

## 1. İmzalı Google Play AAB Üretimi İçin GitHub Secrets Ayarı (Tamamlandı ✓)

4 imzalama anahtarı (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) GitHub repo Secrets bölümüne eklendi ve GitHub Actions **Run `44918438097`** ile üretilen **Google Play imzalı `.aab`** paketi `jarsigner -verify` (`CN=Ustanomi`) ile doğrulandı.

- Secret Adresi: `https://github.com/samierdogan82-glitch/ustanomi-mobile/settings/secrets/actions`
- Yerel Şifreli Yedek: Repo dışındaki `ustanomi_signing_private\ustanomi-upload.keystore` ve `dist-signed\app-release.aab`
- Yeni sürüm derlemek için GitHub Actions sekmesinden **"Build Ustanomi Android & iOS"** iş akışını **Run workflow** ile tetikleyebilirsiniz.

> **Önemli:** `ustanomi-upload.keystore` dosyasını mutlaka güvenli bir yerde (örneğin şifreli Google Drive / parola yöneticisi) yedekleyin. Google Play güncellemeleri için gelecekte de aynı upload anahtarı gerekir.

---

## 2. Zorunlu Canlı Mağaza Bağlantıları (Yayında • HTTP 200)

| Mağaza Alanı | Canlı URL |
| :--- | :--- |
| **Gizlilik Politikası (Privacy Policy URL)** | `https://ustanomi.com/legal/gizlilik.html` |
| **Kullanım Koşulları (Terms of Use URL)** | `https://ustanomi.com/legal/kullanim-kosullari.html` |
| **Hesap Silme URL'si (Google Play Data Safety & Apple 5.1.1)** | `https://ustanomi.com/legal/hesap-silme.html` |
| **Destek / İletişim E-Postası** | `destek@ustanomi.com` |
| **Package Name / Bundle ID** | `com.ustanomi.app` |

---

## 3. Google Play & App Store Hazır Türkçe Metinler

- **Uygulama Adı (App Name — 30 krk):**
  `Ustanomi`

- **Google Play Kısa Açıklama (Short Description — 67/80 krk):**
  `Teklifleri karşılaştır. Ödemen iş onaylanana kadar PayTR'de bekler.`

- **Apple App Store Alt Başlık (Subtitle — 28/30 krk):**
  `PayTR'de onay bekleyen ödeme`

- **Apple App Store Anahtar Kelimeler (Keywords — 100 krk sınırı):**
  `usta,mobilya,iç mimar,tadilat,dekorasyon,klima,kombi,oto detailing,seramik kaplama,konya,teklif`

- **Tam Açıklama (Full Description — Google Play & App Store):**
```text
Ustanomi ev ve araç sahiplerini, işletmeleri ve doğrulanmış uzmanları güvenli bir keşif, teklif ve iş takibi platformunda buluşturur.

Konya'da Selçuklu, Meram ve Karatay'da öne çıkan hizmetleri keşfedin.

ÖNE ÇIKAN ÖZELLİKLER:
• Gerçek Uygulama Videoları & Hikâyeler: Özel Mobilya & İç Mimari, Tadilat & Dekorasyon, Klima & İklimlendirme ve Oto Detailing & Kaplama alanlarında çalışan uzmanların gerçek iş videolarını, vitrin profillerini ve müşteri değerlendirmelerini inceleyin.
• Şeffaf Talep & Teklif Karşılaştırma: Kişisel telefon numaranızı herkese açık paylaşmadan fotoğraflı iş talebi oluşturun, uzmanlardan gelen fiyat ve süre tekliflerini tek ekranda karşılaştırın.
• Ödemen iş onaylanana kadar PayTR'de bekler. Uyuşmazlık durumunda iki taraf da fotoğraflı kanıt ekleyerek inceleme başlatabilir.
• Korumalı Mesajlaşma: İş kesinleşene kadar telefon numarası, e-posta ve IBAN bilgilerini otomatik maskeleyen güvenli uygulama içi sohbet ile iletişim kurun.
• Kolay Hesap ve Gizlilik Yönetimi: Yorum filtreleme, kullanıcı engelleme, içerik bildirme ve uygulama içinden tek dokunuşla kalıcı hesap silme kontrollerine istediğiniz an erişin.
```

---

## 4. Görsel & Veri Güvenliği (Data Safety / App Privacy) Özet Tablosu

- **Hazır Pazarlama Görselleri (`store-assets/`, tamamı alfa kanalsız RGB PNG):**
  - Google Play Uygulama İkonu (`512×512`): `store-assets/google-play-icon-512.png`
  - Google Play Özellik Grafiği (`1024×500`): `store-assets/google-play-feature-graphic-1024x500.png`
  - Apple App Store İkonu (`1024×1024`): `store-assets/apple-app-store-icon-1024.png`
  - Google Play Telefon Ekran Görüntüleri (`5 adet • 1080×1920`): `store-assets/screenshots/android/` (`01_kesfet.png` – `05_profil.png`)
  - Apple App Store 6.9" Ekran Görüntüleri (`5 adet • 1320×2868`): `store-assets/screenshots/ios-6.9/` (`01_kesfet.png` – `05_profil.png`)
  - Apple App Store 6.7" Ekran Görüntüleri (`5 adet • 1290×2796`): `store-assets/screenshots/ios-6.7/` (`01_kesfet.png` – `05_profil.png`)
- **Google Play Veri Güvenliği / Apple App Privacy Beyanı:**
  - *Toplanan Veriler:* Ad soyad, telefon numarası, kullanıcı fotoğraf/videoları ve uzman doğrulama belgeleri (isteğe bağlı yükleme), usta ödeme IBAN bilgisi. Hassas GPS konumu toplanmaz.
  - *Veri Şifreleme:* Aktarım sırasında HTTPS/TLS ile şifrelenir.
  - *Hesap Silme:* Uygulama içi ve web (`https://ustanomi.com/legal/hesap-silme.html`) üzerinden sağlanır.
  - *Üçüncü Taraflarla Paylaşım / Reklam:* Veri satılmaz; reklam takibi (IDFA / AdID) yapılmaz.
