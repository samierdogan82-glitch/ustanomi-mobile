<?php
declare(strict_types=1);

// Only loaded in isolated.py's temporary API copy. No external HTTP transport.
function fixture_paytr(): PaytrGateway
{
    $dir = getenv('E2E_TMP');
    $seed = (string)getenv('USTANOMI_ID_HASH_KEY');
    return new PaytrGateway('fixture', $seed, $seed, true, static function (string $url, array $fields) use ($dir): ?string {
        if (db()->inTransaction()) {
            throw new LogicException('Provider called inside transaction');
        }
        $mode = file_get_contents("$dir/mock-paytr");
        if ($url === PAYTR_TOKEN_URL) {
            file_put_contents("$dir/tokens", "token\n", FILE_APPEND);
            if ($mode === 'change') {
                db()->exec("UPDATE pro_offers SET state='REJECTED' WHERE state='PENDING'");
            }
            return json_encode(['status'=>'success','token'=>bin2hex(random_bytes(12))]);
        }
        if ($url === PAYTR_REFUND_URL) {
            $row = array_intersect_key($fields, array_flip(['merchant_oid','return_amount','reference_no']));
            file_put_contents("$dir/refunds", json_encode($row)."\n", FILE_APPEND);
            if ($mode === 'change-job') {
                db()->prepare("UPDATE service_requests r JOIN escrow_transactions t ON t.service_request_id=r.id
                    SET r.escrow_status='PAYMENT_FAILED' WHERE t.provider_reference=?")->execute([$fields['merchant_oid']]);
            }
            return $mode === 'lost' ? null : json_encode(['status'=>'success']+$row);
        }
        if ($url !== PAYTR_STATUS_URL || $mode === 'offline') {
            return null;
        }
        $q = db()->prepare('SELECT collected_kurus FROM escrow_transactions WHERE provider_reference=?');
        $q->execute([$fields['merchant_oid']]);
        $paid = (int)$q->fetchColumn();
        $returns = [];
        foreach (is_file("$dir/refunds") ? file("$dir/refunds") : [] as $line) {
            $row = json_decode($line,true);
            if ($row['merchant_oid'] === $fields['merchant_oid']) {
                $returns[] = $row;
            }
        }
        return json_encode(['status'=>'success','currency'=>'TL','test_mode'=>'1','payment_amount'=>'500.00',
            'payment_total'=>paytr_kurus_to_decimal($paid),'taksit'=>'0','returns'=>$returns]);
    });
}
