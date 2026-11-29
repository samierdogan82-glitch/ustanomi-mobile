# Ustanomi Mobile

## Çalışma kuralları (token tasarrufu)
- Kısa cevap ver, Türkçe yaz. Sadece istenen dosyaları oku; önce Grep, sonra ilgili satırlar.
- Ana uygulama: `flutter_app/` (Flutter, iOS + Android). `www/`, `android/`, `ios/` kökteki Capacitor uygulaması — istenmedikçe dokunma.
- `node_modules/`, `build/`, `*.lock`, `pubspec.lock` okuma.
- Lisans: sadece MIT / BSD / Apache-2.0 paketler.

## Ortam (Windows, kullanıcı adında "İ" var — ASCII yollar şart)
Her Flutter/Gradle komutundan önce:
```
export PUB_CACHE=C:/Projeler/.pub-cache TEMP=C:/Projeler/.tmp TMP=C:/Projeler/.tmp GRADLE_USER_HOME=C:/Projeler/.gradle-home JAVA_TOOL_OPTIONS="-Djdk.net.unixdomain.tmpdir=C:/Projeler/.tmp -Djava.io.tmpdir=C:/Projeler/.tmp -Duser.language=en -Duser.country=US"
F=/c/Projeler/flutter/bin/flutter   # Flutter 3.50.1, Dart 3.14
```

## Doğrulama (flutter_app içinde)
`dart format lib test && $F analyze && $F test` — APK: `$F build apk --debug`.
iOS yalnızca CI'da (macos-latest): `.github/workflows/flutter-app.yml`. Her push önceki CI çalışmasını iptal eder.

## flutter_app haritası
- `lib/app/` — `app.dart`, `router.dart` (go_router; 4 sekme + `/login`, `/requests/new`, `/requests/:leadId/offers`; `startQuoteFlow`), `theme.dart` (UstanomiTokens)
- `lib/core/ustanomi_domain.dart` — escrow (%88/%12), filtreler, para biçimi (kuruş tam sayı). Değiştirme, sadece kullan.
- `lib/core/network/` — `api_client.dart` (zarf açma, `USTANOMI_API_BASE`), `session_interceptor.dart` (çerez + `X-CSRF-Token`)
- `lib/features/feed/` — dikey video akışı, `video_pool.dart` (3 controller)
- `lib/features/auth/` — OTP girişi (`send_otp.php`, `verify_otp.php`)
- `lib/features/requests/` — talepler (`leads.php`), teklifler (`pro_offers.php`), kabul (`checkout.php`)
- `lib/features/profile/` — çıkış, hesap silme (`delete_account.php`)
- `lib/features/social/` — beğeni/kaydet/takip/yorum (`social.php`), usta profili `/pro/:handle`
- `lib/features/messages/` — gelen kutusu, sohbet (`dm_chat_escrow.php`), bildirimler (`notifications.php`)
- `lib/features/explore/` — Keşfet: canlı arama (`search_marketplace.php`), çipler/sıralama, `MarketplaceRepository`
- `lib/features/jobs/` — güvenli havuz işleri (`escrow_jobs.php`): usta başlatır, müşteri %88/%12 serbest bırakır veya itiraz eder; `/jobs`
- `lib/features/legal/` — KVKK/gizlilik/koşullar/hesap silme metinleri (`legal_texts.dart`); `legal/*.html` üretimi: `dart run tool/legal/gen_legal_html.dart`
- `lib/features/profile/profile_edit_screen.dart` — ad/şehir (+usta: kullanıcı adı, meslek) → `me.php` `update_profile`
- `lib/features/pro_onboarding/` — Müşteri → Usta geçişi `/become-pro` (3 adım: kimlik + TCKN `tckn.dart`, meslek/şehir/kullanıcı adı, belgeler `upload_document.php` `ID_CARD`/`CERTIFICATE` + KVKK/escrow onayı) → `me.php` `become_pro` (`includes/kyc.php`, `user_kyc_identities` PENDING_REVIEW, usta otomatik doğrulanmaz). Profilde müşteriye 'Usta olmak istiyorum' kartı, ustaya durum kartı (`kycStatus`: Bekliyor/Onaylı/Reddedildi + `rejectionReason`); admin kararı `api/admin/kyc.php` decide.
- `lib/features/pro_onboarding/payout_profile_screen.dart` — usta ödeme bilgisi `/profile/payout` (`pro_payout_profile.php`, IBAN AES-GCM `USTANOMI_PAYOUT_KEY`); teklif için zorunlu (`PAYOUT_PROFILE_REQUIRED`)
- `lib/features/reviews/` — iş sonrası puan/yorum (`reviews.php`, `job_reviews`): serbest bırakma sonrası yıldız sayfası, usta profilinde puan + cevap
- `lib/features/jobs/dispute_screen.dart` — uyuşmazlık merkezi `/jobs/:jobId/dispute` (`dispute_cases`, gerekçe + kanıt `DAMAGE_REPORT` + karar)
- Talepler: iptal/14 gün süre dolumu/1-5 fotoğraf (`includes/leads.php`, `LEAD_PHOTO`); videodan doğrudan talep `/requests/new?proUserId=&postId=` (`target_pro_user_id`, 'Sana özel')
- Checkout onayı: `on-bilgilendirme` + `mesafeli-sozlesme` (`includes/consent.php` `checkout_consent_errors`, `CONSENT_REQUIRED`); pazar yeri bildirimleri `includes/notifications.php` `marketplace_notification`
- Marka: `flutter test tool/brand/gen_brand_assets.dart` → `assets/brand`, sonra `dart run flutter_launcher_icons` ve `dart run flutter_native_splash:create`
- Video kapakları: yüklemede `video_thumbnail`; sunucu `poster` alanı ya da ffmpeg (`USTANOMI_FFMPEG`), geriye dönük `php scripts/make-posters.php`
- `lib/features/stories/` — 24 saatlik hikâyeler (`stories.php`): çubuk Keşfet'te, izleyici kök Navigator'da, `/stories/new`
- Tam ekran deneyimler ve alt pencereler **kök Navigator**'a açılır (`rootNavigator: true` / `useRootNavigator: true`), yoksa yüzen menü üstte kalır.
- Her repository'nin Api + Demo sürümü var; `USTANOMI_API_BASE` boşsa demo (OTP `123456`). Demo'da 555 ile başlayan numara doğrulanmış usta (MASTER) olarak girer; Talepler sekmesi usta paneline döner (`/requests/:leadId/offer`).
- `package:material_ui/material_ui.dart` kullan (`flutter/material.dart` deprecated). Riverpod 3. Türkçe büyük harf için `toUpperCase()` kullanma.

## Açık konu
Canlı sunucu (`https://ustanomi-web-production.up.railway.app`, `/api/health` çalışıyor) bu depodaki `api/*.php` yollarını sunmuyor; gerçek uç noktalar bilinmiyor.

## Kütüphane ve skill kuralları
- Yeni bağımlılık eklemeden önce `docs/OPEN_SOURCE_RADAR.md`'ye bak: sadece 🟢 olanlar, ilgili özellik yapılırken, testle eklenir.
- Proje skill'leri `.claude/skills/` altında: riverpod, flutter-errors, testing, accessibility (MIT, okunarak eklendi). Yeni skill eklemeden önce tamamını oku.
- Saatler: PHP + MySQL UTC; istemci `parseServerTime()` ile yerel saate çevirir.

