-- Watch time (includes/feed-watch.php): the longest watch per viewer per
-- post per day, and the totals on the post for the quality score.
CREATE TABLE IF NOT EXISTS talent_post_watches (
  talent_post_id INT UNSIGNED NOT NULL,
  viewer_key CHAR(64) NOT NULL,
  watch_date DATE NOT NULL,
  viewer_user_id INT UNSIGNED NULL,
  watched_ms INT UNSIGNED NOT NULL DEFAULT 0,
  completed TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (talent_post_id, viewer_key, watch_date),
  INDEX idx_watch_user (viewer_user_id, created_at),
  INDEX idx_watch_date (watch_date),
  CONSTRAINT fk_watch_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE,
  CONSTRAINT fk_watch_user FOREIGN KEY (viewer_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN watch_count INT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN watch_ms_total BIGINT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN completions_count INT UNSIGNED NOT NULL DEFAULT 0;
