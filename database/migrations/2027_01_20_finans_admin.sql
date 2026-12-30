-- FP-ADMIN. The generated component does not depend on the cascading FK.
-- Duplicate open requests must be reconciled before upgrade. Never pick one silently.
ALTER TABLE admin_dual_approvals
  ADD COLUMN open_slot TINYINT GENERATED ALWAYS AS
    (IF(status IN ('PENDING','EXECUTING'),1,NULL)) VIRTUAL,
  ADD UNIQUE KEY uq_dual_one_open (service_request_id,open_slot);

ALTER TABLE payout_batches
  ADD COLUMN first_download_by INT UNSIGNED NULL,
  ADD COLUMN first_download_at DATETIME NULL,
  ADD COLUMN last_download_by INT UNSIGNED NULL,
  ADD COLUMN download_count INT UNSIGNED NOT NULL DEFAULT 0;

-- Recover downloads already recorded in the append-only audit trail.
UPDATE payout_batches b JOIN (
    SELECT target_id, MIN(id) first_id, MAX(id) last_id, COUNT(*) n
    FROM admin_audit_log WHERE target_type='PAYOUT_BATCH' AND action='PAYOUT_BANK_FILE_EXPORTED'
    GROUP BY target_id
) d ON d.target_id=CAST(b.id AS CHAR CHARACTER SET utf8mb4) COLLATE utf8mb4_unicode_ci
JOIN admin_audit_log a ON a.id=d.first_id JOIN admin_audit_log z ON z.id=d.last_id
SET b.first_download_by=a.admin_user_id,b.first_download_at=a.created_at,
    b.last_download_by=z.admin_user_id,b.download_count=d.n;

-- Keep voided certificates, their original references and all accounting evidence.
ALTER TABLE payout_settlements
  ADD INDEX idx_settlement_tx (tx_id),
  ADD COLUMN approved_by INT UNSIGNED NULL,
  ADD COLUMN voided_by INT UNSIGNED NULL,
  ADD COLUMN voided_at DATETIME NULL,
  ADD COLUMN live_slot TINYINT GENERATED ALWAYS AS (IF(voided_at IS NULL,1,NULL)) VIRTUAL,
  ADD UNIQUE KEY uq_live_settlement (tx_id,live_slot),
  ADD CONSTRAINT chk_settlement_pair CHECK (approved_by IS NULL OR approved_by <> recorded_by);
ALTER TABLE payout_settlements DROP PRIMARY KEY,
  ADD COLUMN settlement_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY FIRST;

CREATE TABLE finance_reviews (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  kind ENUM('activate_profile','record_settlement','void_settlement','cancel_batch','fee_change') NOT NULL,
  target_id BIGINT UNSIGNED NOT NULL,
  proposal JSON NOT NULL,
  reason VARCHAR(500) NOT NULL,
  requested_by INT UNSIGNED NOT NULL,
  requested_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  request_key VARCHAR(96) NOT NULL UNIQUE,
  status ENUM('PENDING','APPROVED','REJECTED') NOT NULL DEFAULT 'PENDING',
  decided_by INT UNSIGNED NULL,
  decided_at DATETIME NULL,
  pending_slot TINYINT GENERATED ALWAYS AS (IF(status='PENDING',1,NULL)) VIRTUAL,
  UNIQUE KEY uq_pending_finance (kind,target_id,pending_slot),
  FOREIGN KEY (requested_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  FOREIGN KEY (decided_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  CHECK (decided_by IS NULL OR decided_by <> requested_by)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE admin_money_keys (
  request_key VARCHAR(96) PRIMARY KEY,
  payload_hash CHAR(64) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- One stable link even for old sandbox rows (FAKE-PAY- prefix).
ALTER TABLE ledger_transactions ADD COLUMN escrow_tx_id BIGINT UNSIGNED NULL UNIQUE;
UPDATE ledger_transactions l JOIN escrow_transactions t
 ON t.provider_reference=IF(t.provider='FAKE',CONCAT('FAKE-PAY-',l.transaction_id),l.transaction_id)
SET l.escrow_tx_id=t.id,
    l.escrow_status=CASE t.status WHEN 'REFUNDED_TO_CUSTOMER' THEN 'IADE_EDILDI'
      WHEN 'RELEASED_TO_MASTER' THEN 'USTAYA_AKTARILDI' ELSE l.escrow_status END;
