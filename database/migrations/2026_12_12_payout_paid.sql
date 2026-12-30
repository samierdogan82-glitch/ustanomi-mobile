-- Payout execution by bank file (api/admin/finance.php payout_bank_file /
-- payout_mark_paid): an APPROVED batch is paid outside the app with the
-- exported CSV, then marked PAID with the bank's reference. Items the bank
-- returned are taken out of the batch and become payable again.

ALTER TABLE payout_batches
  ADD COLUMN paid_at DATETIME NULL AFTER approved_at,
  ADD COLUMN paid_by_admin_id INT UNSIGNED NULL AFTER paid_at,
  ADD COLUMN bank_reference VARCHAR(64) NULL AFTER paid_by_admin_id,
  ADD CONSTRAINT fk_payout_payer FOREIGN KEY (paid_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE RESTRICT;
