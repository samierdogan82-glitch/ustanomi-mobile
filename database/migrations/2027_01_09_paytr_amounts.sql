-- Existing transactions have no verified breakdown. Never infer one from the price.
ALTER TABLE escrow_transactions
  MODIFY status ENUM('PENDING', 'HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER', 'FAILED', 'EXPIRED', 'LATE_PAID', 'AMOUNT_REVIEW') NOT NULL DEFAULT 'HELD',
  ADD COLUMN collected_kurus BIGINT UNSIGNED NULL,
  ADD COLUMN installment_fee_kurus BIGINT UNSIGNED NULL,
  ADD COLUMN installment_count TINYINT UNSIGNED NULL,
  ADD COLUMN amount_source VARCHAR(40) NULL,
  ADD COLUMN amount_checked_at DATETIME NULL,
  ADD INDEX idx_escrow_checked (provider, amount_checked_at);
