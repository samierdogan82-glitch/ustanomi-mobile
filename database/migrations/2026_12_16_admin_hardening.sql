-- Admin hardening (includes/admin-security.php, api/admin/admins.php, auth.php):
--  * role_changed_at: a new admin, or one just moved into a role, waits 24 h
--    before money-moving permissions work (dummy-account four-eyes bypass);
--  * last_totp_step: a TOTP code cannot be used twice.
ALTER TABLE admin_users
  ADD COLUMN role_changed_at DATETIME NULL AFTER role,
  ADD COLUMN last_totp_step BIGINT UNSIGNED NULL AFTER totp_enabled;
