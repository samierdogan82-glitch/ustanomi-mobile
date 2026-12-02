-- Photo posts: one retry key per upload (api/talent_photo_upload.php
-- clientRequestId) so a retried request never makes a second post.
ALTER TABLE talent_posts
  ADD COLUMN client_request_id VARCHAR(64) NULL AFTER video_sha256,
  ADD UNIQUE KEY uq_talent_client_request (pro_user_id, client_request_id);
