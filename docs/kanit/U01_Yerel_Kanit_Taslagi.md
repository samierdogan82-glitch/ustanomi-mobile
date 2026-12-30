# U01 Yerel Doğrulama ve Bağımsız Test Taslağı Kanıtı

**Tarih:** 2026-12-29  
**Proje:** 01 Ustanomi · İlk deneme U01 (çevrimdışı, dış ağsız, sentetik verilerle)  
**Aktif Kök:** `c:\IS_MERKEZI\02_PROJELER\ustanomi-wt-unified-rc1` (`ag/ustanomi-unified-rc1` @ `1e9adce`)  
**Sürüm:** `2.4.0+26` (`flutter_app/pubspec.yaml`), `applicationId = "com.ustanomi.app"`

---

## 1. İzin / Çalışma Kopyası Durumu ve Geri Dönüş Noktası

- **Durum:** Üretim kodunda değişiklik **YAPILMADI** (izinli bağımsız test taslağı ile ilerlendi).
- **Neden:** `ustanomi-wt-unified-rc1` çalışma ağacında önceki `UST-150` ve `Oturum 1–25` çalışmalarından kalan ~100 adet değiştirilmiş/izlenmeyen dosya bulunmaktadır (temiz çalışma kopyası değil). `ustanomi-wt-ag-001` (`cce926b`) ve `ustanomi-mobile` (`f7acc4b`, ZIP içerir) da kirli olup `Ustanomi\USTANOMI_GPT6.3_GELISTIRME` salt-okunur referans/paket kaynağıdır (`AGENTS.md` ile değiştirilmesi yasaktır). Git yazımı (`commit`, `worktree add`, `stash`, `checkout`, `push`, `merge`) yasak olduğundan ayrı ve temiz yeni bir worktree açılmamış, mevcut kullanıcı işi korunmuştur.
- **Geri Dönüş Noktası:** Mevcut tüm üretim dosyaları, `083` sohbeti, `B` taslağı (`UstanomiTokens`), SVG varlıkları, `DURUM.md`, `UST150_DURUM.md`, ZIP dosyaları ve eski raporlar **hiç değiştirilmeden** korunmuştur. Eklenen yalnız 2 yeni bağımsız dosyadır:
  - `flutter_app/test/u01_independent_draft_test.dart`
  - `docs/kanit/U01_Yerel_Kanit_Taslagi.md`

---

## 2. `00_DURUM` / `05_DEVAM` Eşdeğerleri ve Güncel Fark

- Diskte birebir `00_DURUM` / `05_DEVAM` adlı dosyalar yoktur; güncel eşdeğerleri:
  - `DURUM.md` & `DURUM_ide_tampon_20261226_1501.md` (Oturum 1–25, `run-isolated-mysql-gate.ps1` ve `podman-isolated-gate-draft.ps1` `exit 2` ile kapalı)
  - `ustanomi-wt-unified-rc1/UST150_DURUM.md` (`001–097` ekran ve test kayıtları, `098–150` sırada)
  - `Ustanomi/USTANOMI_GPT6.3_GELISTIRME/KOMUTA_MERKEZI.md` (`G2..FP-ADMIN/G4` kayıtları)
- **Fark:** Diskteki dosyalar raporlanan durumla uyumludur; ek olarak yalnızca `u01_independent_draft_test.dart` ve bu kanıt taslağı eklenmiştir.

---

## 3. `USTANOMI_GPT6.3_GELISTIRME` Aday Doğrulaması

