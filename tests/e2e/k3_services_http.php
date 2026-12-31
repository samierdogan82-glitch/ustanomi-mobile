<?php
declare(strict_types=1);
if (!isset($search, $draft, $checkout, $pro, $other, $second) || getenv('USTANOMI_ENV') !== 'test') {
    exit(2);
}

$update = ['action'=>'update_profile', 'fullName'=>'Test Usta', 'city'=>'Konya',
    'serviceDistricts'=>['Karatay','Meram'], 'professionTitle'=>'Mobilya ustası', 'workMode'=>'ONSITE'];
call_api($pro, 'me', ['serviceDistricts'=>['Meram','Kadıköy']] + $update, 400);
call_api($pro, 'me', ['professionTitle'=>'Uydurma Meslek'] + $update, 400);
// K3-5: Mobilya Montaj must not match Özel Mobilya & İç Mimari
call_api($pro, 'me', ['professionTitle'=>'Mobilya Montaj'] + $update);
$profile = call_api($pro, 'me', $update)['user'];
step('K3 profile keeps primary and extra district', $profile['district'] === 'Karatay'
    && $profile['serviceDistricts'] === $update['serviceDistricts']);
// Verify Mobilya Montaj pro does not see Özel Mobilya lead
call_api($other, 'me', ['professionTitle'=>'Mobilya Montaj'] + $update);
$multi = ['district'=>'Meram', 'visitKind'=>'SURVEY', 'slotStart'=>$startAt+86400,
    'slotEnd'=>$startAt+3*86400+3600] + $draft;
$meram = call_api($cust,'leads',$multi,201)['lead'];
$mid = $meram['leadId'];
step('K3 multi-day survey, secondary district and legacy title', count($search($pro,$mid)) === 1
    && $meram['visitKind'] === 'SURVEY' && $meram['slotEnd'] === $multi['slotEnd']);
// R-5: outside-district exclusion explicitly verified alongside profession exclusion.
call_api($other, 'me', ['serviceDistricts'=>['Selçuklu'], 'professionTitle'=>'Özel Mobilya & İç Mimari'] + $update);
step('K3 Meram excluded outside coverage', !$search($other,$mid));
call_api($other, 'me', ['professionTitle'=>'Mobilya Montaj'] + $update);
step('K3 Mobilya Montaj excluded from Özel Mobilya', !$search($other,$mid));
call_api($other,'me',['professionTitle'=>'Klima & Kombi']+$update);
step('K3 same area but wrong profession', !$search($other,$mid));
call_api($other,'pro_offers',['leadId'=>$mid]+$bid,409);
call_api($cust,'leads',['targetProUserId'=>$other->id]+$multi,409);
$cooling = call_api($cust,'leads',['category'=>'Klima & İklimlendirme']+$multi,201)['lead'];
step('K3 old climate title matches only climate', count($search($other,$cooling['leadId']))===1
    && !$search($pro,$cooling['leadId']));
// The workshop purchase uses the second fixture customer, independent of X09's checkout quota.
$auto = ['serviceLocation'=>'WORKSHOP','category'=>'Oto Detailing & Kaplama','serviceTitle'=>'PPF kaplama',
    'visitKind'=>'START','details'=>'Araç yüzeyine film uygulanacak.'] + $multi;
call_api($second,'leads',$auto,400);
unset($auto['privateAddress']);
$autoLead = call_api($second,'leads',$auto,201)['lead'];
$aid = $autoLead['leadId'];
$trade = ['professionTitle'=>'Oto Detailing & Kaplama'] + $update;
call_api($pro,'me',$trade);
step('K3 onsite pro cannot take workshop work', !$search($pro,$aid));
// K3-5: WORKSHOP without valid workshopAddress rejected (400)
call_api($pro, 'me', ['workMode'=>'WORKSHOP', 'workshopAddress'=>''] + $trade, 400);
$address = 'Test Atölyesi 42 Karatay';
$workshop = ['workMode'=>'WORKSHOP','workshopAddress'=>$address] + $trade;
$saved = call_api($pro,'me',$workshop)['user'];
$listed = $search($pro,$aid);
step('K3 workshop without public address', $saved['hasWorkshopAddress'] && !isset($saved['workshopAddress'])
    && count($listed) === 1 && $listed[0]['serviceLocation'] === 'WORKSHOP'
    && !str_contains(json_encode($listed, JSON_UNESCAPED_UNICODE), $address)
    && !(int)$pdo->query("SELECT COUNT(*) FROM lead_addresses WHERE lead_id=$aid")->fetchColumn());
$quote = call_api($pro,'pro_offers',['leadId'=>$aid]+$bid,201)['offer'];
$buy = ['leadId'=>$aid,'offerId'=>$quote['offerId'],'subMerchantId'=>$quote['subMerchantId'],
    'idempotencyKey'=>bin2hex(random_bytes(12))]+$checkout;
call_api($pro,'me',['professionTitle'=>'Tadilat & Dekorasyon']+$workshop);
call_api($second,'checkout',$buy,409);
call_api($pro,'me',$workshop);
$paidId = call_api($second,'checkout',$buy)['jobId'];
call_api($pro,'me',['workshopAddress'=>'Yeni adres 43']+$workshop);
foreach ([$second, $pro] as $party) {
    $paidJob = array_column(call_api($party,'escrow_jobs',null)['requests'],null,'id')[$paidId];
    step('K3 authorized party sees checkout snapshot', $paidJob['service_location']==='WORKSHOP'
        && $paidJob['private_address']===$address && $paidJob['visit_kind']==='START');
}
step('K3 multi-day calendar conflict', !$search($pro,call_api($second,'leads',
    ['slotStart'=>$startAt+2*86400,'slotEnd'=>$startAt+2*86400+3600]+$auto,201)['lead']['leadId']));
// R-4: creating a pro_social_profiles row for the first time requires professionTitle (no silent default).
$pdo->prepare("DELETE FROM pro_social_profiles WHERE user_id = ?")->execute([$other->id]);
call_api($other, 'me', ['action'=>'update_profile', 'fullName'=>'Yeni Usta', 'handle'=>'yeni_usta_r4', 'city'=>'Konya'], 400);
step('R-4 first profile create without professionTitle leaves no row',
    (int)$pdo->query("SELECT COUNT(*) FROM pro_social_profiles WHERE user_id={$other->id}")->fetchColumn() === 0);
$createdR4 = call_api($other, 'me', ['action'=>'update_profile', 'fullName'=>'Yeni Usta', 'handle'=>'yeni_usta_r4',
    'city'=>'Konya', 'professionTitle'=>'Elektrik'])['user'];
step('R-4 first profile create with explicit professionTitle succeeds',
    ($createdR4['professionTitle'] ?? '') === 'Elektrik'
    && (int)$pdo->query("SELECT COUNT(*) FROM pro_social_profiles WHERE user_id={$other->id}")->fetchColumn() === 1);
