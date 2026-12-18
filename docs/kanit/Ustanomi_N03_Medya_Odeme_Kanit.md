# N03 medya ve ödeme · X11 ve X09 · 18.12.2026
- `codex/n03-medya-odeme` tabanı `codex/n03-auth@cdbf133`. Tüm işlemler yerel. Uzak sunucu, gerçek ödeme, SMS, push ve PR yok.
- O1/O2 · GD ile JPEG/PNG/WebP yeniden kodlandı. Sentetik EXIF GPS girdisi temizlendi. Belge SHA-256 ve boyutu yeni baytlarla eşleşti. İzin verilen PDF akışı korundu.
- O3 · FFmpeg ve FFprobe gerekli. Etiketli MP4 ve hikâye videosunda işaret silindi. Süresi dolan hikâye 404, statik adresi 403. Sahip arşivi ve yetkili öne çıkanlar korundu.
- O3 · Gerçek HLS üretiminde video, kapak, listeler ve segment için Range 206, gizlenince dosya hâlâ diskteyken 404. Yerel TOTP moderasyonu sonrası dosyalar `_removed` altında ve doğrudan erişim 403.
- O9/O13 · Uygulama ADMIN geçişi 403. 3DS başlangıcı yalnız `https://www.paytr.com/odeme/guvenli/<token>`, gezinme aynı HTTPS sunucusunda. Tam dönüş adresi ve tek sonuç denetlendi. Ödeme durumunu API belirler.
- X11/X09 · Eşitleme GET/POST 403, kayıt yok. Öneri, ret ve onay için metinsiz audit ve yalnız karşı tarafa bildirim. İki metin DB ve yanıtta maskeli. `customerId` ve `direct` kaldırıldı, usta sohbeti seçiyor.
- PHP 8.2 · `tests/php/*_test.php` 88/88, PHP lint 29/29. `tests/e2e/isolated.py --scenario` ile geçici MySQL ve sahte sağlayıcıda PASS sayıları pilot 321, story_highlights 69 (46 hikâye), checkout_refund 44, payments 66, job_completion 43.
- `flutter test --no-pub` 777/777, `dart analyze` 9 dosyada temiz, Node 75/75, `biome check .` 41 dosya temiz, `git diff --cached --check` ve `gitleaks protect --staged --redact` temiz.
- Sınır · HTTP deneyi yerel PHP yönlendiricisinde. Yayında .htaccess kuralları ve CDN önbelleği ayrıca doğrulanmalı. Eski dosyalar dönüştürülmedi. Gerçek cihazda banka yönlendirmeleri denenmedi, diğer hostlar engellenir.
