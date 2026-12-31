"""Read only the reference index, names and AG's status/evidence. Write the CSV here."""
import csv
import hashlib
import re
import sys
from pathlib import Path

root, rc = map(Path, sys.argv[1:])
here = Path(__file__).resolve().parent
base = here.parents[2]
index = root / 'Ustanomi_150_Ekran' / 'Ekran_Dizini.txt'
status = rc / 'UST150_DURUM.md'
refs = [list(map(str.strip, line.split('|'))) for line in index.read_text(encoding='utf-8-sig').splitlines()
        if re.match(r'^\d{3}\s*\|', line)]
assert [row[0] for row in refs] == [f'{i:03}' for i in range(1, 151)]
images = list(index.parent.rglob('*.png'))
png = {f.name[:3]: f for f in images}
assert len(images) == len(png) == 150 and all(png[r[0]].stat().st_size for r in refs)
ag = {}
for line in status.read_text(encoding='utf-8-sig').splitlines():
    if re.match(r'^\| .*?\d{3}.*? \|', line):
        cols = [v.strip().replace(chr(96), '') for v in line.split('|')]
        if re.fullmatch(r'\d{3}', cols[1]):
            ag[int(cols[1])] = cols

# Each item names an existing implementation boundary, not proof of a production route.
groups = [
(6,'send_otp verify_otp me','auth','OTP süre/yenileme, ayrı rıza, askı ve misafir'),
(10,'feature_flags','profile','Geri dönüş, çevrimdışı durum ve tema kalıcılığı'),
(22,'talent_feed social','feed','Medya yükü, görünürlük, engel ve şikâyet girişi'),
(32,'search_marketplace stories','stories','Meram + kategori, boş sonuç, sayfalama'),
(42,'pro_public reviews social','business_profile','Profil gizliliği, takip ve engel tutarlılığı'),
(53,'leads pro_offers checkout','checkout_consent','Talep → sürümlü teklif → kuruş ve onay doğrulaması'),
(64,'leads pro_offers offer_revision','lead_lifecycle','İlçe/meslek yetkisi, eskimiş teklif ve eşzamanlılık'),
(69,'checkout escrow_jobs','checkout_consent','T10 çift cihaz, tekrar, bekleyen ödeme ve dönüş'),
(80,'escrow_jobs service_support reviews','lead_schedule','Teslim, uyuşmazlık, iade ve hakediş yetkisi'),
(87,'dm_chat_escrow notifications','dm_report','DM alıcı sınırı, ek ve okundu bağlantısı'),
(97,'me pro_showcase','profile_edit','Rol, taslak ve kayıt sonrası sunucudan tekrar okuma'),
(105,'me notifications social delete_account','ust150_t10_098_105','AG render, odak, geri, tercih kalıcılığı ve silme yetkisi'),
(112,'talent_video_upload talent_photo_upload','upload','Cihaz izni, sıkıştırma, kesinti, yeniden deneme ve temizleme'),
(125,'stories story_media','stories','Süre, izleyici/yakın arkadaş yetkisi, kaldırılan medya ve önbellek'),
(130,'auth_kyc upload_document','become_pro','KYC pilot kapısı, belge gizliliği ve ret sonrası yenileme'),
(132,'pro_payout_profile','payout_profile','Banka hesabı yetkisi ve onay durumu'),
(134,'me','legal','Metin sürümü, kabul kaydı ve hukuk onayı'),
(136,'report_content report_status','report_receipt','M1 yerel. AG kabuğu, cihaz, engelleme ve görsel karşılaştırma açık'),
(138,'service_support','lead_lifecycle','İşe bağlı destek genel destek değildir. Askıda hesap ve itiraz sözleşmesi eksik'),
(144,'','','Yönetim API adayı. Mobil rota kanıtı yok. Ayrı yönetici oturumu, izin, CSRF ve denetim gerekli'),
(150,'','','Sonraki ürün. Pilot dışı, ürün siparişi hizmet ödemesinden ayrı tutulmalı')]
paths = {
 **dict.fromkeys(range(98,106),'profile/settings_preview_screens'),
 106:'upload/upload_screen',107:'upload/recorder_screen',108:'upload/clip_edit_screen',
 109:'upload/photo_upload_screen',110:'upload/upload_repository',111:'upload/drafts_screen',112:'upload/drafts_screen',
 113:'stories/story_upload_screen',114:'stories/story_sticker',115:'stories/story_sticker',
 **dict.fromkeys(range(116,121),'stories/story_viewer_screen'),
 **dict.fromkeys(range(121,125),'stories/highlights'),125:'stories/close_friends_screen',
 **dict.fromkeys(range(126,129),'pro_onboarding/become_pro_screen'),129:'pro_onboarding/kyc_status_card',
 130:'pro_onboarding/kyc_documents_repository',131:'pro_onboarding/payout_profile_screen',
 132:'pro_onboarding/payout_profile_screen',133:'legal/legal_screen',134:'legal/legal_texts',
 135:'moderation/report_sheet',136:'moderation/report_sheet',137:'jobs/service_support',138:'jobs/service_support'}
