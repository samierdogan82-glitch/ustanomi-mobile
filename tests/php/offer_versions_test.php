<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/offer-versions.php';

function expect_rejection(string $name, string $exception, callable $run): void
{
    try {
        $run();
    } catch (Throwable $ex) {
        if ($ex instanceof $exception) {
            echo "PASS $name\n";
            return;
        }
        throw $ex;
    }
    throw new LogicException("FAIL $name");
}

$price = ['kind'=>'FINAL', 'validHours'=>24, 'exclusions'=>'Yok', 'laborKurus'=>999,
    'materialKurus'=>1, 'travelKurus'=>0, 'taxKurus'=>1, 'totalKurus'=>1001];
foreach (['laborKurus'=>-1, 'materialKurus'=>1.5, 'travelKurus'=>'0', 'taxKurus'=>null,
          'totalKurus'=>1000, 'kind'=>'OTHER', 'validHours'=>337, 'exclusions'=>' '] as $field=>$value) {
    expect_rejection($field, InvalidArgumentException::class, fn()=>quote_input([$field=>$value] + $price));
}
$current = quote_input($price) + ['status'=>'CURRENT','version'=>3,'validUntil'=>101];
$offer = ['price_kurus'=>1001, 'quote'=>$current];
$pay = ['offerVersion'=>3, 'totalKurus'=>1001];
foreach (['old version'=>['offerVersion'=>2], 'missing'=>['offerVersion'=>null],
          'string version'=>['offerVersion'=>'3'], 'wrong total'=>['totalKurus'=>1000],
          'float total'=>['totalKurus'=>1001.0]] as $name=>$changes) {
    expect_rejection($name, DomainException::class, fn()=>quote_for_payment($offer, $changes + $pay, 100));
}
foreach (['legacy'=>['quote'=>null], 'pending'=>['proposal'=>['validUntil'=>101]],
          'expired'=>['quote'=>['validUntil'=>100]+$current], 'price drift'=>['price_kurus'=>1002],
          'declined'=>['quote'=>['status'=>'DECLINED']+$current],
          'estimate'=>['quote'=>['kind'=>'ESTIMATE']+$current]] as $name=>$changes) {
    expect_rejection($name, DomainException::class, fn()=>quote_for_payment($changes + $offer, $pay, 100));
}
if (quote_for_payment(['proposal'=>['validUntil'=>100]] + $offer, $pay, 100) !== $current) {
    throw new LogicException('FAIL current after expired proposal');
}
echo "PASS exact current after expired proposal\n";
