-- Direct messages: reply to a message, one emoji reaction per person per
-- message, and photo messages. A photo is uploaded first (dm_media_uploads,
-- owned by the uploader, single use) and then sent as a PHOTO message.

ALTER TABLE dm_messages
  MODIFY COLUMN message_type ENUM('TEXT', 'PROFORMA_ESCROW_CARD', 'LOCATION_PIN', 'PHOTO') NOT NULL DEFAULT 'TEXT',
  ADD COLUMN reply_to_message_id BIGINT UNSIGNED NULL AFTER message_body,
  ADD COLUMN media_filename VARCHAR(80) NULL AFTER reply_to_message_id;

CREATE TABLE IF NOT EXISTS dm_message_reactions (
  message_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  emoji VARCHAR(16) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (message_id, user_id),
  CONSTRAINT fk_dmreact_message FOREIGN KEY (message_id) REFERENCES dm_messages(id) ON DELETE CASCADE,
  CONSTRAINT fk_dmreact_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS dm_media_uploads (
  filename VARCHAR(80) NOT NULL PRIMARY KEY,
  uploader_user_id INT UNSIGNED NOT NULL,
  message_id BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_dm_media_uploader (uploader_user_id, created_at),
  CONSTRAINT fk_dmmedia_user FOREIGN KEY (uploader_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
