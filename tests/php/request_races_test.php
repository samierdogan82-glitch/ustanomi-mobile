<?php

declare(strict_types=1);

// Run: php tests/php/request_races_test.php   (exit code 1 on failure)
// Two taps at the same moment: lead creation and evidence/photo caps.

$failures = 0;
function check(string $name, bool $ok): void
{
    global $failures;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . PHP_EOL;
    if (!$ok) {
        $failures++;
    }
}

$leads = (string)file_get_contents(__DIR__ . '/../../api/leads.php');
check('the early duplicate check and the race fallback share one reply', substr_count($leads, '$replyDuplicate();') === 2);
$insert = (int)strpos($leads, '$stmt->execute($insert);');
$catchStart = (int)strpos($leads, 'catch (PDOException $e)', $insert);
$catch = substr($leads, $catchStart, (int)strpos($leads, 'log_security_audit(', $catchStart) - $catchStart);
check('private address is part of the lead transaction',
    $insert < strpos($leads, 'INSERT INTO lead_addresses') && strpos($leads, 'INSERT INTO lead_addresses') < strpos($leads, '$pdo->commit();', $insert));
check('retry reads only after rolling back', str_contains($catch, '$pdo->rollBack();')
    && strpos($catch, '$pdo->rollBack();') < strpos($catch, '$replyDuplicate();'));
check('a unique-key clash on the insert answers with the first lead',
    str_contains($catch, "\$e->getCode() === '23000'") && str_contains($catch, '$replyDuplicate();'));
check('other insert errors still surface', str_contains($catch, 'throw $e;'));

$up = (string)file_get_contents(__DIR__ . '/../../api/upload_document.php');
$lock = substr($up, (int)strpos($up, '$pdo->beginTransaction();'), 2200);
check('evidence cap re-counted under a lock on the job', str_contains($lock, 'SELECT id FROM service_requests WHERE id = :id FOR UPDATE')
    && (str_contains($lock, '>= DISPUTE_EVIDENCE_MAX') || str_contains($lock, 'dispute_evidence_limit_error(')));
check('lead photo cap re-counted under a lock on the lead', str_contains($lock, 'SELECT id FROM leads WHERE id = :id FOR UPDATE')
    && str_contains($lock, 'lead_photo_error((int)$cnt->fetchColumn()'));
check('over the cap: rolled back and the stored file removed', str_contains($lock, '$pdo->rollBack();') && str_contains($lock, '@unlink($destPath);'));
check('lock taken before the insert, released after it', strpos($up, 'FOR UPDATE') < strpos($up, 'INSERT INTO uploaded_documents')
    && strpos($up, 'INSERT INTO uploaded_documents') < strpos($up, '$pdo->commit();'));
check('a failed upload never leaves a transaction open', str_contains($up, "} catch (Throwable \$ex) {") && str_contains(substr($up, (int)strpos($up, '} catch (Throwable $ex) {'), 300), '$pdo->rollBack();'));

echo $failures === 0 ? "\nALL PASS\n" : "\n$failures FAILURE(S)\n";
exit($failures === 0 ? 0 : 1);
