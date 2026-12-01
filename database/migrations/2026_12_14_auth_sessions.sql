-- Long-lived app sign-in (includes/auth-sessions.php, api/session_refresh.php).
-- The PHP session dies after ~24 min idle (session.gc_maxlifetime); a
-- 30-day refresh token re-creates it. Only the sha256 of the token is
-- stored. Each use rotates the token (revoked_reason ROTATED); presenting a
-- rotated token again revokes every session of that user (stolen token).

CREATE TABLE IF NOT EXISTS auth_sessions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  token_hash CHAR(64) NOT NULL,
  device_label VARCHAR(80) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_used_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  revoked_at DATETIME NULL,
  revoked_reason VARCHAR(16) NULL,
  UNIQUE KEY uq_auth_session_token (token_hash),
  INDEX idx_auth_session_user (user_id),
  CONSTRAINT fk_auth_session_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
