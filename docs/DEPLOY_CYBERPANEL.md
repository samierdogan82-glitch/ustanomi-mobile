# ustanomi.com — CyberPanel (OpenLiteSpeed) kurulumu

Web kökü = depo kökü: `api/`, `admin/`, `uploads/` doğrudan; statik uygulama `www/` kökten
servis edilir (`.htaccess`, yalnızca rewrite kuralları — OpenLiteSpeed uyumlu).
`includes/`, `database/`, `tests/` vb. dışarıya kapalıdır.

## 1. DNS (alan adı kayıt firmasında)
`@` ve `www` için **A kaydı = VPS IP'si** (CyberPanel'in kendi DNS'ini kullanmak zorunlu değil).
Yayılma 5 dk – 24 sa. Kontrol: `nslookup ustanomi.com 1.1.1.1`.

## 2. CyberPanel hazırlığı (bir kez)
1. **Websites → Create Website:** Domain `ustanomi.com`, PHP **8.2**, SSL kutusunu işaretleyin.
   CyberPanel `/home/ustanomi.com/public_html` ve bir sistem kullanıcısı oluşturur.
2. **Websites → List → Manage → PHP Extensions** (ya da Server → PHP → Install Extensions,
   lsphp82): `pdo_mysql`, `fileinfo`, `mbstring`, `opcache` kurulu olsun.
3. **Databases → Create Database:** site `ustanomi.com`, bir DB adı ve kullanıcı seçin.
   Şifreyi panel üretir; yalnızca aşağıdaki dosyaya yazın.
4. **File Manager** (ustanomi.com) ile `public_html`'in bir **üstüne**, yani `/home/ustanomi.com/`
   içine `ustanomi.env` dosyası oluşturun:
   ```
   DB_HOST=localhost
   DB_PORT=3306
   DB_NAME=usta_db
   DB_USER=usta_user
   DB_PASS=panelin-urettigi-sifre
   PUBLIC_BASE_URL=https://ustanomi.com
   # Mağaza incelemesi (isteğe bağlı, bkz. docs/STORE_REVIEW_NOTES.md)
   USTANOMI_REVIEW_PHONES=+905550000001,+905550000002
   USTANOMI_REVIEW_OTP=degistir-6-hane
   # Usta IBAN'larını şifreleyen AES-256-GCM anahtarı (zorunlu; yoksa ödeme bilgisi kaydı 503 verir).
   # Üretmek için: php -r 'echo base64_encode(random_bytes(32)), PHP_EOL;'  (ya da: openssl rand -base64 32)
   # Anahtarı değiştirmek eski kayıtları okunamaz yapar; yedekleyin.
   USTANOMI_PAYOUT_KEY=base64-32-bayt-anahtar
   # OTP SMS sağlayıcısı (includes/sms/). Tanımsızsa FakeSender kullanılır
   # (hiçbir SMS gönderilmez) — bu yüzden varsayılan olarak hiçbir ortam
   # yanlışlıkla gerçek SMS göndermez. Hesap/sender ID onayı sonrası:
   USTANOMI_SMS_PROVIDER=netgsm
   NETGSM_USERCODE=...
   NETGSM_PASSWORD=...
   NETGSM_SENDER_ID=...
   # veya USTANOMI_SMS_PROVIDER=iletimerkezi ile:
   # ILETIMERKEZI_API_KEY=...
   # ILETIMERKEZI_API_HASH=...
   # ILETIMERKEZI_SENDER_ID=...
   # Ödeme sağlayıcısı (includes/payments/). Gerçek bir sağlayıcı (iyzico/PayTR)
   # henüz implement edilmedi; USTANOMI_PAYMENT_PROVIDER + ilgili *Gateway
   # sınıfı eklenince kullanılır. Production'da ALLOW_FAKE_GATEWAY
   # ayarlanmamalıdır. Gerçek ödeme sağlayıcısı implement edilene kadar
   # checkout bilinçli olarak 503 döner.
   ESCROW_WEBHOOK_SECRET=degistir-webhook-hmac-sirri
   # Apple ile giriş (api/apple_login.php). Uygulamanın bundle ID'si; tanımsızsa
   # uç 503 döner (fail-closed). Uygulama da USTANOMI_APPLE_SIGNIN=true ile derlenmeli.
   APPLE_CLIENT_ID=com.ustanomi.app
   ```
