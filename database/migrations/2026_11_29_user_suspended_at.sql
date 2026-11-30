-- Account suspension: is_suspended / suspended_reason already exist (admin
-- api/admin/users.php action=suspend). suspended_at records when the admin
-- suspended the account; includes/pdo-security-bootstrap.php refuses the
-- session (403 ACCOUNT_SUSPENDED) and public listings hide the author.

ALTER TABLE users
  ADD COLUMN suspended_at DATETIME NULL AFTER suspended_reason;
