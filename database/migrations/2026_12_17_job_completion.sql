-- Job completion (api/escrow_jobs.php mark_done, scripts/escrow-auto-release.php):
-- the pro says the work is finished (work_done_at); if the customer neither
-- approves nor disputes within ESCROW_AUTO_RELEASE_DAYS the money is
-- released automatically, so it never stays locked forever.
ALTER TABLE service_requests
  ADD COLUMN work_done_at DATETIME NULL AFTER escrow_status,
  ADD INDEX idx_sr_auto_release (escrow_status, work_done_at);
