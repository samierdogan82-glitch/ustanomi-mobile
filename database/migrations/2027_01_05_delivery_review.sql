-- Run before installing the review worker. No historical approval is inferred.
ALTER TABLE service_requests ADD COLUMN review_requested_at DATETIME NULL AFTER work_done_at;
