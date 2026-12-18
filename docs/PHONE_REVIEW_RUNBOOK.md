# `PHONE_REVIEW_REQUIRED` Destek ve Çözüm Prosedürü (N03-DESTEK)

**Ne zaman oluşur?**
`api/verify_otp.php`, SMS kodu doğrulandıktan sonra `users.phone` sütununda kayıtlı hesapla eşleşme kurarken şu durumlardan biri varsa **otomatik oturum açmaz** ve `409 PHONE_REVIEW_REQUIRED` döndürür:
1. Aynı numaraya bağlı birden fazla satır varsa (`COUNT(*) > 1`),
2. Eşleşen hesap pasifse (`is_active = 0`),
3. Eşleşen hesapta `phone_otp_verified = 0` ise (eski geçiş kaydı veya `OTP_USER_CREATED` denetim kaydı eksik kaldığı için doğrulanmamış sayılan gerçek OTP hesabı).

Uygulama ekranı bu hatada kullanıcıya otomatik olarak `legal_texts.dart` içindeki tek kaynak **`Destek: kvkk@ustanomi.com`** bağlantısını gösterir. *(Not D-2: ayrı bir destek posta kutusu açıldığında yalnızca `kSupportEmail` tek noktadan güncellenecektir; canlı MX/posta teslimi sahip doğrulaması gerektirir.)*

---

## 1. Altın Kural: Otomatik Birleştirme Yok
İki ayrı hesap **asla** otomatik birleştirilmez ve tarihçesi eski olana körlemesine bağlanmaz. İşlem yalnızca aşağıdaki iki yoldan biriyle ve admin denetim günlüğüne (`admin_audit_log`) gerekçe yazılarak yapılır.

## 2. Admin Panelinden İnceleme ve Karar

Yetki: Görüntüleme `users.view`, işlem `users.phone_review` (yalnızca `SUPER_ADMIN`; `MODERATOR` çözüm işlemini yapamaz), gerekçe (`reason`) zorunludur. Açık işi veya tutulan ödemesi olan hesapta `release_phone` `409` döner (`account_deletion_blocker()`).

1. **Kuyruğu listele:**
   `GET /api/admin/users.php?action=phone_review_queue` (veya `action=list&status=phone_review`)
   Dönen satırlarda:
   - `phone_otp_verified`: `false` ise inceleme gerektirir,
   - `is_phone_placeholder`: E-posta `<numara>@phone.ustanomi.invalid` biçimindeyse hesap yalnızca telefonla açılmıştır,
   - `has_otp_audit`: `security_audit_logs` içinde `OTP_USER_CREATED` veya `OTP_LOGIN` kaydı olup olmadığını gösterir.

2. **Karar ağacı:**
   - **Durum A (`verify_owner`) — Gerçek OTP kullanıcısının audit kaydı eksik kalmışsa:**
     Hesap aktif, `is_phone_placeholder = true` ve destek başvurusundaki kullanıcı adı/işlem geçmişi tutarlıysa:
     Admin panel → Kullanıcı **Detay** → **`Numarayı hesaba onayla (OTP)`**
     (`POST /api/admin/users.php` `{action: "resolve_phone_review", user_id, resolution: "verify_owner", reason}`)
     *Sonuç:* `phone_otp_verified = 1` yapılır, eski refresh oturumları güvenlik gereği sıfırlanır, `USER_PHONE_REVIEW_VERIFIED` ve `OTP_USER_CREATED` audit kayıtları yazılır. Kullanıcı hemen yeni SMS koduyla giriş yapabilir.
   - **Durum B (`release_phone`) — Eski/doğrulanmamış kayda yanlış veya el değiştirmiş numara yazılmışsa:**
     Hesap e-posta/eski kayıtlı ve kullanıcının yeni sahibine ait numarayı kanıtlayamıyorsa (ya da pasif hesap numarayı tutuyorsa):
     Admin panel → Kullanıcı **Detay** → **`Numarayı hesaptan serbest bırak`**
     (`POST /api/admin/users.php` `{action: "resolve_phone_review", user_id, resolution: "release_phone", reason}`)
     *Sonuç:* Açık işi/tutulan ödemesi varsa `409` dönerek telefon bilgisini korur. Aksi hâlde doğrulanmamış hesabın `phone` alanı `''` yapılır (`phone_otp_verified = 0`), refresh oturumları sıfırlanır, `USER_PHONE_RELEASED` audit kaydı yazılır. Gerçek numara sahibi yeni SMS doğrulamasıyla temiz hesabına girer.

## 3. Askıdaki Hesaplar (`ACCOUNT_SUSPENDED`)
- **OTP girişi (`Q-1`):** Tek eşleşen hesap askıdaysa ve `phone_otp_verified = 0` ise `api/verify_otp.php` **genel iletiyle** `403 ACCOUNT_SUSPENDED` döner; sahipliği kanıtlanmamış numaraya askı gerekçesi (`suspended_reason`) gösterilmez.
- **Admin paneli (`D-6` / `Q-4`):** Askıdaki hesapta inceleme düğmeleri gizlenir; doğrudan API çağrısı yapılırsa `resolve_phone_review` `409 ACCOUNT_SUSPENDED` döner.
- **Toplu onarım (`Q-2`):** `scripts/repair-otp-verified.php` askıdaki hesapları (`is_suspended = 1`) aday ve kilit sorgularında dışarıda bırakır.
- **Destek adımı:** Önce askı kaydı ve itiraz süreci değerlendirilir; telefon incelemesi ancak askı kaldırıldıktan ve sahiplik doğrulandıktan sonra yapılır.

## 4. Toplu Onarım (Eksik `OTP_USER_CREATED` Audit Kayıtları İçin)

Audit yazımı hatası nedeniyle `phone_otp_verified = 0` kalmış **yalnızca** `@phone.ustanomi.invalid` adresli ve `security_audit_logs` içinde `OTP_LOGIN` veya `OTP_USER_CREATED` izi bulunan aktif hesaplar için CLI betiği kullanılır:

```bash
# Yalnızca sayıyı ve iç ID'leri gösterir (ham telefon/e-posta basmaz)
php scripts/repair-otp-verified.php

# Onaylı uygulama (gerekçe zorunlu, yenileme oturumlarını sıfırlar, audit yazar)
php scripts/repair-otp-verified.php --apply --reason="N03 geçiş sonrası OTP audit onarımı"
```
