-- Gifts on showcase posts (includes/post_gifts.php, api/post_gift.php): a
-- post that reached a level (likes or finished jobs, verified pro) may
-- receive the cluster's gifts. Ledger rows are INSERT-only; the post keeps
-- a running coin total. Sending stays closed until the jeton wallet exists.
ALTER TABLE talent_posts
  ADD COLUMN total_gift_coins BIGINT UNSIGNED NOT NULL DEFAULT 0 AFTER work_requests_count;

CREATE TABLE IF NOT EXISTS post_gift_transactions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  receipt_code VARCHAR(64) NOT NULL UNIQUE,
  talent_post_id INT UNSIGNED NOT NULL,
  sender_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  cluster_code VARCHAR(40) NOT NULL,
  gift_code VARCHAR(40) NOT NULL,
  gift_tier ENUM('STANDARD', 'PRO', 'LEGEND') NOT NULL DEFAULT 'STANDARD',
  post_level ENUM('BRONZE', 'SILVER', 'GOLD') NOT NULL,
  quantity SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  total_coins INT UNSIGNED NOT NULL,
  gross_amount_kurus BIGINT UNSIGNED NOT NULL,
  creator_net_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  supporter_note VARCHAR(240) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_post_gift_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_post_gift_sender FOREIGN KEY (sender_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_post_gift_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_post_gift_pro_created (pro_user_id, created_at),
  INDEX idx_post_gift_post (talent_post_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
