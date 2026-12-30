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
   lsphp82): `pdo_mysql`, `fileinfo`, `mbstring`, `sodium`, `openssl`, `curl`, `opcache` kurulu olsun (`sodium` yönetici TOTP şifrelemesi, `openssl` IBAN şifrelemesi, `curl` SMS/PayTR çağrıları için zorunludur).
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
   # Yönetici TOTP sırlarını şifreleyen 32 baytlık libsodium anahtarı (zorunlu; yoksa admin girişi 500 verir).
   # Üretmek için: openssl rand -base64 32
   ADMIN_TOTP_KEY=base64-32-bayt-totp-anahtari
   # Usta IBAN'larını şifreleyen AES-256-GCM anahtarı (zorunlu; yoksa ödeme bilgisi kaydı 503 verir).
   # Üretmek için: php -r 'echo base64_encode(random_bytes(32)), PHP_EOL;'  (ya da: openssl rand -base64 32)
   # Anahtarı değiştirmek eski kayıtları okunamaz yapar; yedekleyin.
   USTANOMI_PAYOUT_KEY=base64-32-bayt-anahtar
   # TCKN/VKN anahtarlı HMAC-SHA256 özeti (zorunlu; USTANOMI_PAYOUT_KEY'den AYRI olmalı).
   # Yoksa usta başvurusu ve ödeme profili kaydı 503 döner. Anahtar döndürme desteklenmez;
   # kaybolursa mevcut eşleşme denetimleri çalışmaz, yedeklerden ayrı çevrimdışı saklayın.
   # ND-2: e2c2b53..eb76304 ara sürümleri HİÇBİR ortama kurulmamalıdır (v2 özet formülü
   # c41713f+ ile uyumsuzdur); kurulmuş ve tckn_hash_v=2 satırı yazılmışsa yeniden KYC gerekir.
   USTANOMI_ID_HASH_KEY=base64-32-bayt-kimlik-anahtari
   # Ters proxy (Cloudflare / yük dengeleyici) arkasında X-Forwarded-For ve X-Forwarded-Proto başlıklarına güvenmek için:
   # TRUST_PROXY=1
   # Uygulama oturumunun sunucuda saklanma süresi, saniye (varsayılan 30 gün; en az 1 saat).
   # USTANOMI_SESSION_LIFETIME=2592000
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
   # Ödeme sağlayıcısı (includes/payments/paytr_gateway.php). Canlıda ALLOW_FAKE_GATEWAY
   # kesinlikle tanımlanmamalıdır (tanımsızsa FakeGateway reddedilir, fail-closed).
   # PayTR gerçek para akışı için PAYTR_TEST_MODE=0 yapın (varsayılan 1 = test modu).
   USTANOMI_PAYMENT_PROVIDER=paytr
   PAYTR_MERCHANT_ID=...
   PAYTR_MERCHANT_KEY=...
   PAYTR_MERCHANT_SALT=...
   PAYTR_TEST_MODE=0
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
- `https://ustanomi.com/api/health.php` → `{"status":"ok","commit":"<kısa hash>","schema":"<son migration>","pendingMigrations":0}`.
  Her güncellemeden sonra bakın: `commit` beklenen sürüm mü, `pendingMigrations` 0 mı. 503 +
  `migrations_pending` → `scripts/migrate.php` çalıştırılmamış (ör. giriş uçları yeni tabloya yazamaz);
  503 + `db_down` → veritabanına bağlanılamıyor.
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

## Yedekleme ve geri dönüş
`scripts/backup.sh` veritabanını (tablo kilitlemeden) ve `uploads/` klasörünü
`/home/ustanomi.com/backups/ustanomi-TARIH/` altına yazar, 14 günden eskileri siler.
`ustanomi.env` yedeğe **girmez**: içindeki `USTANOMI_PAYOUT_KEY`, `USTANOMI_ID_HASH_KEY`
ve `ADMIN_TOTP_KEY` olmadan şifreli IBAN'lar, TCKN/VKN karma özetleri ve denetim anahtarları
okunamaz/doğrulanamaz; bu dosyanın ve `age` gizli anahtarının bir kopyasını yedeklerden ayrı
(şifre yöneticisi / çevrimdışı kasa) saklayın.

