# Yerel PHP 8.2 + MySQL 8 kurulum planı (yalnızca plan — kurulmadı)

Amaç: `tests/php/*` için gerçek bir DB-destekli test ortamı (T1-gerçek,
`docs/PAKET3_PLAN.md` G2). Her şey bu makineye özel, **canlı/production'a
hiçbir bağlantı yok**. Onay gelmeden hiçbir adım çalıştırılmadı.

## Kaynaklar (resmi)
- PHP 8.2 (Windows, VC16 x64): https://windows.php.net/download/ → "PHP 8.2
  VC16 x64 Non Thread Safe" ZIP (CLI kullanımı, web sunucu yok, thread-safe
  gerekmez).
- MySQL 8.0 (Windows): https://dev.mysql.com/downloads/mysql/ → "Windows
  (x86, 64-bit), ZIP Archive" (kurulum sihirbazı değil — tek klasöre
  açılıp elle başlatılan, kolay silinen sürüm).

## Adımlar (taslak, çalıştırılmadı)
1. PHP ZIP'i `C:\Projeler\php-8.2`'ye aç (ASCII yol — proje kuralı).
   `php.ini-development`'ı `php.ini` olarak kopyala; `extension=pdo_mysql`
   satırının başındaki `;`'yi kaldır.
2. MySQL ZIP'i `C:\Projeler\mysql-8.0`'a aç. Veri klasörü:
   `C:\Projeler\.mysql-data-local` (proje dışı, git'e girmez).
   ```
   C:\Projeler\mysql-8.0\bin\mysqld --initialize-insecure --datadir=C:\Projeler\.mysql-data-local
   ```
3. MySQL'i **varsayılan olmayan portta (3307)**, **sadece 127.0.0.1'e
   bağlı**, servis olarak KURULMADAN (elle başlatılan) çalıştır:
   ```
   C:\Projeler\mysql-8.0\bin\mysqld --datadir=C:\Projeler\.mysql-data-local --port=3307 --bind-address=127.0.0.1
   ```
   Hiçbir firewall kuralı eklenmez, dışarıdan erişim yok.
4. Yerel root şifresi belirle (sohbete yazılmaz), yeni boş veritabanı:
   `usta_db_local_test`.
5. `database/schema.sql` + `database/migrations/*.sql`'i bu veritabanına
   uygula (yalnızca bu yerel/test veritabanına — `scripts/migrate.php`
   kullanılabilir, env `DB_HOST=127.0.0.1;DB_PORT=3307;DB_NAME=usta_db_local_test`
   ile).
6. `tests/php/*_test.php` çalıştırılır; G2 için DB-destekli T1 testi bu
   ortamda yazılıp çalıştırılabilir.

## Güvence: production'a bağlantı yok
- Ayrı port (3307 ≠ üretimdeki 3306/varsayılan), ayrı veri klasörü, ayrı
  kimlik bilgisi, ayrı veritabanı adı (`usta_db_local_test` ≠ `usta_db`).
- `database/schema.sql`'den sıfırdan kurulur — hiçbir canlı dump/yedek
  içe aktarılmaz.
- MySQL Windows servisi olarak kaydedilmez; yalnızca ihtiyaç olduğunda
  elle başlatılır, oturum kapanınca kapatılır.

## Ayak izi / geri alma
- PHP ZIP ~30 MB, MySQL ZIP ~300-400 MB; ikisi de tek klasör, silinerek
  tamamen kaldırılır (kayıt defteri/servis kaydı yok).
- Kurulum süresi tahmini: 20-30 dakika (indirme hariç).

**Onayın gelmeden hiçbir adım uygulanmayacak.**
