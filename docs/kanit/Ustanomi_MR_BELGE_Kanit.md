# Ustanomi · MR-BELGE Kanıt Raporu (Mağaza Belgeleri, Görseller ve Canlı Adres Teyidi)

- **Tarih:** 19.12.2026
- **Dal / Taban:** `ag/magaza-belge` (taban: `e0cbe48` / `codex/finans-admin`)
- **Kapsam:** `Ustanomi_Magaza_Ret_Kalkani.md` içindeki belge, mağaza metni, iş akışı ve ekran görüntüsü maddeleri (`MR-E2`, `MR-E3`, `MR-E5`, `MR-O2`, `MR-O5`, `MR-D5`, `MR-D7`) + açık takip notları (`MR-D3`, `MR-D6`).
- **Sınır:** Yalnız yerel commit; `git push`, PR, `master` merge, canlı web yayını ve mağaza yüklemesi **yapılmadı**. Kökteki eski Capacitor kodu (`android/`, `ios/`, `www/`) ve `ustanomi-web/` değiştirilmedi.

---

## 1. Kapatılan Maddeler

| Kod | Yapılan Değişiklik | Dosya(lar) |
|---|---|---|
| **MR-E3** | Yayın hattı `flutter_app/` ve `.github/workflows/store-upload.yml` (`workflow_dispatch`, `validate`/`internal`) olarak düzeltildi. `STORE_SUBMISSION_GUIDE.md` `[ESKİ / KULLANILMAZ — ARŞİV BELGESİ]` başlığıyla işaretlendi. `.github/workflows/build-mobile.yml` yalnız elle tetiklenen (`workflow_dispatch`) eski Capacitor debug APK işine çevrildi; `push` tetikleyicisi ve imzalı `.aab` (`ustanomi-android-release-aab`) yükleme adımları kaldırıldı. | `STORE_LISTING_TR.md` (§1), `STORE_SUBMISSION_GUIDE.md`, `.github/workflows/build-mobile.yml` |
| **MR-E5** | Üç zorunlu canlı URL salt okunur `GET` ile denendi; `HTTP 404` sonucu `STORE_LISTING_TR.md` §2 başlığına ve açıklama notuna işlendi (`Yayında • HTTP 200` ibaresi kaldırıldı). | `STORE_LISTING_TR.md` (§2) |
| **MR-O5** | PayTR yazılı teyidi gelene kadar mağaza üst verisinden ve `STORE_LISTING_TR.md` metinlerinden `PayTR` marka adı çıkarıldı ("ödeme kuruluşu" / "lisanslı ödeme kuruluşu"). Yasal belgelerdeki (`legal/*.html`) `PayTR` ifadeleri korundu (`legal_test.dart` gereği). | `subtitle.txt`, `short_description.txt`, `full_description.txt`, `description.txt`, `STORE_LISTING_TR.md` (§3) |
| **MR-D5** | Mağaza açıklamasındaki `"tek dokunuşla"` ifadesi `"(Profil → Ayarlar → Hesabımı sil) onay adımlı"` olarak güncellendi. `legal_texts.dart:151` adımları Ayarlar satırını içeren 4 adımlı gerçek akışa çevrildi ve `dart run tool/legal/gen_legal_html.dart` ile `legal/hesap-silme.html` yenilendi. | `full_description.txt`, `description.txt`, `STORE_LISTING_TR.md`, `flutter_app/lib/features/legal/legal_texts.dart`, `legal/hesap-silme.html` |
| **MR-O2** | İnceleme notlarında hatalı `"No real charge is made in the review build."` cümlesi kaldırıldı; yerinde verilen gerçek hizmet (Apple 3.1.3(e), uygulama içi satın alma yok) ve üretim API inceleme akışı yazıldı; silme yolu `Profil → Ayarlar → "Hesabımı sil"` + aktif işte `HTTP 409` engeli eklendi; yayın öncesi kontrole aktif Konya pilot içeriği ve 3 yasal adresin `HTTP 200` teyidi eklendi. | `docs/STORE_REVIEW_NOTES.md` |
| **MR-D7** | İnceleme telefonlarının (`USTANOMI_REVIEW_PHONES`, `USTANOMI_REVIEW_OTP`) kapatma sorumlusu (`Sami Bey`), kapanış tarihi (iki mağaza onayından sonra 24 saat içinde, en geç `02.01.2027`) ve kaldırma sonrası `401`/`400` doğrulama adımı eklendi. | `docs/STORE_REVIEW_NOTES.md` |
| **MR-E2** | Eski Capacitor / açık tema görsellerinin tamamı arşivlendi (`25` Android + `5` iOS 6.7" + `5` iOS 6.9" = `35` dosya → `store-assets/arsiv/`). Gerçek koyu tema Flutter ekranlarından Konya ve 4 pilot dikey verisiyle (hediye, jeton, ihale, mağaza, sepet, konum, `PayTR` marka adı yok) 5 yeni mağaza görseli (`01_kesfet.png`, `02_talepler.png`, `03_isler.png`, `04_mesajlar.png`, `05_profil.png`) Android, iOS 6.7" ve iOS 6.9" için üretildi ve alfa kanalsız 24-bit `RGB` PNG'ye dönüştürüldü. `explore_screen.dart` içindeki 3 chip `labelStyle` satırı tema font ailesini miras alacak şekilde düzeltildi (`Theme.of(context).textTheme.labelMedium?.copyWith(...)`). | `store-assets/arsiv/**`, `store-assets/screenshots/**`, `flutter_app/tool/store/gen_store_screenshots.dart`, `flutter_app/lib/features/explore/explore_screen.dart`, `STORE_LISTING_TR.md` (§4) |