| Alan | Beklenen / Kayıt | Gözlenen | Sonuç |
|---|---|---|---|
| Uygulama Kimliği | `com.ustanomi.app`, `2.4.0+26` | `build.gradle.kts:44` `com.ustanomi.app`, `pubspec.yaml:4` `2.4.0+26` | **Doğrulandı** |
| Giriş | OTP akışı mevcut | `otp_login_screen.dart` mevcut (`f7acc4b` sürümü) | **Doğrulandı (eski hat)** |
| İş | İş listesi ve escrow kayıtları | `jobs_screen.dart` ve `KOMUTA_MERKEZI.md` mevcut; ancak `083` (`messages_preview_screens.dart`) bu adayda yok (`False`) | **Ayrım doğrulandı** |
| Tasarım & SVG | `MARKA.md`, `Ekran_Dizini.txt`, SVG hash uyumu | `ustanomi-logo.svg` (`B3C1360D...`), `ustanomi-logo-acik.svg` (`1EA83737...`), `ustanomi-simge-aday.svg` (`8E7D6B6F...`) `ustanomi-wt-unified-rc1` ile birebir aynı SHA-256 | **Doğrulandı** |

---

## 4. Kontrollerin Ayrımı (Gerçek Uygulama / Statik Kontrol / Sentetik Test / Çalıştırılmadı)

| Tür | Kontrol Adı | Çıkış Kodu | Beklenen | Gözlenen |
|---|---|---|---|---|
| **Gerçek Uygulama** | Üretim `lib/` değişikliği (`023`, `U01-N1`, `U01-H1`) | — | Temiz ayrı çalışma kopyasında uygulanır | **Yapılmadı** (temiz kopya yok, Git yazımı yasak; üretim korundu) |
| **Statik Kontrol** | `php -l` (7 çekirdek PHP uç noktası) | `0` | 0 sözdizimi hatası | 7/7 dosya `No syntax errors detected` |
| **Statik Kontrol** | `Get-FileHash` SVG eşleşmesi (3 SVG) | `0` | `USTANOMI_GPT6.3_GELISTIRME` ile birebir hash | 3/3 SVG hash eşleşti |
| **Statik Kontrol** | `dart analyze test/u01_independent_draft_test.dart` | `0` | 0 hata/uyarı | `No issues found!` (`ANALYZE_RC=0`; önceki 6 dosyalı `flutter analyze` `task-166` >60s nedeniyle iptal edildiği için tam paket çalıştırılmadı) |
| **Sentetik Test** | Mevcut Flutter paketi (8 dosya: `duet54_chat_safety_test.dart`, `motion_test.dart`, `theme_mode_test.dart`, `video_pool_test.dart`, `explore_test.dart`, `explore_filters_test.dart`, `otp_login_screen_test.dart`, `ustanomi_domain_test.dart`) | `0` | Tüm mevcut testler geçer | **78/78 PASS** |
| **Sentetik Test** | Mevcut PHP birim testleri (`feature_flags_test.php`, `leads_test.php`, `otp_lockout_test.php`, `admin_money_test.php`, `checkout_consent_test.php`, `offer_versions_test.php`, `profession_catalog_parity_test.php`) | `0` | DB gerektirmeyen testler geçer | **7/7 dosya PASS** |
| **Sentetik Test** | `flutter test --no-pub -r expanded test/u01_independent_draft_test.dart` | `0` | `023` mevcut davranış + `T01/T08`, `GD-01–06`, `U01-N1`, `U01-H1`, `U02–U06` taslak kontrolleri geçer | **13/13 PASS** |
| **Çalıştırılmadı** | İzole MySQL / Podman DB testleri (`run-isolated-mysql-gate.ps1`, `podman-isolated-gate-draft.ps1`) | `exit 2` (kapalı) | Yalıtılmış DB testi | Kapalı aşama (`exit 2`), dış ağ yok; çalıştırılmadı |
| **Çalıştırılmadı** | Android AAB imzalama / iOS `.ipa` / gerçek cihaz / Chrome e2e / canlı API | — | Bu görev kapsamı dışı | Çalıştırılmadı |

---

## 5. Tespit Edilen Eksikler ve `U02–U06` Test Eşleştirmesi

