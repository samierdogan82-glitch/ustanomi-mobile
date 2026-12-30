# Finansal Kontrol ve Yetki Sınırları (`FP-D11`)

> **Durum:** Taslak yönetişim belgesi (19.12.2026). Parasal sınırlar ve vergi/ödeme akışı kararları Sami Bey, mali müşavir (`C01`) ve hukukçu/PayTR (`H7`) yazılı teyidine bağlıdır.

## 1. Bağlı Kullanıcı (`linked_user_id IS NULL`) Taraf Kontrolü
- `admin_assert_not_party()` bir yöneticinin ilgili işin müşterisi veya ustası olmasını **yalnız `admin_users.linked_user_id` doluysa** otomatik engeller.
- **Politika:** Canlıda `FINANCE`, `ESCROW` veya `SUPER_ADMIN` yetkili her yönetici hesabı gerçek kullanıcı hesabıyla eşleştirilmeli (`linked_user_id IS NOT NULL`), platformda hizmet veren/müşteri hesabı yoksa açıkça yönetim kayıt defterine işlenmelidir.
- **Periyodik denetim sorgusu (salt okunur):**
  ```sql
  SELECT id, role, is_active, linked_user_id
  FROM admin_users
  WHERE is_active = 1 AND role IN ('SUPER_ADMIN', 'FINANCE', 'ESCROW') AND linked_user_id IS NULL;
  ```

## 2. Önerilen İş Başına ve Günlük Tutar Sınırları (Onay Bekler)
| İşlem | Pilot Önerisi (İlk 90 gün) | Pilot Sonrası Öneri | Açıklama |
|---|---:|---:|---|
| Tek iş iade / serbest bırakma | 25.000 TL | 100.000 TL | Üstü `SUPER_ADMIN` + `FINANCE` ikinci onay |
| Günlük toplam iade (yönetici) | 100.000 TL | 500.000 TL | Aşımda geçici durdurma ve denetim uyarısı |
| Günlük hakediş partisi (`payout_batches`) | 150.000 TL | 750.000 TL | Aşımda iki ayrı `FINANCE` + `SUPER_ADMIN` |

## 3. Açık Dış Teyit Kapıları (`FP-O11`, `FP-O12`)
- **`FP-O11` (PayTR `H7` + Hukukçu):** Banka transfer dosyasının (`BANK_FILE`) şirket hesabından mı yoksa doğrudan PayTR alt-üye işyeri aktarımından mı yürütüleceği yazılı teyit edilmeden gerçek hakediş yapılmaz.
- **`FP-O12` (Mali Müşavir `C01`):** `includes/settlement.php` içindeki KDV `%20` (`intdiv($gross + 3, 6)`) ve sağlayıcı kesintisi üst sınırı (`140 bps`) ile stopaj `%1` oranı **yalnız geçici pilot korumasıdır**; mali müşavir yazılı onayı olmadan kesin muhasebe kuralı sayılmaz.
