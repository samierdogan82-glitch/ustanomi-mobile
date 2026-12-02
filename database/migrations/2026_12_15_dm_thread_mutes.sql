-- "Sessize al": a muted thread sends its owner no NEW_MESSAGE notification
-- and does not count in the inbox badge; messages still arrive and the
-- thread still shows its own unread count. (Blocking is user_blocks.)

CREATE TABLE IF NOT EXISTS dm_thread_mutes (
  user_id INT UNSIGNED NOT NULL,
  thread_code VARCHAR(48) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, thread_code),
  CONSTRAINT fk_dmmute_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
