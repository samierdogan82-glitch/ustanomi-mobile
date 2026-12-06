-- 2027_01_04_feed_repost_studio_filters.sql
-- Adds repost relation + counter, studio effects/sound metadata, and 12-dimension pro/post filter badges.

CREATE TABLE IF NOT EXISTS talent_reposts (
  user_id INT UNSIGNED NOT NULL,
  talent_post_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, talent_post_id),
  INDEX idx_repost_post (talent_post_id, created_at),
  CONSTRAINT fk_repost_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_repost_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN reposts_count INT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN studio_json JSON NULL,
  ADD COLUMN sound_id VARCHAR(64) NULL,
  ADD COLUMN part_type ENUM('ANY', 'ORIGINAL', 'EQUIVALENT') NOT NULL DEFAULT 'ANY',
  ADD COLUMN currency_code ENUM('TRY', 'USD', 'EUR') NOT NULL DEFAULT 'TRY';

ALTER TABLE pro_social_profiles
  ADD COLUMN myk_certified TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN e_invoice TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN installment_12 TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN escrow_eligible TINYINT(1) NOT NULL DEFAULT 1;
