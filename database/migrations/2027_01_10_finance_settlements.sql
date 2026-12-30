-- X06. pro_net_kurus remains the share before deductions. No inferred tax status.
ALTER TABLE payout_batches ADD COLUMN bank_net_kurus BIGINT UNSIGNED NULL;

CREATE TABLE payout_settlements (
  tx_id BIGINT UNSIGNED PRIMARY KEY,
  master_id INT UNSIGNED NOT NULL,
  tax_status ENUM('WITHHOLD','EXEMPT') NOT NULL,
  tax_evidence VARCHAR(96) NOT NULL,
  accountant_ref VARCHAR(96) NOT NULL,
  exemption_reason VARCHAR(255) NULL,
  service_invoice VARCHAR(96) NOT NULL,
  commission_invoice VARCHAR(96) NOT NULL,
  provider_statement VARCHAR(96) NOT NULL,
  refund_kurus BIGINT UNSIGNED NOT NULL,
  gross_kurus BIGINT UNSIGNED NOT NULL,
  vat_kurus BIGINT UNSIGNED NOT NULL,
  base_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  provider_fee_kurus BIGINT UNSIGNED NOT NULL,
  rate_bps SMALLINT UNSIGNED NOT NULL,
  withheld_kurus BIGINT UNSIGNED NOT NULL,
  bank_net_kurus BIGINT UNSIGNED NOT NULL,
  rule_version VARCHAR(32) NOT NULL,
  recorded_by INT UNSIGNED NOT NULL,
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  idempotency_key VARCHAR(96) NOT NULL UNIQUE,
  FOREIGN KEY (tx_id) REFERENCES escrow_transactions(id) ON DELETE RESTRICT,
  FOREIGN KEY (recorded_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  CHECK (gross_kurus = base_kurus + vat_kurus),
  CHECK (gross_kurus = platform_fee_kurus + provider_fee_kurus + withheld_kurus + bank_net_kurus)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE payment_chargebacks (
  tx_id BIGINT UNSIGNED PRIMARY KEY,
  case_ref VARCHAR(96) CHARACTER SET ascii COLLATE ascii_bin NOT NULL UNIQUE,
  claimed_kurus BIGINT UNSIGNED NOT NULL,
  owner_id INT UNSIGNED NOT NULL,
  batch_id BIGINT UNSIGNED NOT NULL,
  bank_reference VARCHAR(64) NOT NULL,
  bank_net_kurus BIGINT UNSIGNED NOT NULL,
  prior_refund_kurus BIGINT UNSIGNED NOT NULL,
  prior_refund_ref VARCHAR(120) NULL,
  opened_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  open_key VARCHAR(96) NOT NULL UNIQUE,
  status ENUM('OPEN','REJECTED','DEBITED') NOT NULL DEFAULT 'OPEN',
  debited_kurus BIGINT UNSIGNED NULL,
  result_ref VARCHAR(96) NULL,
  closed_at DATETIME NULL,
  close_key VARCHAR(96) NULL UNIQUE,
  FOREIGN KEY (tx_id) REFERENCES escrow_transactions(id) ON DELETE RESTRICT,
  FOREIGN KEY (owner_id) REFERENCES admin_users(id) ON DELETE RESTRICT,
  FOREIGN KEY (batch_id) REFERENCES payout_batches(id) ON DELETE RESTRICT,
  CHECK (claimed_kurus > 0 AND (debited_kurus IS NULL OR debited_kurus <= claimed_kurus))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
