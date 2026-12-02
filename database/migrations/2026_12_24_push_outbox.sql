-- Push delivery queue (includes/push.php, scripts/push-worker.php).
-- notify_user() adds a row in the same transaction as the in-app
-- notification, only when the user has a registered device. The worker
-- sends it through FCM HTTP v1 and never blocks the request that caused it.
-- Text is read from user_notifications at send time, so a notification
-- removed with its account is never pushed.

CREATE TABLE IF NOT EXISTS push_outbox (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  notification_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  status ENUM('PENDING', 'SENT', 'DEAD') NOT NULL DEFAULT 'PENDING',
  attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  next_attempt_at DATETIME NOT NULL,
  last_error VARCHAR(255) NULL,
  created_at DATETIME NOT NULL,
  sent_at DATETIME NULL,
  INDEX idx_push_due (status, next_attempt_at, id),
  INDEX idx_push_created (created_at),
  CONSTRAINT fk_push_notif FOREIGN KEY (notification_id) REFERENCES user_notifications(id) ON DELETE CASCADE,
  CONSTRAINT fk_push_outbox_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
