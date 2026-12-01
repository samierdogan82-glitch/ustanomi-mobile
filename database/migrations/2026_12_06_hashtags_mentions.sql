-- Hashtags of a post's description (normalized: Turkish-aware lowercase,
-- letters/digits/_ only), rewritten whenever the description changes.
-- MENTION: a pro was @mentioned in a post or comment (mutable in prefs).

CREATE TABLE IF NOT EXISTS talent_post_hashtags (
  talent_post_id INT UNSIGNED NOT NULL,
  tag VARCHAR(50) NOT NULL,
  PRIMARY KEY (talent_post_id, tag),
  INDEX idx_hashtag_tag (tag, talent_post_id),
  CONSTRAINT fk_hashtag_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD', 'MENTION'
  ) NOT NULL;
