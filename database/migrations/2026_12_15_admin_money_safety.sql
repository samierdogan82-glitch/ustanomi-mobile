-- Money safety for admin approvals (includes/admin-money.php):
--  * dispute decisions become a four-eyes request (DISPUTE_DECISION), like
--    escrow release/refund: one FINANCE admin proposes, another executes;
--  * EXECUTING: the provider refund happens outside the DB transaction; the
--    approval is parked here first so it can never be executed twice, and a
--    refund that went through but whose DB write failed is finished later
--    from refund_reference without calling the provider again;
--  * at most one open (PENDING/EXECUTING) approval per job: checked in code
--    under the job's row lock (a generated-column UNIQUE is not allowed here:
--    fk_dual_request cascades on service_request_id).

ALTER TABLE admin_dual_approvals
  MODIFY COLUMN action_type ENUM('ESCROW_RELEASE', 'ESCROW_REFUND', 'DISPUTE_DECISION') NOT NULL,
  MODIFY COLUMN status ENUM('PENDING', 'EXECUTING', 'EXECUTED', 'REJECTED') NOT NULL DEFAULT 'PENDING',
  ADD COLUMN dispute_final_decision VARCHAR(32) NULL AFTER customer_refund_kurus,
  ADD COLUMN suggested_decision VARCHAR(40) NULL AFTER dispute_final_decision,
  ADD COLUMN refund_reference VARCHAR(120) NULL AFTER suggested_decision,
  ADD INDEX idx_dual_request_status (service_request_id, status);
