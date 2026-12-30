-- Cover image for showcase videos (api/talent_video_upload.php, scripts/make-posters.php).
ALTER TABLE talent_posts
  ADD COLUMN poster_filename VARCHAR(80) NULL AFTER video_duration_ms;
