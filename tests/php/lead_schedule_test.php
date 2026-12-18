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
    'details'=>'Klima montajı yapılacak', 'privateAddress'=>'Örnek Mahallesi 40'];
$s = lead_schedule_input($base,$now);
schedule_check('UTC persisted', $s['slot_start']==='2026-12-15 07:00:00' && $s['slot_end']==='2026-12-15 07:30:00');
$defaults = ['serviceLocation'=>'CUSTOMER', 'visitKind'=>'START'];
schedule_check('public fields exclude private address', lead_schedule_public($s) === $defaults + [
    'district'=>'Selçuklu','slotStart'=>$now+3600,'slotEnd'=>$now+5400,'budgetKurus'=>null]);
schedule_check('legacy projections', lead_schedule_public([]) === $defaults + ['district'=>'','slotStart'=>null,'slotEnd'=>null,'budgetKurus'=>null]);
schedule_check('integer budget', lead_schedule_input(['budgetKurus'=>250050]+$base,$now)['budget_kurus']===250050);
schedule_check('known district', lead_schedule_input(['district'=>'Karatay']+$base,$now)['district']==='Karatay');
$workshop = lead_schedule_input(['district'=>'Meram','serviceLocation'=>'WORKSHOP','privateAddress'=>'',
    'visitKind'=>'SURVEY','slotEnd'=>$now+172800]+$base,$now);
schedule_check('Meram survey spans dates, no customer address', $workshop['district']==='Meram'
    && $workshop['private_address']===null && lead_schedule_public($workshop)['slotEnd']===$now+172800);
$thirtyDays = lead_schedule_input(['slotEnd' => ($now + 3600) + (30 * 86400)] + $base, $now);
schedule_check('K3-2 30-day exact range allowed', lead_schedule_public($thirtyDays)['slotEnd'] === ($now + 3600) + (30 * 86400));
foreach ([
    'not a district'=>['district'=>['Karatay']], 'wrong city'=>['city'=>'Ankara'],
    'invalid budget'=>['budgetKurus'=>'123'], 'zero budget'=>['budgetKurus'=>0],
    'past'=>['slotStart'=>$now], 'not aligned'=>['slotEnd'=>$now+5401],
    'over 30 days'=>['slotEnd'=>($now+3600)+(30*86400)+60],
    'unknown location'=>['serviceLocation'=>'UNKNOWN'], 'unknown kind'=>['visitKind'=>'X'],
    'workshop must not send address'=>['serviceLocation'=>'WORKSHOP'],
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
