<?php
declare(strict_types=1);

// Included only by the disposable pilot after a completed fake payment.
if (!isset($cust, $pro, $other, $id) || getenv('USTANOMI_ENV') !== 'test') {
    exit(2);
}
$change->execute([WARRANTY_NONE, $offer['offerId']]);
[$status, $receipt] = $cust->req('GET', "/api/escrow_jobs.php?action=receipt&jobId=$id");
$frozen = $receipt['agreement']['snapshot']['offer'] ?? [];
step('X07 original paid terms preserved', $status === 200 && ($frozen['warranty'] ?? null) === WARRANTY_PRO
    && $frozen['warrantyTerms'] === SERVICE_WARRANTIES[WARRANTY_PRO]);
$change->execute([WARRANTY_PRO, $offer['offerId']]);
$report = ['jobId' => $id, 'kind' => 'DAMAGE'];
call_api($other, 'service_support', $report, 404);
call_api($cust, 'service_support', ['kind' => 'OTHER'] + $report, 400);
$ids = [];
foreach (['DAMAGE','INJURY','REWORK'] as $kind) {
    $response = call_api($cust, 'service_support', ['kind' => $kind] + $report);
    $case = $response['cases'][0];
    $ids[$kind] = (int)$case['id'];
    step("X07 $kind linked to the original contract", $case['kind'] === $kind
        && $response['warranty'] === $frozen['warranty'] && $response['terms'] === $frozen['warrantyTerms']);
}
$reply = call_api($cust, 'service_support', $report);
step('X07 duplicate ignored', count($reply['cases']) === 3);
[$status,$private] = $pro->req('GET', "/api/service_support.php?jobId=$id");
step('X07 reporter isolation', $status === 200 && $private['cases'] === []);
$staff = [];
foreach (['SUPPORT','FINANCE'] as $role) {
    $pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,is_active)
        VALUES (?,'disabled',?,?,1)")->execute(["$role@example.invalid",$role,$role]);
    $adminId = (int)$pdo->lastInsertId();
    $token = bin2hex(random_bytes(32));
    $csrf = bin2hex(random_bytes(32));
    $pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at)
        VALUES (?,?,?,1,'127.0.0.1','fixture',NOW(),NOW(),NOW()+INTERVAL 12 HOUR)")->execute([$adminId,hash('sha256',$token),$csrf]);
    $staff[$role] = compact('adminId','token','csrf');
}
$desk = static function (?array $body, int $expected=200, string $role='SUPPORT', bool $valid=true) use ($staff,$base): array {
    $who = $staff[$role];
    $curl = curl_init($base . '/api/admin/service_support.php');
    $headers = ['Content-Type: application/json'];
    if ($valid) {
        $headers[] = 'X-Admin-CSRF: '.$who['csrf'];
    }
    curl_setopt_array($curl,[CURLOPT_RETURNTRANSFER=>true, CURLOPT_HTTPHEADER=>$headers,
        CURLOPT_COOKIE=>'ust_admin='.$who['token'], CURLOPT_TIMEOUT=>10]);
    if ($body !== null) {
        curl_setopt($curl,CURLOPT_POSTFIELDS,json_encode($body,JSON_THROW_ON_ERROR));
    }
    $data = json_decode((string)curl_exec($curl),true);
    $code = curl_getinfo($curl,CURLINFO_RESPONSE_CODE);
    step("X07 $role support HTTP $code expected $expected", $code === $expected && is_array($data));
    return $data;
};
$desk(null,403,'FINANCE');
$queue = $desk(null)['rows'];
step('X07 injury first and only necessary terms disclosed', count($queue) === 3 && $queue[0]['kind'] === 'INJURY'
    && $queue[0]['terms'] === $frozen['warrantyTerms'] && !isset($queue[0]['snapshot_json']));
$resolve = ['caseId'=>$ids['INJURY'],'kind'=>'INJURY','confirmed'=>true];
$desk($resolve,403,'SUPPORT',false);
$link = $pdo->prepare('UPDATE admin_users SET linked_user_id = ? WHERE id = ?');
$link->execute([$cust->id, $staff['SUPPORT']['adminId']]);
step('X07 own case hidden from staff', $desk(null)['rows'] === []);
$desk($resolve,403);
$link->execute([null, $staff['SUPPORT']['adminId']]);
$desk(['kind'=>'DAMAGE'] + $resolve,409);
$desk(['confirmed'=>false] + $resolve,400);
foreach ($ids as $kind=>$caseId) {
    $desk(['caseId'=>$caseId,'kind'=>$kind,'confirmed'=>true]);
}
$desk($resolve);
$reply = call_api($cust,'service_support',$report);
step('X07 three distinct resolutions and no reopen', count($reply['cases']) === 3
    && array_column($reply['cases'],'outcome') === ['REMEDY_CONFIRMED','SAFETY_HANDOFF','REMEDY_CONFIRMED']);
step('X07 queue empty and audit once per resolution', $desk(null)['rows'] === []
    && (int)$pdo->query("SELECT COUNT(*) FROM admin_audit_log WHERE action='SUPPORT_RESOLVED'")->fetchColumn() === 3);
step('X07 no financial changes', $pdo->query("SELECT status FROM escrow_transactions WHERE service_request_id=$id")->fetchAll(PDO::FETCH_COLUMN) === ['RELEASED_TO_MASTER']);
