-- Stories: 24-hour photo/video posts by pros, with per-viewer seen state.

CREATE TABLE IF NOT EXISTS pro_stories (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  pro_user_id INT UNSIGNED NOT NULL,
  media_type ENUM('IMAGE', 'VIDEO') NOT NULL,
  media_filename VARCHAR(80) NOT NULL,
  media_mime VARCHAR(40) NOT NULL,
  media_size_bytes BIGINT UNSIGNED NOT NULL,
  duration_ms INT UNSIGNED NOT NULL DEFAULT 5000,
  caption VARCHAR(200) NOT NULL DEFAULT '',
  moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  INDEX idx_story_active (moderation_state, expires_at, pro_user_id),
  INDEX idx_story_pro (pro_user_id, expires_at),
  CONSTRAINT fk_story_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS story_views (
  story_id BIGINT UNSIGNED NOT NULL,
  viewer_user_id INT UNSIGNED NOT NULL,
  viewed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (story_id, viewer_user_id),
  INDEX idx_story_view_viewer (viewer_user_id),
  CONSTRAINT fk_sv_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_sv_viewer FOREIGN KEY (viewer_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Stories can be reported like posts and comments.
ALTER TABLE moderation_reports
  MODIFY COLUMN target_type ENUM('TALENT_POST', 'COMMENT', 'DM_MESSAGE', 'LIVE_STREAM', 'PROFILE', 'STORY') NOT NULL;
