CREATE TABLE IF NOT EXISTS service_support_cases (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  job_id INT UNSIGNED NOT NULL,
  reporter_id INT UNSIGNED NOT NULL,
  kind ENUM('DAMAGE','INJURY','REWORK') NOT NULL,
  previous_id INT UNSIGNED NOT NULL DEFAULT 0,
  opened_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  resolved_by INT UNSIGNED NULL,
  resolved_at DATETIME NULL,
  outcome VARCHAR(40) NULL,
  UNIQUE KEY uq_support_attempt (job_id, reporter_id, kind, previous_id),
  KEY ix_support_pending (resolved_at, kind, id),
  FOREIGN KEY (job_id) REFERENCES service_requests(id) ON DELETE RESTRICT,
  FOREIGN KEY (reporter_id) REFERENCES users(id) ON DELETE RESTRICT,
  FOREIGN KEY (resolved_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  CHECK ((outcome IS NULL AND resolved_at IS NULL AND resolved_by IS NULL)
    OR (outcome IS NOT NULL AND resolved_at IS NOT NULL AND resolved_by IS NOT NULL))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