- **`023` Uzman Kartı (`explore_screen.dart`):** Mevcut davranış kaydedildi (`ExploreScreen` -> `explore-card-syn-1..4`, `Emre Yılmaz`, `Marangoz`, `4,9`, `/pro/emre.marangoz` geçişi). Ancak tema, durum etiketi ve azaltılmış hareketi varsayılan kapalı bir anahtarla bağlayan üretim kodu **henüz yok** (yalnız `u01_independent_draft_test.dart` içinde taslak sözleşme doğrulandı).
- **`U01-N1` (Tek dokunuşta bir kez):** `explore_screen.dart` (`pickArea`, `_openFilterSheet`, `explore-card-...` `onTap`) ve `pro_profile_screen.dart` (`pro-quote-cta`) üzerinde eşzamanlı açılma/çift dokunuş kilidi üretim kodunda **eksik**.
- **`U01-H1` (Bağlantı kaybında video):** `!isInitialized && hasError` durumunda kapak + `Tekrar dene` çıkıyor (not: `TextButton` dokunuşu `GestureDetector(onDoubleTap)` disambiguasyonunu bekliyor); ancak `isInitialized == true && hasError == true` (oynatma sırası bağlantı kaybı) durumunda `feed_screen.dart:630` `ready = c != null && c.value.isInitialized` nedeniyle video durup kapak/tekrar ekranına **düşmüyor** (`!c.value.hasError` eksik).
- **`U02` (Hatalı OTP ve aynı işe dönüş):** `otp_login_screen_test.dart`, `login_mode_test.dart` ve `u01_independent_draft_test.dart` mevcut; **eksik:** `GoRouter` üzerinde hatalı OTP -> yeniden doğru OTP ile `/requests/new?proUserId=...` taslak alanlarının birebir korunduğunu kanıtlayan widget e2e testi.
- **`U03` (Tek talep ve revizyon):** `offer_versions_test.dart`, `direct_hire_test.dart` mevcut; **eksik:** hedefli tek talepte (`targetProUserId`) revizyon öneri/kabul/red sırasında yeni talep açılmadığını uçtan uca UI'da sınayan test.
- **`U04` (Konum izni):** `AndroidManifest.xml` ve `Info.plist` konum izni istemediği doğrulandı (yalnız `AreaPicker` il/ilçe seçimi var); **eksik:** ileride GPS/konum izni eklenirse izin reddi + kalıcı red + il/ilçe fallback widget testleri.
- **`U05` (Tutar teyidi — `%12` sabitleme yok):** Sunucu `admin_escrow_fee_bps_at()` dinamik oran destekliyor (`admin_money_test.php` PASS); **eksik/hata:** Flutter `UstanomiDomain.platformCommissionBps = 1200` ve `pro_offer_screen.dart:1555` / `offers_screen.dart:1160` metinlerinde `%12` sabitlenmiş durumda; dinamik komisyon oranını test eden widget testi eksik.
- **`U06` (Konya pilotu):** `areas.dart` (`Selçuklu`, `Meram`, `Karatay`), `professions.dart` (`kPilotProfessions`) ve `profession_catalog_parity_test.php` mevcut; **eksik:** Konya 3 pilot ilçe + 4 dikey için ilçe dışı `PILOT_SCOPE` reddi ve `SearchBar` + `AreaPicker` UI uçtan uca entegrasyon testi.

---

## 6. Sonraki İş

1. Kullanıcı tarafından temiz, ayrı ve yetkili bir çalışma kopyası / dal ayrıldığında:
   - `023` kartına varsayılan kapalı (`false`) tema + durum etiketi + azaltılmış hareket anahtarı bağlamak,
   - `U01-N1` tek-dokunuş kilitlerini (`ilçe`, `filtre`, `konum`, `profil`, `teklif`) eklemek,
   - `U01-H1` `feed_screen.dart:630` hata koşuluna (`!c.value.hasError`) ve retry izolasyonuna düzeltme uygulamak,
   - `U05` için sabit `%12` yerine sunucu/sözleşme oranını bağlayıp `U02–U06` eksik testlerini eklemek.
