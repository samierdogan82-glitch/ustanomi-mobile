# Dersler

- Scriptler üretilen parola/token'ı stdout'a basmaz.
- Ortam ayrımı olmayan projede güvenlik korumaları fail-closed kurulur (açık izin yoksa reddet).
- Yeni worktree'de `dart format`'tan önce `flutter pub get` çalıştır; paket ayarı yokken biçimleyici başka stille tüm dosyayı yeniden yazar.
- JSON API'de kullanıcı metnini HTML-escape edip geri düzenletme (her kayıtta `&amp;` büyür); girişte `<>` at, düz metin gönder.
- `build()` içinde erken `return` eklerken `ref.listen` çağrılarını onun üstünde bırak; yoksa o sırada gelen durum değişikliği kaçar.
