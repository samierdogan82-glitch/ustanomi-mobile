-- Showcase videos for talent posts (api/talent_video_upload.php).
-- Columns are nullable so existing text-only posts stay valid.
ALTER TABLE talent_posts
  ADD COLUMN video_filename VARCHAR(80) NULL AFTER starting_price_kurus,
  ADD COLUMN video_mime VARCHAR(40) NULL AFTER video_filename,
  ADD COLUMN video_size_bytes BIGINT UNSIGNED NULL AFTER video_mime,
  ADD COLUMN video_sha256 CHAR(64) NULL AFTER video_size_bytes,
  ADD COLUMN video_duration_ms INT UNSIGNED NULL AFTER video_sha256,
  ADD UNIQUE INDEX uq_talent_video_sha (pro_user_id, video_sha256);
