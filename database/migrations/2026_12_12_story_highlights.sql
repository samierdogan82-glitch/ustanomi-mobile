-- Story highlights: named collections on a profile that keep stories past
-- their 24 hours. Items only link to pro_stories; removing an item or a
-- highlight never touches the story, and a deleted (moderation_state <>
-- VISIBLE) story is no longer served through any highlight. Who may see an
-- item is the same rule as the story itself (close friends, blocks).
-- client_request_id: a retried create returns the first highlight.

CREATE TABLE IF NOT EXISTS story_highlights (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  owner_user_id INT UNSIGNED NOT NULL,
  title VARCHAR(40) NOT NULL,
  cover_story_id BIGINT UNSIGNED NULL,
  client_request_id VARCHAR(64) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_highlight_owner (owner_user_id, id),
  UNIQUE KEY uq_highlight_request (owner_user_id, client_request_id),
  CONSTRAINT fk_hl_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_hl_cover FOREIGN KEY (cover_story_id) REFERENCES pro_stories(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS story_highlight_items (
  highlight_id BIGINT UNSIGNED NOT NULL,
  story_id BIGINT UNSIGNED NOT NULL,
  added_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (highlight_id, story_id),
  INDEX idx_hl_item_story (story_id),
  CONSTRAINT fk_hli_highlight FOREIGN KEY (highlight_id) REFERENCES story_highlights(id) ON DELETE CASCADE,
  CONSTRAINT fk_hli_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