5. **Security → Secure SSH:** "Add Keys" ile dağıtım açık anahtarını (`ssh-ed25519 …`) ekleyin.
   SSH portu değiştirildiyse (varsayılan 22) notunu alın. **Security → Firewall**'da port açık olsun.
6. **Manage SSL → Issue SSL** (Let's Encrypt), DNS yayıldıktan sonra. Create Website'ta SSL
   işaretlendiyse çoğu zaman otomatik olur.
7. **Websites → Manage → Rewrite Rules** boş kalsın; kurallar depodaki `.htaccess`'ten gelir.
   (OpenLiteSpeed, vhost'ta `.htaccess` okuması açık olduğunda bunu otomatik uygular;
   CyberPanel'de varsayılan açıktır.)

## 3. İlk kurulum (SSH, root ile)
```
ssh -i C:/Projeler/.ssh/ustanomi_cpanel -p <port> root@<vps-ip>
curl -fsSL https://raw.githubusercontent.com/samierdogan82-glitch/ustanomi-mobile/master/scripts/server-deploy.sh | SITE=ustanomi.com bash -s master
```
Betik: depoyu `public_html`'e klonlar, `uploads/` klasörlerini açar, dosya sahipliğini site
kullanıcısına verir (lsphp o kullanıcıyla çalışır), `ustanomi.env`'i kontrol eder,
`scripts/migrate.php` ile veritabanını kurar (boş DB → `schema.sql`; sonra yalnızca yeni
`database/migrations/*.sql`), DB bağlantısını test eder.

## 4. Güncelleme
```
SITE=ustanomi.com bash /home/ustanomi.com/public_html/scripts/server-deploy.sh master
```
Kod değişince OpenLiteSpeed'i yeniden başlatmak gerekmez; PHP opcache için
`systemctl restart lsws` yalnızca büyük sürüm geçişlerinde.

## 5. Doğrulama
- `https://ustanomi.com/api/talent_feed.php` → `{"status":"ok","talents":[]}`
- `https://ustanomi.com/api/csrf.php` → CSRF anahtarı
- `https://ustanomi.com/includes/` ve `/database/schema.sql` → **403**
- `https://ustanomi.com/admin/login.html` → panel girişi
- Uygulama: `flutter run --dart-define=USTANOMI_API_BASE=https://ustanomi.com`

## İlk yönetici
`admin_users` tablosu boştur. **Siz** kendi SSH oturumunuzda çalıştırın; komut tek seferlik geçici
şifreyi ve TOTP kurulum adresini yazar, çıktıyı kimseyle (benimle de) paylaşmayın:
```
cd /home/ustanomi.com/public_html && /usr/local/lsws/lsphp82/bin/php scripts/create-super-admin.php "siz@ustanomi.com" "Ad Soyad"
```
Sonra `https://ustanomi.com/admin/login.html` → giriş → şifreyi değiştirin.

## Notlar
- Yükleme sınırı: `.user.ini` 100 MB ister; ayrıca CyberPanel → PHP → Edit PHP Configs
  (lsphp82) içinde `upload_max_filesize=100M`, `post_max_size=105M` ayarlayın; OpenLiteSpeed
  vhost'unda da `maxReqBodySize` 100M'den küçükse WebAdmin'den yükseltin.
- `uploads/` altındaki dosyalar rastgele adlıdır; `.htaccess` orada script çalıştırmayı engeller.
- Saat dilimi: PHP ve MySQL oturumu UTC; istemci yerel saate çevirir.
