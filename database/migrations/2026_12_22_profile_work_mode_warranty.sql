-- Pro profile: how the pro works (on site / remote / in a workshop / mixed)
-- and the warranty they give on their work, both set in the profile editor
-- (me.php update_profile) and filtered on by search_marketplace.php
-- (workMode=, minWarrantyMonths=).
ALTER TABLE pro_social_profiles
  ADD COLUMN work_mode ENUM('ONSITE', 'REMOTE', 'WORKSHOP', 'HYBRID') NOT NULL DEFAULT 'ONSITE' AFTER district,
  ADD COLUMN warranty_months TINYINT UNSIGNED NOT NULL DEFAULT 0 AFTER work_mode;
