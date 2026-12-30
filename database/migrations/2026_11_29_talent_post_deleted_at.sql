-- Owner-side soft delete of talent posts (api/social.php action=delete_post).
-- The row and the video file stay for a 30-day retention window; deleted_at
-- lets a purge job find what to remove. Readers already filter on VISIBLE.

ALTER TABLE talent_posts
  ADD COLUMN deleted_at DATETIME NULL AFTER moderation_state;
