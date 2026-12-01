-- Profile bio (TikTok/Instagram style line under the name), any role.
-- Set through api/me.php action=update_profile; cleared on account deletion.

ALTER TABLE users
  ADD COLUMN bio VARCHAR(300) NULL AFTER full_name;
