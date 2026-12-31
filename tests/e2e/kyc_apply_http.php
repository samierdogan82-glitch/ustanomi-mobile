<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli' || getenv('USTANOMI_ENV') !== 'test' || !getenv('E2E_TMP')
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(2);
}
require __DIR__ . '/job_clients.php';

$endpoint = '/api/me.php';
$file = static function (AppClient $actor, string $category): int {
    // One empty page fixture, never a real identity scan.
    $data = "%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n"
        . "2 0 obj\n<< /Type /Pages /Count 0 /Kids [] >>\nendobj\n"
        . str_repeat("% synthetic\n", 128) . "%%EOF\n";
    [$code, $json] = $actor->req('POST', '/api/upload_document.php', [
        'doc_category'=>$category,
        'document'=>new CURLStringFile($data, 'fixture.pdf', 'application/pdf'),
    ]);
    check("private $category upload", $code===201 && ($json['success']??false) && (int)($json['id']??0)>0
        && array_key_exists('url',$json) && $json['url']===null, (string)$code);
    check('document id positive',(int)($json['id']??0)>0);
    return (int)($json['id']??0);
};
$identity=$file($cust,'ID_CARD');
$certificate=$file($cust,'CERTIFICATE');
$foreign=$file($other,'ID_CARD');
$form=[
    'action'=>'become_pro','fullName'=>'Test Usta','tckn'=>'10000000146',
    'city'=>'Konya','serviceDistricts'=>['Selçuklu','Meram'],'professionTitle'=>'Özel Mobilya & İç Mimari',
    'handle'=>'usta_test_126','documentIds'=>[$identity,$certificate],'escrowConsent'=>true,
];
$guest=new AppClient($base);
check('no CSRF', $guest->req('POST',$endpoint,$form)[0]===403);
$guest->fetchCsrf();
check('no session', $guest->req('POST',$endpoint,$form)[0]===401);
check('reject document from another account', $cust->req('POST',$endpoint,['documentIds'=>[$foreign]]+$form)[0]===400);
check('explicit consent required', $other->req('POST',$endpoint,['escrowConsent'=>false]+$form)[0]===400);
check('no application after validation failures', (int)$pdo->query('SELECT COUNT(*) FROM user_kyc_identities')->fetchColumn()===0);
[$code,$result]=$cust->req('POST',$endpoint,$form);
$user=$result['user']??[];
check('126 to 129', $code===200 && ($user['role']??null)==='MASTER'
    && ($user['kycStatus']??null)==='PENDING_REVIEW' && empty($user['isVerifiedMaster']), (string)$code . ' ' . implode(',',array_keys($result['errors']??[])));
check('private identity omitted', $user && !str_contains(json_encode($user),$form['tckn'])
    && !array_intersect(['tckn','documentIds','stored_filename','tckn_sha256'],array_keys($user)));
check('Konya multi district round trip', ($user['serviceDistricts']??[])===$form['serviceDistricts']);
check('pending conflict', $cust->req('POST',$endpoint,$form)[0]===409);
$read=static function () use ($cust,$endpoint): array {
    [$code,$data]=$cust->req('GET',$endpoint);
    check('authenticated status refresh',$code===200);
    return $data['user']??[];
};
check('no instant approval', ($read()['kycStatus']??null)==='PENDING_REVIEW');
$set=$pdo->prepare('UPDATE user_kyc_identities SET kyc_status=?, rejection_reason=? WHERE user_id=?');
$set->execute(['REJECTED','Belge okunmuyor',$cust->id]);
$rejected=$read();
check('130 reason', ($rejected['kycStatus']??null)==='REJECTED' && ($rejected['rejectionReason']??null)==='Belge okunmuyor');
$replacement=$file($cust,'ID_CARD');
[$code,$retry]=$cust->req('POST',$endpoint,['documentIds'=>[$replacement]]+$form);
check('correction to pending', $code===200 && ($retry['user']['kycStatus']??null)==='PENDING_REVIEW' && empty($retry['user']['rejectionReason']), (string)$code);
$row=$pdo->query('SELECT document_id,certificate_document_id FROM user_kyc_identities')->fetchAll();
check('single replacement',count($row)===1 && (int)$row[0]['document_id']===$replacement && $row[0]['certificate_document_id']===null);
$set->execute(['VERIFIED_ALGORITHMIC',null,$cust->id]);
$pdo->prepare('UPDATE users SET is_verified_master=1 WHERE id=?')->execute([$cust->id]);
check('approved projection', ($read()['kycStatus']??null)==='APPROVED');
check('approved cannot reapply', $cust->req('POST',$endpoint,$form)[0]===409);
exit($fail?1:0);
