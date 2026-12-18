-- D-1812 M-5: Indexes for api/post_media.php asset lookups.
ALTER TABLE talent_posts
  ADD INDEX idx_tp_hls_dir (hls_dir),
  ADD INDEX idx_tp_video_filename (video_filename),
  ADD INDEX idx_tp_poster_filename (poster_filename);

ALTER TABLE talent_post_photos
  ADD INDEX idx_tpp_filename_post (filename, talent_post_id);
