<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/lead-schedule.php';

function schedule_check(string $name, bool $ok): void
{
    if (!$ok) {
        throw new RuntimeException($name);
    }
    echo "PASS $name\n";
}
$now = strtotime('2026-12-15 06:00:00 UTC');
$base = ['city'=>'Konya','district'=>'Selçuklu','slotStart'=>$now+3600,'slotEnd'=>$now+5400,
    'details'=>'Dolap kurulacak', 'privateAddress'=>'Örnek Mahallesi 40'];
$s = lead_schedule_input($base,$now);
schedule_check('UTC persisted', $s['slot_start']==='2026-12-15 07:00:00' && $s['slot_end']==='2026-12-15 07:30:00');
schedule_check('public has only four fields', lead_schedule_public($s) === [
    'district'=>'Selçuklu','slotStart'=>$now+3600,'slotEnd'=>$now+5400,'budgetKurus'=>null]);
schedule_check('legacy projections', lead_schedule_public([]) === ['district'=>'','slotStart'=>null,'slotEnd'=>null,'budgetKurus'=>null]);
schedule_check('integer budget', lead_schedule_input(['budgetKurus'=>250050]+$base,$now)['budget_kurus']===250050);
schedule_check('known district', lead_schedule_input(['district'=>'Karatay']+$base,$now)['district']==='Karatay');
foreach ([
    'not a district'=>['district'=>['Karatay']], 'wrong city'=>['city'=>'Ankara'],
    'invalid budget'=>['budgetKurus'=>'123'], 'zero budget'=>['budgetKurus'=>0],
    'past'=>['slotStart'=>$now], 'not aligned'=>['slotEnd'=>$now+5401],
    'crosses local midnight'=>['slotEnd'=>strtotime('2026-12-15 21:00:00 UTC')],
    'private text'=>['serviceTitle'=>'ÖRNEK MAHALLESİ 40'],
    'no address'=>['privateAddress'=>''], 'empty area'=>['district'=>''],
] as $name=>$change) {
    try {
        lead_schedule_input($change+$base,$now);
        throw new RuntimeException($name);
    } catch (InvalidArgumentException $e) {
        schedule_check($name, true);
    }
}
