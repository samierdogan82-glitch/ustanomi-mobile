<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/settlement.php';

function verify_settlement(string $label, bool $ok): void
{
    echo ($ok ? 'PASS ' : 'FAIL ') . $label . PHP_EOL;
    if (!$ok) {
        exit(1);
    }
}
function blocked(string $error, callable $action): void
{
    try {
        $action();
    } catch (DomainException $ex) {
        verify_settlement($error, $ex->getMessage() === $error);
        return;
    }
    verify_settlement($error, false);
}
$input = ['tax_status'=>'WITHHOLD','vat_kurus'=>41667,'provider_fee_kurus'=>2500,'tax_evidence'=>'TEST-CPA',
    'accountant_ref'=>'TEST-REVIEW','service_invoice'=>'TEST-SERVICE','commission_invoice'=>'TEST-COMMISSION','provider_statement'=>'TEST-COST'];
$calc = static fn (array $overrides) => settlement_calculate(250000,0,30000,$overrides+$input);
$s = $calc([]);
verify_settlement('T13 post-commission share 220000, bank net 215417', $s['bank_net_kurus'] === 215417
    && $s['base_kurus'] === 208333 && $s['withheld_kurus'] === 2083);
$other = settlement_calculate(250000,0,34000,$input);
verify_settlement('commission leaves tax base unchanged', $other['base_kurus'] === $s['base_kurus'] && $other['withheld_kurus'] === 2083);
$exempt = $calc(['tax_status'=>'EXEMPT','exemption_reason'=>'Synthetic approved exception']);
verify_settlement('documented exception', $exempt['withheld_kurus'] === 0 && $exempt['bank_net_kurus'] === 217500);
blocked('EXEMPTION_REASON_REQUIRED',fn ()=>$calc(['tax_status'=>'EXEMPT']));
blocked('TAX_STATUS_REQUIRED',fn ()=>$calc(['tax_status'=>'UNKNOWN']));
blocked('INVALID_DOCUMENT_REFERENCE',fn ()=>$calc(['service_invoice'=>'']));
blocked('INVALID_DOCUMENT_REFERENCE',fn ()=>$calc(['tax_evidence'=>null]));
blocked('INVALID_KURUS',fn ()=>$calc(['vat_kurus'=>1.2]));
blocked('INVALID_SETTLEMENT_BASE',fn ()=>$calc(['vat_kurus'=>250001]));
blocked('NONPOSITIVE_BANK_NET',fn ()=>$calc(['provider_fee_kurus'=>220000]));
blocked('VAT_RATE_REVIEW_REQUIRED',fn ()=>$calc(['vat_kurus'=>41666]));
blocked('PROVIDER_FEE_LIMIT',fn ()=>$calc(['provider_fee_kurus'=>3501]));
verify_settlement('provider fee cap inclusive', $calc(['provider_fee_kurus'=>3500])['provider_fee_kurus']===3500);
$small = ['vat_kurus'=>10,'provider_fee_kurus'=>0]+$input;
verify_settlement('round half up only at final kurus', settlement_calculate(59,0,1,$small)['withheld_kurus'] === 0
    && settlement_calculate(60,0,1,$small)['withheld_kurus'] === 1);
$items = [['tx_id'=>1,'master_id'=>7,'pro_net_kurus'=>220000]+$s, ['tx_id'=>2,'master_id'=>7,'pro_net_kurus'=>220000]+$s];
blocked('PARTIAL_BANK_TRANSFER_RESULT',fn ()=>settlement_bank_result($items,[1],215417));
blocked('BANK_AMOUNT_MISMATCH',fn ()=>settlement_bank_result($items,[],440000));
verify_settlement('bank result and notification agree', settlement_bank_result($items,[],430834)['bank'] === 430834
    && payout_net_by_pro($items) === [7=>430834]);
verify_settlement('failed transfer returned in full', settlement_bank_result($items,[1,2],0)['bank'] === 0);
$profile = ['user_id'=>7,'status'=>'ACTIVE','provider'=>'PAYTR','sub_merchant_key'=>'TEST-7','provider_acceptance_ref'=>'TEST-REF',
    'provider_accepted_at'=>'2020-01-01 00:00:00','transfer_method'=>'BANK_FILE','legal_name'=>'Test','iban_encrypted'=>'fixture'];
$file = payout_bank_rows($items,[7=>$profile],static fn ($blob)=>'TR00','TEST');
verify_settlement('file uses net after deductions', $file['rows'][0]['kurus'] === 430834);
