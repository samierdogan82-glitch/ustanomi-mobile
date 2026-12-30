# W02-B1 · W03-API · 17.12.2026
- [Web ucu](../../api/pro_public.php) · `GET /api/pro_public.php?handle=usta_09` → tek JSON nesnesi. Boş, geçersiz, kısmi veya görünmeyen kayıt → 404. GET dışı → 405.
- [Sorgu](../../includes/pro-public.php) hazırlanmış PDO, tam eşleşme, `LIMIT 1`, yalnız etkin ve askıda olmayan MASTER. Silinmiş veya silinme talebi olan hesaplar gizli.
- Yalnız handle, displayName, professionTitle, city, district, availabilityMode, openHour, closeHour, responseTimeMinutes, isVerifiedPro, priceMenu döner. Menü de alan bazında süzülür.
- Pilot kararı `displayName=handle`. Ayrı ad alanı pilot sonrasına bırakıldı. Gerçek ad sorgulanmaz. HTML kaçışı yok. İstemci metni güvenli biçimde göstermeli.
- Çerez yok, `Cache-Control: no-store`, istemci başına dakikada 60 geçerli biçimli sorgu. Mobil `pro_showcase.php` değişmedi.
- `php -d extension=pdo_sqlite tests/php/pro_public_test.php` [26/26 geçti](../../tests/php/pro_public_test.php). `pro_details_test.php` 34/34 ve `biome check .` geçti.
- G3 HTTPS denemesinde eksik, geçersiz, kısmi, askıda ve pasif 404. Tam eşleşme 200, 11 alan, ham & ve iç içe alan denetimi geçti. Sentetik kayıt kaldırıldı.
- G3 test sunucusuna 58. API girişi eklendi. Erişim kısıtı sürdü. Web bağlantısı ve canlı yayın yapılmadı.
- C-AYIR · Yerel dal `codex/w03-pro-public`. Push ve PR yok.