1. **`age` şifrelemesi (`BACKUP_AGE_RECIPIENT`).** `scripts/backup.sh` açık anahtar veya
   `age` ikilisi yoksa **hiçbir dosya yazmadan hata ile durur (`fail-closed`)**.
   Anahtar çiftini çevrimdışı (güvenli yerel makinede) üretin; gizli anahtarı sunucuya
   **koymayın** (kaybolursa şifreli yedekler açılamaz):
   ```bash
   # Çevrimdışı (yerel kasa / güvenli makine):
   age-keygen -o ustanomi-backup-age.key
   # Çıktıdaki `# public key: age1...` satırını sunucudaki ustanomi.env içine yazın:
   ```
   ```
   BACKUP_AGE_RECIPIENT=age1...
   ```
   AlmaLinux 9 sunucusunda `age` paketi EPEL'den `dnf install -y age` ile kurulur.
   `scripts/backup.sh` ve `scripts/restore.sh` `mysql`/`mysqldump` çağrılarında
   `--defaults-file` (ilk argüman) kullanır; bu yüzden `root` cron'u `/root/.my.cnf`
   dosyasından etkilenmez (`ND-6`).
2. **Sunucu dışı kopya (Mesale sunucusu).** Hedef sunucuda yalnız yedek için bir kullanıcı ve
   klasör açın (ör. `ustanomi-yedek`, `/home/ustanomi-yedek/ustanomi`). ustanomi sunucusunda,
   root olarak bir anahtar üretin ve açık anahtarı hedefteki `~/.ssh/authorized_keys`'e ekleyin:
   ```
   mkdir -p /home/ustanomi.com/.ssh && ssh-keygen -t ed25519 -N "" -f /home/ustanomi.com/.ssh/backup_ed25519
   ssh -p <port> -i /home/ustanomi.com/.ssh/backup_ed25519 ustanomi-yedek@<mesale-sunucu> true   # host anahtarını bir kez onaylayın
   ```
   `ustanomi.env`'e ekleyin:
   ```
   BACKUP_OFFSITE=ustanomi-yedek@<mesale-sunucu>:/home/ustanomi-yedek/ustanomi
   BACKUP_OFFSITE_PORT=<port>
   ```
   Uzaktaki kopyalar 30 gün tutulur (`BACKUP_OFFSITE_KEEP_DAYS`). Hedef sunucuda `rsync` kurulu olmalı.
   Yedekler kişisel veri içerir: hedef klasörü yalnız bu kullanıcı okuyabilmeli (`chmod 700`).
3. **Zamanlama** (root crontab: gece 03:15 yedek, 04:15 saklama imhası — yedekten SONRA;
   `--apply` satırı ancak G3 üzerinde `--dry-run` çıktısı onaylandıktan sonra etkinleştirilir):
   ```
   15 3 * * * bash /home/ustanomi.com/public_html/scripts/backup.sh >> /home/ustanomi.com/backups/backup.log 2>&1
   # Onay sonrası etkinleştirilecek (önce --dry-run çıktısını doğrulayın):
   # 15 4 * * * /usr/local/lsws/lsphp83/bin/php /home/ustanomi.com/public_html/scripts/retention-purge.php --apply >> /home/ustanomi.com/logs/retention.log 2>&1
   ```
4. **Geri dönüş tatbikatı** (ayda bir; canlı veritabanına dokunmaz):
   ```
   BACKUP_AGE_IDENTITY=/root/age-restore.key RESTORE_CNF=/root/.my.cnf bash scripts/restore.sh /home/ustanomi.com/backups/ustanomi-<tarih> ustanomi_tatbikat /tmp/tatbikat-uploads
   ```
   "restore ok" görünce tatbikat veritabanını, klasörü ve sunucuya geçici koyduğunuz `age-restore.key`
   dosyasını silin (eski şifresiz `.sql.gz`/`.tar.gz` yedekleri `BACKUP_AGE_IDENTITY` olmadan açılır).
   Canlıya geri dönmek ayrı ve onaylı bir adımdır: geri yüklenen veritabanını `DB_NAME` ile
   gösterin, eskisini kontrol bitene kadar silmeyin.

## Yanıtsız teslimi incelemeye alma
Usta teslimi bildirdikten 7 gün sonra (`ESCROW_REVIEW_AFTER_DAYS`) müşteri yanıt vermediyse
iş incelemeye alınır ve müşteriye bir kez hatırlatma gönderilir. Ödeme bekler.
İtirazlı işler ve ikinci yönetici onayı bekleyen işler bu işlemin dışında kalır.

Eski görev adı uyumluluk için korundu. Dağıtım sırasında otomatik aktarım yapan eski
betiğin zamanlamasını durdurun. `2026_12_17_job_completion.sql` sonrasında
`2027_01_05_delivery_review.sql` geçişini uygulayın ve yeni betiği doğrulayın.
Geri dönüşte eski otomatik aktarım betiğini etkinleştirmeyin. Önce aşağıdaki
denemede yalnız inceleme adaylarının listelendiğini kontrol edin.
```
php /home/ustanomi.com/public_html/scripts/escrow-auto-release.php --dry-run
```
Saatlik crontab:
```
7 * * * * php /home/ustanomi.com/public_html/scripts/escrow-auto-release.php >> /home/ustanomi.com/logs/auto-release.log 2>&1
```

**Yarım kalan 3DS ödemeleri** (`2026_12_25_payment_expiry.sql` migration'ından sonra): müşteri
PayTR sayfasından ödemeden çıkarsa bildirim gelmez; 2 saatten eski bekleyen ödeme kapanır, talep
yeniden açılır. Bu süreden sonra gelen başarılı ödeme panelde "İade Bekleyen Geç Ödemeler"e düşer.
```
php /home/ustanomi.com/public_html/scripts/expire-pending-payments.php --dry-run
*/15 * * * * php /home/ustanomi.com/public_html/scripts/expire-pending-payments.php >> /home/ustanomi.com/logs/payment-expiry.log 2>&1
```

## Video işleme (ffmpeg / ffprobe)
Yüklenen her video sunucuda ölçülür ve her telefonda oynayacak biçime getirilir
(iPhone HEVC/.mov → H.264/AAC MP4, zaten H.264 olan MP4 yalnız `faststart` ile yeniden paketlenir).
```
apt-get install -y ffmpeg          # ffmpeg + ffprobe birlikte gelir; `timeout` coreutils'te zaten var
```
`ustanomi.env` (isteğe bağlı, PATH'te değilse): `USTANOMI_FFMPEG=/usr/bin/ffmpeg`, `USTANOMI_FFPROBE=/usr/bin/ffprobe`.
ffmpeg yoksa: süre için cihazın bildirdiği değer kullanılır, dosya olduğu gibi kalır ve `VIDEO_DELIVERY_FAILED`
denetim kaydı düşmez (yalnız ffmpeg varken başarısız olursa düşer). Bir dönüştürme en fazla 3 dakika sürebilir
(`USTANOMI_FFMPEG_TIMEOUT_S`); lsphp82 için `max_execution_time` en az 300 olmalı.
Eski kayıtlar: `php scripts/make-posters.php` kapak üretir; eski .mov dosyalarını toplu dönüştürme betiği henüz yok.

## SMS yedek bildirimi (isteğe bağlı)
Push bildirimi gelene kadar: teklif, iş, ödeme ve hakediş bildirimleri 10 dakika içinde okunmazsa kullanıcıya
tek bir SMS gider (kullanıcı başına günde en fazla 3; sosyal bildirimler asla). Kullanıcı uygulamadan kapatabilir.
**Varsayılan kapalıdır ve her SMS ücretlidir.** Açmak için `ustanomi.env`'e `USTANOMI_SMS_FALLBACK=1` ekleyin
(SMS sağlayıcı ayarları giriş SMS'i ile aynıdır) ve root crontab'a:
```
* * * * * /usr/local/lsws/lsphp82/bin/php /home/ustanomi.com/public_html/scripts/sms-fallback.php >> /home/ustanomi.com/backups/sms-fallback.log 2>&1
```
Önce deneyin (gönderim yapmaz, yalnız ne göndereceğini yazar): `php scripts/sms-fallback.php --dry-run`

## Notlar
- Yükleme sınırı: `.user.ini` 100 MB ister; ayrıca CyberPanel → PHP → Edit PHP Configs
  (lsphp82) içinde `upload_max_filesize=100M`, `post_max_size=105M` ayarlayın; OpenLiteSpeed
  vhost'unda da `maxReqBodySize` 100M'den küçükse WebAdmin'den yükseltin.
- `uploads/` altındaki dosyalar rastgele adlıdır; `.htaccess` orada script çalıştırmayı engeller.
- Saat dilimi: PHP ve MySQL oturumu UTC; istemci yerel saate çevirir.
