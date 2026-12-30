-- Dispute center (api/escrow_jobs.php, includes/escrow-jobs.php): when the
-- customer moves a job to DISPUTED they must give a reason code and a
-- description (>= 20 chars); the assigned pro may answer once. Evidence is
-- uploaded_documents of type DAMAGE_REPORT on the same service_request_id and
-- the admin decision stays in escrow_dispute_decisions (api/admin/disputes.php),
-- which also closes the case here (status RESOLVED_*, resolved_at, decision_note).

CREATE TABLE IF NOT EXISTS dispute_cases (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  service_request_id INT UNSIGNED NOT NULL UNIQUE,
  opened_by_user_id INT UNSIGNED NOT NULL,
  reason_code ENUM('NOT_STARTED', 'INCOMPLETE', 'POOR_QUALITY', 'DAMAGE', 'OVERCHARGE', 'OTHER') NOT NULL,
  description VARCHAR(2000) NOT NULL,
  status ENUM('OPEN', 'PRO_REPLIED', 'RESOLVED_CUSTOMER', 'RESOLVED_PRO', 'RESOLVED_SPLIT') NOT NULL DEFAULT 'OPEN',
  pro_reply VARCHAR(2000) NULL,
  replied_at DATETIME NULL,
  resolved_at DATETIME NULL,
  decision_note VARCHAR(500) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_dispute_case_status (status, created_at),
  CONSTRAINT fk_dispute_case_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE CASCADE,
  CONSTRAINT fk_dispute_case_opener FOREIGN KEY (opened_by_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
