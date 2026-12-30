-- Comment replies (one level, TikTok/Instagram style), likes and one pinned
-- comment per post. Like and reply counts are counted on read, so deletions
-- and account removal never leave a stale counter.

ALTER TABLE talent_comments
  ADD COLUMN parent_comment_id BIGINT UNSIGNED NULL AFTER user_id,
  ADD COLUMN pinned_at DATETIME NULL AFTER moderation_state,
  ADD INDEX idx_comment_parent (parent_comment_id, moderation_state, id),
  ADD CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id) REFERENCES talent_comments(id) ON DELETE CASCADE;

CREATE TABLE IF NOT EXISTS talent_comment_likes (
  user_id INT UNSIGNED NOT NULL,
  comment_id BIGINT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, comment_id),
  INDEX idx_comment_likes_comment (comment_id),
  CONSTRAINT fk_clike_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_clike_comment FOREIGN KEY (comment_id) REFERENCES talent_comments(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
