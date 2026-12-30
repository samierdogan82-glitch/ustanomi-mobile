<?php
declare(strict_types=1);

// No database, keys, or gateway. Check the actual controller's terminal response.
putenv('USTANOMI_ENV_FILE=' . __DIR__ . '/unused.fixture');
putenv('USTANOMI_PAYMENT_PROVIDER=paytr');
$_SERVER['REQUEST_METHOD'] = 'POST';
ob_start();
register_shutdown_function(static function (): void {
    $body = json_decode((string)ob_get_clean(), true);
    if (http_response_code() !== 410 || ($body['error'] ?? '') !== 'WEBHOOK_RETIRED') {
        exit(1);
    }
    echo "PASS legacy webhook disabled for PayTR (410)\n";
});
require __DIR__ . '/../../api/payment_webhook.php';
