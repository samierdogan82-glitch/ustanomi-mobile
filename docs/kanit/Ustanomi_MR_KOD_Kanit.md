# MR-KOD · 19.12.2026 · `codex/magaza-kalkan` · taban `ag/d1912-b@1a552fa`
- **MR-E1** · `USTANOMI_GIFTS` kapalı ve açık 36/36. Ayarlar, doğrudan rota, profil, rozet, gönderim ve akış menüsü sınandı. SVG’ler `dart run tool/gift_art.dart` ile üretiliyor. Kapalı APK’da çizim yok.
- **Flutter** · [Analiz ve test çıktısı](MR_KOD_Flutter.txt) temiz analiz ve 782/782 PASS gösteriyor. Testlerde oturum deposu ve push hata iletileri gözlendi. İlk temiz derleme CupertinoIcons için uyardı.
- **PHP** · [Birim ve HTTP çıktısı](MR_KOD_PHP.txt) 92 dosya, 0 hata. Yerelde `age` yok, şifreleme turu SKIP. DB 33 PASS, 1 SKIP, ayrı G7 PASS. Akış ve profil HTTP yanıtlarında `giftLevel` ve jeton toplamları yok.
- **MR-O1/O4** · Veri beyanı ve plist eşleştirildi. 12 veri türü, 4 gerekçeli API ve üç yapılandırmada iPhone hedefi doğrulandı. Windows’ta iOS arşivi üretilmedi.
- **MR-O3/O6** · İmzalı Android işi yalnız `https://ustanomi.com` ve eksiksiz FCM istemci değerlerini kabul ediyor. Sunucu satırı release’de gizli. Apple ile Giriş kapalı, önkoşullar `docs/STORE_UPLOAD.md` içinde.
- **MR-D1/D2** · [APK izinleri, imza ve CI kontrolleri](MR_KOD_Android_CI.txt) eski depolama izinlerinin ve üç ABI’de Railway adresinin bulunmadığını gösteriyor. Biome 41 dosyada temiz.
- **MR-D4/D8** · Önceki G4 kodu 25 olduğu için `pubspec.yaml` sürümü `2.4.0+26`. Anahtarsız release reddedildi. Test APK’sı yalnız açık izinle Android Debug v2 imzalı. APK ve anahtarlar commit dışında.
- **Sınır** · Üretim FCM değerleri, mağaza imzası ve gerçek cihaz denenmedi. GitHub değişkeni, push, PR, dağıtım veya uzak sunucu işlemi yok.
