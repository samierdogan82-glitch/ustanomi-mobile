<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli' || getenv('USTANOMI_ENV') !== 'test' || !getenv('E2E_TMP')
    || !preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'))) {
    exit(1);
}

$admins = [];
foreach (['A'=>'FINANCE','B'=>'FINANCE','C'=>'SUPPORT','S1'=>'SUPER_ADMIN','S2'=>'SUPER_ADMIN'] as $name=>$role) {
    $pdo->prepare("INSERT INTO admin_users (email,password_hash,full_name,role,is_active,created_at)
        VALUES (?,'disabled',?,?,1,NOW()-INTERVAL 3 DAY)")->execute(["$name@example.invalid",$name,$role]);
    $id = (int)$pdo->lastInsertId();
    $token = bin2hex(random_bytes(32));
    $csrf = bin2hex(random_bytes(32));
    $pdo->prepare("INSERT INTO admin_sessions (admin_user_id,session_token_sha256,csrf_token,totp_verified,ip_address,user_agent,created_at,last_activity_at,expires_at)
        VALUES (?,?,?,1,'127.0.0.1','fixture',NOW(),NOW(),NOW()+INTERVAL 12 HOUR)")->execute([$id,hash('sha256',$token),$csrf]);
    $admins[$name] = compact('id','role','token','csrf')+['linked_user_id'=>null];
}
$api = static function (string $who, array $payload, int $expected=200, bool $valid=true, string $endpoint='finance', ?string $idem=null) use ($admins,$base): array {
    $admin = $admins[$who];
    $get = in_array($payload['action'],['finance_job','payouts','commission','reviews','list'],true);
    $ch = curl_init($base . "/api/admin/$endpoint.php" . ($get ? '?' . http_build_query($payload) : ''));
    $headers = ['Content-Type: application/json','Idempotency-Key: ' . ($idem ?? bin2hex(random_bytes(16)))];
    if ($valid) {
        $headers[] = 'X-Admin-CSRF: '.$admin['csrf'];
    }
    curl_setopt_array($ch,[CURLOPT_RETURNTRANSFER=>true,CURLOPT_HTTPHEADER=>$headers,
        CURLOPT_COOKIE=>'ust_admin='.$admin['token'], CURLOPT_TIMEOUT=>10]);
    if (!$get) {
        curl_setopt($ch,CURLOPT_POSTFIELDS,json_encode($payload+['reason'=>'Synthetic reconciliation test'],JSON_THROW_ON_ERROR));
    }
    $body = curl_exec($ch);
    $code = curl_getinfo($ch,CURLINFO_RESPONSE_CODE);
    $data = json_decode((string)$body,true);
    check($payload['action']." $who HTTP $expected",$code === $expected && is_array($data),$code . ' ' . ($data['error'] ?? 'no code'));
    if (!is_array($data) || $code !== $expected) {
        exit(1);
    }
    return $data;
};
