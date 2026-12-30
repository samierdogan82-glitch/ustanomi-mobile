-- Video views: one counted view per viewer per post per UTC day.
-- viewer_key = sha256('u:<user id>') for signed-in viewers,
-- sha256('s:<session id>') for guests; the raw session id is never stored.
-- viewer_user_id keeps the watch history of signed-in users; it is removed
-- with the account (ON DELETE CASCADE) while views_count stays as a total.

CREATE TABLE IF NOT EXISTS talent_post_views (
  talent_post_id INT UNSIGNED NOT NULL,
  viewer_key CHAR(64) NOT NULL,
  view_date DATE NOT NULL,
  viewer_user_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (talent_post_id, viewer_key, view_date),
  INDEX idx_views_user (viewer_user_id, created_at),
  CONSTRAINT fk_views_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE,
  CONSTRAINT fk_views_user FOREIGN KEY (viewer_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN views_count INT UNSIGNED NOT NULL DEFAULT 0 AFTER likes_count;
