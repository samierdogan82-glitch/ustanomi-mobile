# M1 · Yerel test günlüğü · 30.12.2026

Taban ag/ustanomi-unified-rc1 1e9adce, hedef codex/ust150-bildirim. Bu dosyadaki komutlar **yalnız bağımsız kopyada**, var olan yerel araç ve önbellekle çalıştı. Canlı ortam, harici SMS, ödeme, dağıtım ve kurulum kullanılmadı.

| Denetim | Komut ve kapsam | Sonuç |
|---|---|---|
| PHP 8.2 | php -l ile yedi değişen PHP dosyası. tests/php/*_test.php dosya başına ayrı php -d extension=pdo_sqlite -d extension=gd -d extension=exif -d extension=fileinfo ve kopyaya özel sys_temp_dir | 7 sözdizimi, 94 dosya geçti. content_report_test.php 33 kontrol |
| E2E | python -X utf8 tests/e2e/isolated.py --mysql-bin C:\Projeler\mysql-8.0.46-winx64\bin --php C:\Projeler\php-8.2\php.exe --scenario SENARYO | Her koşuda yeni geçici MySQL, loopback PHP, rastgele oturum, sahte ödeme/SMS. Kod ve testler kopyadan çalışır |
| report_receipt | Gerçek HTTP, iki PHP süreci, iki oturum, üç hesap ve sentetik yönetici oturumları | Son koşu 46 PASS, çıkış 0. Toplama ortak profil kontrolleri dahil |
| pilot | Teklif revizyonu, takvim, çifte ödeme yarışı, K3, medya ve mevcut pilot kontrolleri | Son iki koşu 374 ve 374 PASS, çıkış 0 |
| checkout_refund, appointment, job_completion, payments | Aynı geçici çalıştırıcı, ayrı veritabanları | 55, 66, 46, 100 PASS, tüm çıkışlar 0 |
| Flutter | flutter_app altında flutter test --no-pub -r expanded | 858/858 geçti. RC1’e uyarlanan beş K3 testi dahil. |
| K3 aktarımı | flutter test --no-pub -r expanded build/k3_services_test.dart | Eski d2f2fc8 4/5. RC1 için ayrı güncel dosya test/k3_services_test.dart. [Gerekçe](KAYNAK.md) |
| Statik analiz | dart format ve dart analyze, değişen yedi Dart dosyası | Sorun bulunmadı |
| Görsel | UST_RENDER_FONT yerel TTF yolu, flutter test --no-pub --update-goldens -r expanded tool/render_receipt_test.dart | 1/1 geçti. [135](135.png) · [136](136.png) · [numarayla takip](136-takip.png) |
| Node ve Biome | node --test 'tests/*.test.mjs' ve biome check . | İzole dizinde sharp eksikti. Kurulum yapılmadı. [Yeniden çalıştırma](node-yerel.ps1) ile -MobileRoot parametresi üzerinden yalnız sharp mevcut kopyadan çözüldü, 75/75 geçti. Biome 41 dosya temiz |
| Paket | git diff --cached --check, gitleaks git --staged --redact --no-banner, git apply --check ile üç bağımsız yama | Boşluk ve sır denetimleri temiz. 27 dosya, 3 yama. Kayıtlı HEAD için ayrı geçici indeks üzerinde uygulanabilirlik denetimi. |

## Bulgular ve tekrar
- Başlangıç pilotu T10'da 264 PASS sonrası durdu. HEAD arşivinden değişmemiş kontrol kopyasında aynı sonuç. Ayrı tanı koşusunda iki checkout 429, liste 200, kazanan 0. api/checkout.php satır 25, müşteri başına 20/60 sn. İlk ayrımdan sonra 358 PASS ile K3 atölye adımında 429 gözlendi. Artık T10 iki ayrı sunucu süreci ve aynı ikinci müşteriyle, K3 atölye de ikinci müşteriyle çalışıyor. Kota ve finans üretim kodu değişmedi. Sayaç sıfırlanmadı.
- Bildirim E2E ilk denemede ortak sentetik yönetici verisinin yerel id değişkenini değiştirmesiyle 409 aldı. Test artık kayıt numarasını ayrı tutuyor. Geçen senaryo kimlik/CSRF, öz bildirim, bozuk tür, iş itirazı, iki oturum, tekrar, üçüncü kişi, 404 eşitliği, karar izni, yeniden açma, yaptırım gizliliği ve finans kaydı oluşmamasını kontrol ediyor.
- Widget testlerinde 320×568 ve yüzde 200 metin, alındı, tekrar, açıklama, 429, 404, hatalı yanıt, sonuç değişimi ve geri akışı var. İlk görselde düğme yazı tipi ve kartın dokunma etkisi sorunları düzeltildi. K3 haricinde ilk tam koşu 853 testti. Test ortamındaki oturum deposu ve push uyarıları gerçek cihaz kanıtı sayılmadı.
- Flutter bağımlılıkları aynı pubspec.yaml özeti olan eski mobil kopyanın package_config.json ve package_graph.json dosyalarından, mevcut yerel önbellekle kullanıldı. AG'nin bekleyen varlık ve tema değişiklikleri kopyalanmadı. İki sayfanın Chrome, Android/iOS, ekran okuyucu, klavye, tam oturum geçişi ve yük testi açık. Flutter widget testinde API taklidi, PHP uçtan uca testinde gerçek yerel HTTP kullanıldı. Flutter → PHP tek süreç zinciri denenmedi.
- [Entegrasyon sırası](DEVIR.md) · [Sözleşme](SOZLESME.md) · [150 eşleme](UST150.csv) · [Kaynak ve yazarlık](KAYNAK.md) · [Dosyalar](DOSYALAR.csv)
