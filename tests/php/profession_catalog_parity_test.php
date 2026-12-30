<?php
declare(strict_types=1);

// R-6: Bidirectional parity check between PHP SERVICE_PROFESSIONS / SERVICE_ALIASES
// and Flutter flutter_app/lib/core/professions.dart kProfessionClusters.

require_once __DIR__ . '/../../includes/service-areas.php';

$failures = 0;
function check(string $name, bool $ok, string $detail = ''): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $detail === '' ? '' : " -> $detail") . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$dartPath = __DIR__ . '/../../flutter_app/lib/core/professions.dart';
$dartSrc  = (string)file_get_contents($dartPath);
$start    = strpos($dartSrc, 'const List<ProfessionCluster> kProfessionClusters');
check('professions.dart defines kProfessionClusters', $start !== false);

$block = $start !== false ? substr($dartSrc, $start) : '';
$end   = strpos($block, "\n];");
$block = $end !== false ? substr($block, 0, $end) : $block;

preg_match_all('/<String>\s*\[(.*?)\]/s', $block, $lists);
$dartProfessions = [];
foreach ($lists[1] as $listBody) {
    preg_match_all("/'([^']+)'/", $listBody, $items);
    foreach ($items[1] as $item) {
        $dartProfessions[] = $item;
    }
}
$dartProfessions = array_values(array_unique($dartProfessions));
check('parsed non-empty Dart profession catalog', count($dartProfessions) >= 30, 'count=' . count($dartProfessions));

$unmappedDart = [];
foreach ($dartProfessions as $name) {
    if (!service_profession_known($name)) {
        $unmappedDart[] = $name;
    }
}
check('every Dart profession maps into PHP SERVICE_PROFESSIONS', $unmappedDart === [], implode(', ', $unmappedDart));

$missingInDart = [];
foreach (SERVICE_PROFESSIONS as $phpName) {
    if (!in_array($phpName, $dartProfessions, true)) {
        $missingInDart[] = $phpName;
    }
}
check('every PHP SERVICE_PROFESSIONS entry exists in Dart kProfessionClusters', $missingInDart === [], implode(', ', $missingInDart));

echo PHP_EOL . ($failures === 0 ? 'All tests passed.' : "$failures test(s) failed.") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
