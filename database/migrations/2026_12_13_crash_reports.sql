-- App crash / uncaught error reports (api/client_log.php). One row per
-- (fingerprint, app_version): repeats bump occurrences and last_seen_at, so
-- the table stays small and the admin list shows "which error, how often,
-- in which version". No personal data: messages are scrubbed server-side
-- (includes/crash-reports.php); last_user_id only when the user was signed in.

CREATE TABLE IF NOT EXISTS crash_reports (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  fingerprint CHAR(64) NOT NULL,
  kind VARCHAR(16) NOT NULL,
  message VARCHAR(500) NOT NULL,
  stack TEXT NULL,
  app_version VARCHAR(40) NOT NULL,
  platform VARCHAR(16) NOT NULL,
  os_version VARCHAR(60) NOT NULL DEFAULT '',
  occurrences INT UNSIGNED NOT NULL DEFAULT 1,
  last_user_id INT UNSIGNED NULL,
  first_seen_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_seen_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_crash_fp_version (fingerprint, app_version),
  INDEX idx_crash_last_seen (last_seen_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
