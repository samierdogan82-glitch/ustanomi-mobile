-- Abandoned 3DS payments (includes/payments/paytr_callback.php,
-- scripts/expire-pending-payments.php). PayTR sends no callback when the
-- customer leaves the payment page, so a job could wait at PENDING_PAYMENT
-- forever with its lead locked. After a grace period the row becomes EXPIRED,
-- the job PAYMENT_FAILED and the lead reopens. A success callback that still
-- arrives later means money was taken for a closed order: the row becomes
-- LATE_PAID and waits in the admin panel to be refunded.

ALTER TABLE escrow_transactions
  MODIFY status ENUM('PENDING', 'HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER', 'FAILED', 'EXPIRED', 'LATE_PAID') NOT NULL DEFAULT 'HELD',
  ADD COLUMN late_paid_amount_cents BIGINT UNSIGNED NULL,
  ADD COLUMN late_paid_at DATETIME NULL,
  ADD INDEX idx_escrow_status_created (status, created_at);
