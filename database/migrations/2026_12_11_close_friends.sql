-- Close friends: a story can go to the owner's close-friends list only.
-- story_audience snapshots the list when the story is posted; a viewer must
-- be in that snapshot AND still on the owner's list (added later: no access
-- to older stories; removed: access ends at once). Existing stories stay
-- PUBLIC. client_request_id makes a retried publish return the same story.

CREATE TABLE IF NOT EXISTS close_friends (
  owner_user_id INT UNSIGNED NOT NULL,
  friend_user_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (owner_user_id, friend_user_id),
  INDEX idx_close_friend (friend_user_id),
  CONSTRAINT fk_cf_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_cf_friend FOREIGN KEY (friend_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE pro_stories
  ADD COLUMN audience ENUM('PUBLIC', 'CLOSE_FRIENDS') NOT NULL DEFAULT 'PUBLIC' AFTER caption,
  ADD COLUMN client_request_id VARCHAR(64) NULL AFTER audience,
  ADD UNIQUE KEY uq_story_client_request (pro_user_id, client_request_id);

CREATE TABLE IF NOT EXISTS story_audience (
  story_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  PRIMARY KEY (story_id, user_id),
  INDEX idx_story_audience_user (user_id),
  CONSTRAINT fk_sa_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_sa_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
