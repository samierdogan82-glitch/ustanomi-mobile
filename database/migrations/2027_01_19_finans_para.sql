-- FP-PARA. Existing approvals and orders stay recoverable.
ALTER TABLE admin_dual_approvals
  MODIFY action_type ENUM('ESCROW_RELEASE','ESCROW_REFUND','DISPUTE_DECISION','AMOUNT_ACCEPT','AMOUNT_REFUND') NOT NULL,
  ADD COLUMN refund_request_ref VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL UNIQUE,
  ADD COLUMN review_quote_kurus BIGINT UNSIGNED NULL;

ALTER TABLE escrow_transactions
  ADD COLUMN checkout_key VARCHAR(96) NULL UNIQUE,
  ADD COLUMN checkout_payload_hash CHAR(64) CHARACTER SET ascii NULL,
  ADD COLUMN payment_url TEXT NULL,
  ADD COLUMN payment_expires_at DATETIME NULL;

-- A bank may open a case before there is a batch, a settlement or a transfer.
ALTER TABLE payment_chargebacks
  MODIFY batch_id BIGINT UNSIGNED NULL,
  MODIFY bank_reference VARCHAR(64) NULL,
  MODIFY bank_net_kurus BIGINT UNSIGNED NULL;
