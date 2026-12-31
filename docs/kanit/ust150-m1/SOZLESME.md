# Bildirim sözleşmesi · 135 → 136 → 141 → 136

Giriş, uygulamada var olan showReportSheet çağrısıdır. Profil, içerik, yorum, hikâye, alınan DM ve değerlendirme nesneleri desteklenir. Bir işi, ödemeyi veya genel destek talebini bu uçta açma. İlk doğrulamada kişisel bilgi eklenmemesi istenir. Demo yerelde örnek kayıt gösterir.

| İstek | Kabul ve yanıt | Kullanıcı davranışı |
|---|---|---|
| POST /api/report_content.php | Oturum, CSRF, tuzak alan ve 20/saat. targetType, pozitif targetId, reasonCode, details. OTHER için en az beş karakter. | 201 + sayısal reportId ile BG-104 gibi seçilebilir numara gösterilir. Numarasız, hatalı veya belirsiz yanıt başarı sayılmaz. |
| Aynı hesap + hedef türü + hedef numarası + OPEN | Önce kullanıcı satırı kilitlenir. Açık kayıtta 200 ve duplicate=true. İlk açıklama korundu. Kapalı kayıttan sonra yeni kayıt mümkün. | Çift dokunuş sırasında form kilitlenir. Ağ sonrası tekrarda açık kayıt aynı numarayla gelir. |
| POST /api/report_status.php | Oturum, CSRF, tuzak alan ve 60/saat. Tek alan number. Örnek `{"number":"BG-104"}`. Uygulama 104 veya bg-104 kabul eder. Sunucu standart BG- biçimi, pozitif ve Web’de kayıpsız tamsayı ister. | Makbuzda “Bildirim kaydım” veya formda “Bildirim numarasıyla takip et”. Düzenleme önceki sonucu temizler. |
| 200 | Yalnız `{"status":"ok","number":"BG-104","state":"PENDING"}`. OPEN → PENDING, WARNED/HIDDEN/DELETED → ACTION_TAKEN, DISMISSED → NO_ACTION. | İç yaptırım, raporlayan, hedef, içerik, serbest metin ve yönetici notu dönmez. Bilinmeyen durum başarıya çevrilmez. |
| 400, 401/403, 404, 405, 429, 503 | Biçim, oturum/CSRF, kayıt, yöntem, kota ve geçici hata. Yabancı numara ile bulunmayan numara eşdeğer 404. Tarayıcı adresinde numara taşınmaz. | Hata metinleri yerel. Kullanıcı yeniden dener. Sunucu yanıtındaki teknik metin ekrana yansıtılmaz. |
| POST /api/admin/moderation.php | Mevcut moderation.act izni ve yönetici CSRF. Sentetik FINANCE reddi ve SUPER_ADMIN kararı sınandı. | Sonuç yeni sorguda değişir. İş itirazları ve finans kayıtları değişmez. |

## Sınırlar
- Sorgu PK ve oturumdan gelen reporter_user_id ile sınırlandırılır. Uygulama ADMIN rolü bu koşulu kaldırmaz. Yeni şema gerekmiyor. Ortak sunucu sürümünde her iki yol için yönlendirici ve no-store yanıt başlığı ayrıca kontrol edilmeli.
- 135’te referansa ek olarak platform dışı ödeme ve spam seçenekleri korunur. İzin, yanıltma ve taciz seçimleri sırasıyla INAPPROPRIATE, FRAUD, ABUSE olarak mevcut kuyruğa gider. Düğme mevcut akış testiyle uyumlu “Şikâyet et”. 136 ayrı ekran yerine aynı panelde. Akışa dönüş çağıran içeriğe döner. Profilde kimlik kesin olduğu için engelleme eylemi yalnız orada gösterilir. Kullanıcı kimliği içerik numarasından tahmin edilmez.
- Sonucu görmek için kayıt numarası saklanmalı. Kullanıcıya ait liste, push, ayarlar kısayolu, 138 genel destek fişi ve arka planda oturum değişimine karşı kabuk kapatma bu dilimin dışında. 137–138 iş desteğinden bağımsız sözleşme bekler.
- Görsel kanıt sentetik profil, 390×844 dp, yerel Segoe UI, çevrimdışı Flutter widget yüzeyi. Gerçek cihaz, uygulama navigasyon çubuğu, Web oturumu, görsel eşitlik veya gerçek yönetici girişinin kanıtı değildir.
