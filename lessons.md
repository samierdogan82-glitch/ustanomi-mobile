# Dersler

- Scriptler üretilen parola/token'ı stdout'a basmaz.
- Ortam ayrımı olmayan projede güvenlik korumaları fail-closed kurulur (açık izin yoksa reddet).
- Dal birleştirince çakışmasız dosyalar da yan etki taşıyabilir: birleştirme sonrası tüm testler (flutter, php, node) koşulur, oturum/401 gibi ortak akışlar özellikle kontrol edilir.