admin = 'dashboard kyc moderation disputes finance audit'.split()
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

data = []
for number, group, title, action, note in refs:
    n = int(number)
    _, apis, test, gap = next(g for g in groups if n <= g[0])
    files = [f'api/{v}.php' for v in apis.split()]
    area = base if n in (135,136) else rc
    owner = 'AG · mevcut'
    route = 'Aday bileşen, rota doğrulanmadı'
    proof = ''
    if n <= 97:
        row = ag[n]
        route = row[3]
        path = re.split('[, +]', row[4])[0]
        kind = 'AG kaydı · ' + row[5].strip('*').split(' (')[0]
        if re.search('preview|örnek|temsili|önizleme', ' '.join(row[2:5]), re.I):
            kind += ' · örnek/önizleme izi'
            gap = 'Gerçek API bağlantısını kanıtla. ' + gap
        if 'GEÇTİ' in row[5]:
            web = rc / 'docs/kanit/ust150' / (number + '_web.png')
            side = web.with_name(number + '_yan_yana.png')
            prefix = re.search('[0-9a-fA-F]{14}',row[6])
            if web.is_file() and prefix and digest(web).startswith(prefix[0].lower()) and side.is_file():
                proof = web.name + ' SHA256 ' + digest(web) + ' + ' + side.name
            else:
                proof = 'TEKRAR KONTROL'
        if n in [4,5,6,9]: gap = 'Chrome görüntüsü eksik. ' + gap
        if n in [16,17,22]:
            gap = 'Kapalı veya arşiv. Pilotta açma.'
            files, test = [], ''
    elif n <= 138:
        if n in (111,112): files=[]
        if n==109: files=['api/talent_photo_upload.php']
        if n==106: files=['api/talent_video_upload.php']
        path = 'flutter_app/lib/features/' + paths[n] + '.dart'
        kind, owner = 'Statik aday', 'Atama bekler'
        if n <= 105: kind, owner = 'Aktif doğrulama, sonuç bekleniyor','AG · münhasır'
        if n in (135,136):
            kind, owner, route = 'Yerel sentetik doğrulama', 'Codex · M1', 'showReportSheet → ReportSheet → kayıt veya takip'
    elif n <= 144:
        path = 'admin/admin-app.js'
        files = ['api/admin/'+admin[n-139]+'.php']
        kind, owner = 'Web yönetimi / mobil öneri','Operasyon · atama bekler'
    else:
        path = '—'
        route, kind, owner = 'Rota atanmadı','Kapsam dışı','Ürün kararı'
        if n == 145: files = ['api/admin/live.php']
        if n in (146,148): files = ['api/social_commerce_sync.php']
    if 41 <= n <= 105:
        for candidate in sorted((rc / 'flutter_app/test').glob('ust150_t*_test.dart')):
            matched = re.fullmatch(r'ust150_t[0-9]+[a-z]?_(\d{3})(?:_(\d{3}))?_test',candidate.stem)
            if matched and int(matched[1]) <= n <= int(matched[2] or matched[1]):
                test = candidate.stem.removesuffix('_test')
                break
    test = {1:'onboarding',2:'login_mode',3:'otp_login_screen',4:'consent',5:'consent',8:'create_sheet',
            10:'settings',13:'feed_overlay',15:'comment_threads',18:'hashtags',19:'feed_page',20:'feed_overlay',
            **dict.fromkeys(range(23,33),'explore'),24:'explore_taxonomy',27:'explore_filters',30:'stories',
            33:'feed_profile_nav',37:'reviews',38:'reviews',39:'social',40:'block',107:'recorder',108:'clip_edit',
            109:'photo_posts',111:'drafts',112:'drafts',114:'story_stickers',115:'story_stickers',
            **dict.fromkeys(range(121,125),'story_highlights'),125:'close_friends',
            137:'',138:''}.get(n,test)
    testfile = 'flutter_app/test/' + test + '_test.dart' if test else ''
    required = [f for f in [path, *files, testfile] if f and f!='—']
    missing = ', '.join(f for f in required if not (area / f).is_file())
    data.append([number,group,title,action,note,png[number].relative_to(root).as_posix(),
                 'M1' if area==base else 'RC1',route,path,' + '.join(files),testfile,kind,proof,missing,owner,gap])
with (here / 'UST150.csv').open('w',encoding='utf-8-sig',newline='') as out:
    writer=csv.writer(out,delimiter=';',lineterminator='\n')
    writer.writerow('No;Bölüm;GPT başlık;Geçiş;Kabul notu;Kaynak PNG;Dizin;Rota veya bağ;Ana bileşen adayı;API bağımlılık adayı;İlgili test adayı;Kanıt sınıfı;AG disk izi;Eksik yol;Sahip;Açık kapı'.split(';'))
    writer.writerows(data)
print('rows',len(data),'web matches',sum('SHA256' in d[12] for d in data),'missing',set(d[13] for d in data if d[13]))
print('index',digest(index),'AG status',digest(status))
