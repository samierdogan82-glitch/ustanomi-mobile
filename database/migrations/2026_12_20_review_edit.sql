-- Reviews: the reviewer may change stars / text for 30 days
-- (api/reviews.php action=update); edited_at marks a changed review.
ALTER TABLE job_reviews
  ADD COLUMN edited_at DATETIME NULL AFTER created_at;
