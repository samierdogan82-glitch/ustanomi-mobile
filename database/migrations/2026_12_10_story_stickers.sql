-- Story stickers: one per story (TEXT, POLL or QUESTION), validated and
-- normalized by includes/stories.php normalize_story_sticker before storing.
-- Poll: one vote per viewer. Question: answers only the story owner reads.

ALTER TABLE pro_stories
  ADD COLUMN sticker_json VARCHAR(600) NULL AFTER caption;

CREATE TABLE IF NOT EXISTS story_poll_votes (
  story_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  option_index TINYINT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (story_id, user_id),
  CONSTRAINT fk_spv_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_spv_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS story_question_answers (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  story_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  body VARCHAR(200) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_sqa_story (story_id, id),
  CONSTRAINT fk_sqa_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_sqa_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
