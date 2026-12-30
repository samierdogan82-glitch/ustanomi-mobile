-- Viewer controls for the personal "Senin için" order:
--  * users.feed_personal: 0 = the viewer switched personalisation off; the
--    feed then uses the quality order only and no interests are kept.
--  * post_not_interested: "İlgilenmiyorum" on a post. The post is no longer
--    shown to that viewer and counts against its cluster.
ALTER TABLE users
  ADD COLUMN feed_personal TINYINT(1) NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS post_not_interested (
  user_id INT UNSIGNED NOT NULL,
  talent_post_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, talent_post_id),
  CONSTRAINT fk_notint_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_notint_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
