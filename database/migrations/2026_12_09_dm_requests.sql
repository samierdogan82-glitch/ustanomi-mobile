-- Message requests: a thread can sit in the recipient's "İstekler" box until
-- they accept it (or reply). DECLINED hides it until a newer message than
-- message_id arrives (the sender may write again, as on other platforms).

CREATE TABLE IF NOT EXISTS dm_thread_states (
  user_id INT UNSIGNED NOT NULL,
  thread_code VARCHAR(48) NOT NULL,
  state ENUM('ACCEPTED', 'DECLINED') NOT NULL,
  message_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, thread_code),
  CONSTRAINT fk_dmstate_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
