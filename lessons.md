# Dersler

- Scriptler üretilen parola/token'ı stdout'a basmaz.
- Ortam ayrımı olmayan projede güvenlik korumaları fail-closed kurulur (açık izin yoksa reddet).
- Dal birleştirince çakışmasız dosyalar da yan etki taşıyabilir: birleştirme sonrası tüm testler (flutter, php, node) koşulur, oturum/401 gibi ortak akışlar özellikle kontrol edilir.
- Yeni worktree'de `dart format`'tan önce `flutter pub get` çalıştır; paket ayarı yokken biçimleyici başka stille tüm dosyayı yeniden yazar.
- JSON API'de kullanıcı metnini HTML-escape edip geri düzenletme (her kayıtta `&amp;` büyür); girişte `<>` at, düz metin gönder.
- `build()` içinde erken `return` eklerken `ref.listen` çağrılarını onun üstünde bırak; yoksa o sırada gelen durum değişikliği kaçar.
- İki dal aynı adı (biri import, biri yerel `const`) eklerse git çakışma vermez ama modül SyntaxError ile hiç yüklenmez: birleştirme sonrası `node --check` ile panel betiklerini ayrıştır (testi var).
- PHP docblock içine cron satırı yazarken `*/10` kullanma (`*/` yorumu kapatır); dakikaları tek tek yaz.
- `schema.sql`'e ekleme yapınca boş bir veritabanına yükleyip dene; eksik `) ENGINE=...;` sonraki tüm tabloları düşürür.
- Push öncesi CI'ın aynısını çalıştır: `dart format --output=none --set-exit-if-changed lib test`. Master'a biçimsiz dosya girmişse PR'ın CI'ı da kalır; master'ı dala alıp dosyayı biçimle.
- MySQL `UPDATE ... SET a = a + 1, b = IF(a ...)` soldan sağa işler: ikinci ifadede `a` zaten artmıştır; `a + 1` yazma.
- Windows'ta PHP `escapeshellarg()` `%` karakterini boşluğa çevirir; komut metnini test ederken `%03d` gibi kalıpları birebir arama.
- Kaynak dosyanın metnini okuyan testte satır sonlarını LF'ye çevirerek karşılaştır; Windows checkout'unda CRLF yüzünden yalnız yerelde kalır.
- Bash heredoc içinde ters eğik çizgi yazma: kabuk kancası çift ters eğik çizgiyi teke indirebiliyor ve kaçışları gerçek karaktere çevirebiliyor. Betiği Write aracıyla dosyaya yaz ya da `chr()` kullan.
- Girişten sonra oturum yenilenir; testte giriş öncesi alınan CSRF belirteciyle POST atma, girişten sonra yeniden al.
- Yeni bir sunucu koruması eklerken (yönetici bekleme süresi, ödeme profili şartı, sahte ödeme kapısı izni) `tests/php_db` altındaki ilgili testleri de çalıştır; CI onları çalıştırmadığı için sessizce eskirler.
- `users` tablosuna benzersiz ya da kişisel bir sütun eklerken (kullanıcı adı, şehir) `includes/account-deletion.php` içindeki anonimleştirme sorgusuna da ekle; yoksa silinen hesap o değeri tutmaya devam eder.
- Yerel PHP'de `pdo_sqlite`, `fileinfo` ve `gd` kapalı: testleri `-d extension_dir=C:/Projeler/php-8.2/ext -d extension=pdo_sqlite -d extension=fileinfo` ile çalıştır; yoksa SQLite kullanan birim testleri sessizce atlanır.
