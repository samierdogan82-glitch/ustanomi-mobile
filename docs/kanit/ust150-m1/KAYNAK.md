# Yerel çalışma sınırı · 30.12.2026

| Konum | Salt okunur tespit |
|---|---|
| Ustanomi/USTANOMI_GPT6.3_GELISTIRME/ustanomi-mobile | ag/magaza-belge cce926b, 29 yerel dal. video_thumbnail altında takip dışı .gradle dizini. |
| ustanomi-mobile ve bağlı ustanomi-wt-ag-001 | master ve ag/ust-ag-001-product-engineering f7acc4b. Kısa durum sırasıyla 49 ve 33 satır. Bu depoya işlem yapılmadı. |
| ustanomi-wt-unified-rc1 | ag/ustanomi-unified-rc1 1e9adce. Kendi .git dizini var. 165 değiştirilmiş, 53 takip dışı giriş. -uall ile 240 takip dışı dosya. AG 098–105 aktif. |
| ustanomi-codex-ust150-m1 | Bağımsız Git kopyası, codex/ust150-bildirim. --no-hardlinks ve --no-checkout ile yerel kopya, uzak bağlantı kaldırıldı. Paylaşılan Git nesnesi veya worktree bağlantısı yok. Taban yalnız kayıtlı HEAD. AG’nin bekleyen değişiklikleri dahil değil. |

[Yerel dallar](DALLAR.csv) açık uçların anlık envanteridir. Uzak dallar ve PR durumu sorgulanmadı. Durum komutlarında GIT_OPTIONAL_LOCKS=0, GIT_NO_LAZY_FETCH=1, core.fsmonitor=false kullanıldı. Tarihçe kontrolü git for-each-ref, worktree list, rev-parse, log, diff --stat, cat-file ve merge-base --is-ancestor ile yapıldı. İşlem sahibi diskten kesin çıkarılamaz. Kullanıcının AG beyanı, router ve ekran farkları, takip dışı settings_preview_screens.dart ve ust150_t10_098_105_test.dart birlikte esas alındı.

## K3 kökeni
- KOMUTA_MERKEZI.md satır 17/20, Ustanomi_Ortak_Calisma.md satır 890 ve 1118, nested depoda codex/k3-dikeyler:docs/kanit/Ustanomi_K3_Kanit.md ve RC1 UST150_DURUM.md karşılaştırıldı.
- 17de1c3 → d8a0c5e → d2f2fc8. Ürün d8a0c5e RC1’in atası. d2f2fc8 nesnesi RC1’de bulunmadı. Aradaki iki dosya K3 kanıtı ve beş Flutter testi. D-1812 / 79bed1c sonrasında eski klima etiketi eşleme için saklanıyor. RC1 professions_test.dart satır 34–35 bu ayrımı istiyor.
- Önceki K3 kaydı 782 Flutter, 88 PHP, 75 Node ve 359/44/63/43/66 E2E bildiriyor. Bu sayılar RC1 sonucu olarak kullanılmadı. d2f2fc8 test blob'u 88e4ee12d67c30e8c61a713a16ae383f02742007 bağımsız build dizinine çıkarılıp hash karşılaştırıldı. Orijinal 4/5. Eski etiket kontrolünün yerini yeni listede tekrarlanmama ve HOME_TECH eşlemesi aldı.

## Tasarım eşlemesi
Ekran_Dizini.txt SHA256 75fd0b25231e4dd0f8f55708c5314fb443523f557c281e6c608760b0106ae514. RC1 UST150_DURUM.md SHA256 03199386f62d85546fe96eba517ebe5ee2cd65c2c6e1b7473c173037635d56af. Kaynak dizin Ustanomi/USTANOMI_GPT6.3_GELISTIRME/Ustanomi_150_Ekran. Eski /app kullanılmadı.

[150 satır](UST150.csv) numara, bölüm, başlık, akış oku, kabul notu ve PNG yolunu korur. Tüm PNG’ler benzersiz numaralı ve dolu. İçerik olarak yalnız aktif 135 ve 136 sırayla incelendi. 001–097 rotaları AG kaydından. 90 satırda AG’nin 14 haneli özeti _web.png SHA256 başlangıcıyla eşleşti ve _yan_yana.png var. 004/005/006/009 kısmi, 016/017 bayraklı, 022 arşiv. Başlık/rota/yolda örnek veya önizleme işareti bulunan 33 satır ayrıca etiketlendi. Bu işaret bulunmaması üretim bağlantısını kanıtlamaz.

098–105 AG’ye ayrıldı. Sonraki bileşen, API ve test yolları aday eşlemedir. İlgili dosyaların varlığı kontrol edildi, her yolun çalıştığı iddia edilmiyor. 139–144 web yönetimi adayları, 145–150 ürün kararı. Matris tekrar üretimi için M1 kökünde `python -B -X utf8 docs/kanit/ust150-m1/map_ust150.py <GPT-kökü> <RC1-kökü>` çalışır. Komut yalnız M1 CSV dosyasını yeniler.
