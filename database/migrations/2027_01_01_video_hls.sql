-- HLS renditions of showcase videos (includes/video-hls.php).
-- NONE: not queued (photo posts, videos uploaded before HLS). PENDING: waits
-- for scripts/transcode-hls.php. READY: uploads/hls/<hls_dir>/master.m3u8.
-- FAILED: gave up after three attempts; the MP4 keeps playing.
ALTER TABLE talent_posts
  ADD COLUMN hls_state ENUM('NONE', 'PENDING', 'READY', 'FAILED') NOT NULL DEFAULT 'NONE',
  ADD COLUMN hls_dir CHAR(32) NULL,
  ADD COLUMN hls_attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN hls_updated_at DATETIME NULL,
  ADD INDEX idx_talent_hls (hls_state, hls_updated_at, id);
