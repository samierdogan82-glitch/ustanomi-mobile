<?php
declare(strict_types=1);

// K6/K7: private media only through api/media.php. php tests/php/private_media_test.php

require_once __DIR__ . '/../../includes/leads.php';
require_once __DIR__ . '/../../includes/media-stream.php';

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . "\n";
    if (!$ok) {
        $failures++;
    }
}

$lead = ['owner_customer_id' => 7, 'assigned_pro_user_id' => null, 'target_pro_user_id' => null, 'state' => 'OPEN_FOR_OFFERS'];
$photo = ['doc_category' => 'LEAD_PHOTO'];
check('lead owner sees the photo', document_media_allowed($photo, $lead, null, 7, 'CUSTOMER'));
check('a pro sees an open lead photo', document_media_allowed($photo, $lead, null, 12, 'MASTER'));
check('another customer does not', !document_media_allowed($photo, $lead, null, 8, 'CUSTOMER'));
check('guest does not', !document_media_allowed($photo, $lead, null, 0, ''));
$targeted = ['target_pro_user_id' => 12] + $lead;
check('targeted lead: other pro does not', !document_media_allowed($photo, $targeted, null, 13, 'MASTER'));
$closed = ['state' => 'OFFER_ACCEPTED', 'assigned_pro_user_id' => 12] + $lead;
check('accepted lead: assigned pro still sees', document_media_allowed($photo, $closed, null, 12, 'MASTER'));
check('accepted lead: other pro no longer', !document_media_allowed($photo, $closed, null, 13, 'MASTER'));
$job = ['customer_id' => 7, 'master_id' => 12];
$ev = ['doc_category' => 'DAMAGE_REPORT'];
check('evidence: both parties', document_media_allowed($ev, null, $job, 7, 'CUSTOMER') && document_media_allowed($ev, null, $job, 12, 'MASTER'));
check('evidence: nobody else', !document_media_allowed($ev, null, $job, 9, 'MASTER'));
foreach (['ID_CARD', 'CERTIFICATE', 'KYC_DOCUMENT'] as $kyc) {
    check("$kyc never served here, not even to its owner", !document_media_allowed(['doc_category' => $kyc], null, null, 7, 'MASTER'));
}
check('lead photo URL goes through media.php', str_contains((string)lead_photo_url(str_repeat('a', 32) . '.jpg'), '/api/media.php?doc='));
$root = __DIR__ . '/../..';
$ht = (string)file_get_contents("$root/.htaccess");
check('.htaccess denies uploads/documents and uploads/dm', str_contains($ht, 'RewriteRule ^uploads/(documents|dm|_removed)(/|$) - [F,L,NC]'));
check('documents folder denies everything', str_contains((string)file_get_contents("$root/uploads/documents/.htaccess"), 'Require all denied'));
check('dev router denies them too', str_contains((string)file_get_contents("$root/scripts/dev-router.php"), 'stories_private|documents|dm'));
check('evidence URLs go through media.php', str_contains((string)file_get_contents("$root/api/escrow_jobs.php"), "'/api/media.php?doc='"));

exit($failures === 0 ? 0 : 1);
