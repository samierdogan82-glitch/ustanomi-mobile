# ustanomi.com — cPanel'e kurulum

Web kökü = depo kökü. `api/`, `admin/`, `uploads/` doğrudan; statik uygulama `www/` kökten
servis edilir (`.htaccess`). `includes/`, `database/`, `tests/` vb. dışarıya kapalıdır.

## 1. DNS (alan adı kayıt firmasında)
İki yoldan biri:
- **Nameserver:** Hosting'in karşılama e-postasındaki NS kayıtlarını (örn. `ns1.…`, `ns2.…`)
  alan adının nameserver'ları olarak girin. Tüm DNS yönetimi cPanel'e geçer.
- **A kaydı:** Alan adının DNS'inde `@` ve `www` için A kaydı = sunucu IP'si.
Yayılma 5 dk – 24 sa sürebilir. Kontrol: `nslookup ustanomi.com 1.1.1.1`.

## 2. cPanel hazırlığı (bir kez)
1. **MultiPHP Manager:** ustanomi.com için PHP **8.2** (8.3 de olur). Gerekli uzantılar:
   `pdo_mysql`, `fileinfo`, `mbstring`, `json`, `openssl` (genelde açık).
2. **MySQL Database Wizard:** veritabanı + kullanıcı oluşturun, kullanıcıya **ALL PRIVILEGES**.
   Adlar `cpanelkullanici_ustanomi` biçiminde olur.
3. **File Manager:** ev dizininde (public_html'in bir üstünde) `ustanomi.env` dosyası oluşturun:
   ```
   DB_HOST=localhost
   DB_PORT=3306
   DB_NAME=cpanelkullanici_ustanomi
   DB_USER=cpanelkullanici_ustanomi
   DB_PASS=buraya-veritabani-sifresi
   PUBLIC_BASE_URL=https://ustanomi.com
   ```
   Şifreyi yalnızca bu dosyaya yazın; dosya web kökünün dışındadır ve 600 izinli olmalıdır.
4. **SSH Access → Manage SSH Keys → Import Key:** dağıtım anahtarını (ekibin verdiği
   `ssh-ed25519 …` satırı) yapıştırın, ardından **Manage → Authorize**.
   (Hosting SSH'ı kapalıysa destekten açtırın; port genelde 22 veya 2222'dir.)
5. **SSL/TLS Status:** DNS yayıldıktan sonra **Run AutoSSL** (Let's Encrypt).

## 3. İlk kurulum (SSH ile)
```
ssh -i C:/Projeler/.ssh/ustanomi_cpanel -p <port> <cpanel-kullanici>@<sunucu>
curl -fsSL https://raw.githubusercontent.com/samierdogan82-glitch/ustanomi-mobile/master/scripts/server-deploy.sh | bash -s master
```
Betik: depoyu `public_html`'e klonlar, `uploads/` klasörlerini açar, `ustanomi.env`'i kontrol eder,
`php scripts/migrate.php` ile veritabanını kurar (boş DB → `schema.sql`; sonraki
çalıştırmalarda yalnızca yeni `database/migrations/*.sql`), sonra DB'ye bağlanıp kullanıcı
sayısını yazar.

## 4. Güncelleme
```
bash ~/public_html/scripts/server-deploy.sh master
```

## 5. Doğrulama
- `https://ustanomi.com/api/talent_feed.php` → `{"status":"ok","talents":[...]}` (boşsa `[]`)
- `https://ustanomi.com/api/csrf.php` → CSRF anahtarı döner
- `https://ustanomi.com/includes/` → **403** olmalı
- `https://ustanomi.com/admin/` → yönetim paneli girişi
- Uygulama: `flutter run --dart-define=USTANOMI_API_BASE=https://ustanomi.com`

## İlk yönetici
`admin_users` tablosu boştur. **Siz** cPanel → Terminal'de (ya da kendi SSH oturumunuzda) çalıştırın;
komut tek seferlik geçici şifreyi ve TOTP (Google Authenticator) kurulum adresini ekrana yazar,
bu çıktıyı kimseyle (benimle de) paylaşmayın:
```
cd ~/public_html && php scripts/create-super-admin.php "siz@ustanomi.com" "Ad Soyad"
```
Sonra `https://ustanomi.com/admin/login.html` → giriş → şifreyi değiştirin.

## Notlar
- Yüklemeler `uploads/` altında, rastgele adlarla; `.htaccess` orada script çalıştırmayı engeller.
- `.user.ini` 100 MB yükleme sınırını açar; panel "MultiPHP INI Editor" bunu ezebilir.
- Saat dilimi: PHP ve MySQL oturumu UTC'dir; istemci yerel saate çevirir.
