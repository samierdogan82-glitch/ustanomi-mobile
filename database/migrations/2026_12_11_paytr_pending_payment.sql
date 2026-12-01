-- PayTR hosted checkout (3DS): the job waits at PENDING_PAYMENT with a PENDING
-- escrow row (provider_reference = PayTR merchant_oid) until the callback.
-- A failed/abandoned payment marks the row FAILED and the job PAYMENT_FAILED;
-- the lead and its offers are reopened (api/payment_webhook_paytr.php).

ALTER TABLE escrow_transactions
  MODIFY status ENUM('PENDING', 'HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER', 'FAILED') NOT NULL DEFAULT 'HELD';

ALTER TABLE service_requests
  MODIFY escrow_status ENUM(
    'PENDING_PAYMENT',
    'FUNDS_HELD_IN_POOL',
    'WORK_IN_PROGRESS',
    'CUSTOMER_APPROVED_RELEASED',
    'DISPUTED',
    'REFUNDED',
    'PAYMENT_FAILED'
  ) NOT NULL DEFAULT 'PENDING_PAYMENT';