### Açık Takip Notları (Tek Satır)
- **MR-D3:** `ustanomi-web/.well-known/assetlinks.json` dosyasına ikinci Play App Signing SHA-256 parmak izi ve Apple Team ID ile `apple-app-site-association` dosyası yayın öncesi eklenecek (bekliyor).
- **MR-D6:** `destek@ustanomi.com` ve `kvkk@ustanomi.com` posta kutularının aktif alım yaptığı mağaza gönderimi öncesi teyit edilecek (bekliyor).
- **Web yasal kopyası (`MR-E4` bağlantılı):** `ustanomi-web/` bu görevde dokunulmadan bırakıldı; `legal/hesap-silme.html` içindeki 4 adımlı güncelleme `MR-E4` şirket bilgileriyle birlikte `ustanomi-web/legal/hesap-silme.html` dosyasına eşitlenecek.

---

## 2. Canlı URL Denemesi (`MR-E5`, 19.12.2026)

Salt okunur `curl -sS -L -o /dev/null -w "%{http_code} %{url_effective} %{size_download}"`:

| Adres | HTTP | Boyut | Durum |
|---|---|---|---|
| `https://ustanomi.com/legal/gizlilik.html` | **`404`** | `1249 B` | Yayında değil (`W06-KOK` yalnız "Yakında" sayfasını sunuyor) |
| `https://ustanomi.com/legal/kullanim-kosullari.html` | **`404`** | `1249 B` | Yayında değil |
| `https://ustanomi.com/legal/hesap-silme.html` | **`404`** | `1249 B` | Yayında değil |

> Mağaza gönderimi öncesi `MR-E4` (şirket unvanı/adresi/e-posta) + tam web yayını onayı ile üç adresin de `HTTP 200` döndüğü yeniden doğrulanmalıdır.

---

## 3. Mağaza Metin Uzunlukları ve Uyum Kontrolü (`MR-O5`, `MR-D5`)

