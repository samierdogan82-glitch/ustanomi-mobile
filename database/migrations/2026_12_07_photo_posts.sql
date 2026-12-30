-- Photo posts: a talent_post with media_type PHOTO has 1-10 photos (in
-- order) instead of a video. Photos are re-encoded JPEGs (no EXIF / GPS);
-- the first one is also the post's poster, so every grid keeps working.

ALTER TABLE talent_posts
  ADD COLUMN media_type ENUM('VIDEO', 'PHOTO') NOT NULL DEFAULT 'VIDEO' AFTER cluster_code;

CREATE TABLE IF NOT EXISTS talent_post_photos (
  talent_post_id INT UNSIGNED NOT NULL,
  position TINYINT UNSIGNED NOT NULL,
  filename VARCHAR(80) NOT NULL,
  width SMALLINT UNSIGNED NOT NULL,
  height SMALLINT UNSIGNED NOT NULL,
  PRIMARY KEY (talent_post_id, position),
  CONSTRAINT fk_photo_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
