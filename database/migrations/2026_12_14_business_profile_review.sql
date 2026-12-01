-- Admin review of business profiles (api/admin/business.php).
-- review_status is the single source of truth for what the public profile
-- shows: only VERIFIED is public. verified_at stays in step with it.
-- brand_mark_approved: the brand mark is a draft until an admin approves it;
-- the public profile shows the legal name alone until then.
-- version: optimistic lock, so two admins never silently overwrite each other.
-- Decision history goes to the existing hash-chained admin_audit_log.

ALTER TABLE business_profiles
  ADD COLUMN review_status ENUM('PENDING','NEEDS_INFO','VERIFIED','REJECTED','DISABLED') NOT NULL DEFAULT 'PENDING' AFTER website_url,
  ADD COLUMN review_note VARCHAR(500) NULL AFTER review_status,
  ADD COLUMN reviewed_at DATETIME NULL AFTER review_note,
  ADD COLUMN reviewed_by_admin_id INT UNSIGNED NULL AFTER reviewed_at,
  ADD COLUMN brand_mark_approved TINYINT(1) NOT NULL DEFAULT 0 AFTER brand_mark,
  ADD COLUMN version INT UNSIGNED NOT NULL DEFAULT 1,
  ADD INDEX idx_business_review (review_status, updated_at);

UPDATE business_profiles SET review_status = 'VERIFIED' WHERE verified_at IS NOT NULL;