| Dosya | Uzunluk / Sınır | `PayTR` | `tek dokunuşla` |
|---|---|---|---|
| `flutter_app/ios/fastlane/metadata/tr/name.txt` | `8 / 30` | Yok | Yok |
| `flutter_app/android/fastlane/metadata/android/tr-TR/title.txt` | `8 / 30` | Yok | Yok |
| `flutter_app/ios/fastlane/metadata/tr/subtitle.txt` | **`29 / 30`** | Yok | Yok |
| `flutter_app/android/fastlane/metadata/android/tr-TR/short_description.txt` | **`76 / 80`** | Yok | Yok |
| `flutter_app/ios/fastlane/metadata/tr/keywords.txt` | **`95 / 100`** | Yok | Yok |
| `flutter_app/android/fastlane/metadata/android/tr-TR/full_description.txt` | **`1215 / 4000`** | Yok | Yok |
| `flutter_app/ios/fastlane/metadata/tr/description.txt` | **`1215 / 4000`** | Yok | Yok |

- Android `full_description.txt` == iOS `description.txt`: **`True`**

---

## 4. Yeni Mağaza Görselleri (`MR-E2`, tamamı alfa kanalsız `RGB` PNG)

Arşivlenen eski dosyalar: `store-assets/arsiv/android/` (`25`), `store-assets/arsiv/ios-6.7/` (`5`), `store-assets/arsiv/ios-6.9/` (`5`).

Üretilen yeni görseller (gerçek koyu tema Flutter ekranları — `gen_store_screenshots.dart` + Pillow `RGB` dönüşümü; tümü görsel olarak incelendi):

- **`store-assets/screenshots/android/` (`1080×1920`, `RGB`):**
  - `01_kesfet.png` — `1080×1920`, `RGB`, `194627 B`
  - `02_talepler.png` — `1080×1920`, `RGB`, `157936 B`
  - `03_isler.png` — `1080×1920`, `RGB`, `133286 B`
  - `04_mesajlar.png` — `1080×1920`, `RGB`, `122918 B`
  - `05_profil.png` — `1080×1920`, `RGB`, `135202 B`
- **`store-assets/screenshots/ios-6.7/` (`1290×2796`, `RGB`):**
  - `01_kesfet.png` — `1290×2796`, `RGB`, `313987 B`
  - `02_talepler.png` — `1290×2796`, `RGB`, `224824 B`
  - `03_isler.png` — `1290×2796`, `RGB`, `195905 B`
  - `04_mesajlar.png` — `1290×2796`, `RGB`, `135080 B`
  - `05_profil.png` — `1290×2796`, `RGB`, `506869 B`
- **`store-assets/screenshots/ios-6.9/` (`1320×2868`, `RGB`):**
  - `01_kesfet.png` — `1320×2868`, `RGB`, `317428 B`
  - `02_talepler.png` — `1320×2868`, `RGB`, `226446 B`
  - `03_isler.png` — `1320×2868`, `RGB`, `197066 B`
  - `04_mesajlar.png` — `1320×2868`, `RGB`, `136347 B`
  - `05_profil.png` — `1320×2868`, `RGB`, `559265 B`

---

## 5. Doğrulama Çıktıları

- **Hedefli testler** (`store_listing_compliance_test.dart`, `android_store_readiness_test.dart`, `ios_store_readiness_test.dart`, `legal_test.dart`): **`16 / 16 PASS`**
- **Tam Flutter test paketi** (`flutter test --no-pub -r compact`, `PUB_CACHE=C:\Projeler\.pub-cache`): **`782 / 782 PASS`**
- **`dart analyze`:** **`No issues found!`** (`0` hata, `0` uyarı, `0` info)
- **`biome check .`:** **`41 / 41 PASS`** (`0` hata)
- **`gitleaks detect --no-git -s . --redact`:** **`0` sızıntı** (`921.70 MB` tarandı)
- **Not:** `gen_store_screenshots.dart` içindeki 4 küçük `info` linti giderildi ve `dart analyze` yeniden `0 issues` ile doğrulandı.
