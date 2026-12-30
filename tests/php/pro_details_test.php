<?php

declare(strict_types=1);

// Run: php tests/php/pro_details_test.php   (exit code 1 on failure)

require_once __DIR__ . '/../../includes/pro-details.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

// --- Hours ---
$h = pro_hours_validate('auto', 8, 20);
check('valid hours', $h['errors'] === [] && $h['values'] === ['mode' => 'AUTO', 'openHour' => 8, 'closeHour' => 20]);
check('string hours accepted', pro_hours_validate('OPEN', '9', '18')['values'] === ['mode' => 'OPEN', 'openHour' => 9, 'closeHour' => 18]);
check('midnight close (24) ok', pro_hours_validate('AUTO', 0, 24)['errors'] === []);
check('unknown mode rejected', isset(pro_hours_validate('MAYBE', 8, 20)['errors']['availabilityMode']));
check('close before open rejected', isset(pro_hours_validate('AUTO', 20, 8)['errors']['hours']));
check('equal hours rejected', isset(pro_hours_validate('AUTO', 9, 9)['errors']['hours']));
check('out of range rejected', isset(pro_hours_validate('AUTO', 8, 25)['errors']['hours']) && isset(pro_hours_validate('AUTO', 24, 24)['errors']['hours']));
check('non-numeric rejected', isset(pro_hours_validate('AUTO', '8.5', 20)['errors']['hours']) && isset(pro_hours_validate('AUTO', null, 20)['errors']['hours']));
check('invalid input yields no values', pro_hours_validate('AUTO', 20, 8)['values'] === []);

// --- Price item ---
check('item kept as stored shape', pro_price_item(['title' => ' Boya (m²) ', 'priceTl' => 250, 'pricingType' => 'starting_from', 'durationLabel' => '1 gün'])
    === ['title' => 'Boya (m²)', 'priceTl' => 250.0, 'pricingType' => 'STARTING_FROM', 'durationLabel' => '1 gün']);
check('numeric string price ok, 2 decimals', pro_price_item(['title' => 'x', 'priceTl' => '199.999'])['priceTl'] === 200.0);
check('unknown pricing type -> FIXED', pro_price_item(['title' => 'x', 'priceTl' => 1, 'pricingType' => 'FREE'])['pricingType'] === 'FIXED');
check('empty title rejected', pro_price_item(['title' => '  ', 'priceTl' => 10]) === null);
check('61-char title rejected', pro_price_item(['title' => str_repeat('ç', 61), 'priceTl' => 10]) === null);
check('60-char title ok', pro_price_item(['title' => str_repeat('ç', 60), 'priceTl' => 10]) !== null);
check('zero / negative / huge price rejected', pro_price_item(['title' => 'x', 'priceTl' => 0]) === null && pro_price_item(['title' => 'x', 'priceTl' => -5]) === null && pro_price_item(['title' => 'x', 'priceTl' => 1000001]) === null);
check('non-numeric price rejected', pro_price_item(['title' => 'x', 'priceTl' => 'ucuz']) === null && pro_price_item(['title' => 'x']) === null);
check('control chars stripped from title', pro_price_item(['title' => "Boya\x00\x07 işi", 'priceTl' => 1])['title'] === 'Boya işi');
check('angle brackets are stripped, ampersand kept', (pro_price_item(['title' => '<i>Boya</i> & badana', 'priceTl' => 1])['title'] ?? '') === 'iBoya/i & badana');
check('unknown keys are not stored', array_keys(pro_price_item(['title' => 'x', 'priceTl' => 1, 'html' => '<b>'])) === ['title', 'priceTl', 'pricingType']);
check('non-array row rejected', pro_price_item('x') === null);

// --- Strict validation (what a pro submits) ---
$ok = pro_price_menu_validate([['title' => 'A', 'priceTl' => 100], ['title' => 'B', 'priceTl' => 50, 'pricingType' => 'HOURLY']]);
check('valid menu', $ok['errors'] === [] && count($ok['items']) === 2);
check('empty menu is valid (clears it)', pro_price_menu_validate([]) === ['errors' => [], 'items' => []]);
$bad = pro_price_menu_validate([['title' => 'A', 'priceTl' => 100], ['title' => '', 'priceTl' => 5]]);
check('one bad row rejects the whole menu and names the row', $bad['items'] === [] && str_starts_with($bad['errors']['priceMenu'], '2. kalem'));
check('more than 12 rows rejected', isset(pro_price_menu_validate(array_fill(0, 13, ['title' => 'A', 'priceTl' => 1]))['errors']['priceMenu']));
check('12 rows ok', pro_price_menu_validate(array_fill(0, 12, ['title' => 'A', 'priceTl' => 1]))['errors'] === []);
check('non-list rejected', isset(pro_price_menu_validate(['a' => ['title' => 'A', 'priceTl' => 1]])['errors']['priceMenu']) && isset(pro_price_menu_validate('x')['errors']['priceMenu']) && isset(pro_price_menu_validate(null)['errors']['priceMenu']));

// --- Lenient read (what is shown) ---
check('null / empty / garbage read as empty', pro_price_menu_read(null) === [] && pro_price_menu_read('') === [] && pro_price_menu_read('{not json') === []);
$read = pro_price_menu_read((string)json_encode([['title' => 'A', 'priceTl' => 100], ['label' => 'eski biçim'], ['title' => 'B', 'priceTl' => 5]]));
check('unusable stored rows are skipped', array_column($read, 'title') === ['A', 'B']);
check('read is capped at 12', count(pro_price_menu_read((string)json_encode(array_fill(0, 30, ['title' => 'A', 'priceTl' => 1])))) === 12);

// --- Open now ---
check('AUTO inside hours', pro_open_now('AUTO', 8, 20, 8) && pro_open_now('AUTO', 8, 20, 19));
check('AUTO outside hours', !pro_open_now('AUTO', 8, 20, 7) && !pro_open_now('AUTO', 8, 20, 20));
check('OPEN / 24-7 always, CLOSED never', pro_open_now('OPEN', 8, 20, 3) && pro_open_now('ON_DUTY_24_7', 8, 20, 3) && !pro_open_now('CLOSED', 0, 24, 12));
check('istanbul hour is UTC+3', pro_istanbul_hour(gmmktime(21, 30, 0, 12, 1, 2026)) === 0 && pro_istanbul_hour(gmmktime(5, 0, 0, 12, 1, 2026)) === 8);

echo PHP_EOL . ($failures === 0 ? 'ALL PASS' : "$failures FAILURE(S)") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
