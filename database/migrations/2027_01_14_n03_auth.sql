-- N03 upgrade only. Pause writes. Run in one connection, stop on error.
-- A failed preflight leaves users unchanged. Resolve conflicting IDs by
-- independent proof of ownership. Never auto-merge or choose the oldest row.
CREATE TEMPORARY TABLE n03_numbers (
  user_id INT UNSIGNED PRIMARY KEY,
  canonical VARCHAR(20) NULL
);
INSERT INTO n03_numbers (user_id, canonical)
SELECT id, CASE
    WHEN OCTET_LENGTH(phone) = 0 OR phone REGEXP '^del_[0-9]+$' THEN phone
    WHEN compact REGEXP '^([+]?90|0)?5[0-9]{9}$' THEN CONCAT('+90', RIGHT(compact, 10))
    ELSE NULL END
FROM (SELECT id, phone, REGEXP_REPLACE(phone, '[ ().-]', '') AS compact FROM users) AS source_users;

-- Only internal IDs are returned for review, never phone values.
CREATE TEMPORARY TABLE n03_conflicts AS
SELECT user_id FROM (
    SELECT user_id, canonical, COUNT(*) OVER (PARTITION BY canonical) AS copies FROM n03_numbers
) AS grouped WHERE canonical IS NULL OR (canonical <> '' AND copies > 1);
-- Inspect in the same connection if blocked: SELECT user_id FROM n03_conflicts ORDER BY user_id.
CREATE TEMPORARY TABLE n03_preflight (conflicts INT NOT NULL CHECK (conflicts = 0));
INSERT INTO n03_preflight SELECT COUNT(*) FROM n03_conflicts;

UPDATE users u JOIN n03_numbers n ON n.user_id = u.id SET u.phone = n.canonical
WHERE BINARY u.phone <> BINARY n.canonical;
-- N03. Multiple phone-less identities are valid. Never share a non-empty phone.
ALTER TABLE users
  ADD COLUMN phone_otp_verified TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN phone_identity VARCHAR(20) GENERATED ALWAYS AS (NULLIF(phone, '')) STORED,
  ADD UNIQUE KEY uq_users_phone_identity (phone_identity),
  ADD CONSTRAINT chk_users_phone_format CHECK (
    OCTET_LENGTH(phone) = 0 OR phone REGEXP '^del_[0-9]+$'
    OR (OCTET_LENGTH(phone) = 13 AND phone REGEXP '^[+]905[0-9]{9}$')
  );

START TRANSACTION;
-- Placeholder alone is not proof. No creation audit means manual review.
UPDATE users u JOIN security_audit_logs a
  ON a.target_type = 'USER' AND a.target_id = CAST(u.id AS CHAR CHARACTER SET utf8mb4) COLLATE utf8mb4_unicode_ci AND a.action = 'OTP_USER_CREATED'
SET u.phone_otp_verified = 1
WHERE u.phone LIKE '+905%' AND u.email = CONCAT(SUBSTRING(u.phone, 2), '@phone.ustanomi.invalid');

-- B7: retire every live refresh session of accounts with a prior completed
-- reset. Invalidate unconsumed reset codes without marking them as successes.
UPDATE auth_sessions s JOIN password_reset_tokens r ON r.user_id = s.user_id
SET s.revoked_at = UTC_TIMESTAMP(), s.revoked_reason = 'PASSWORD_RESET'
WHERE r.used_at IS NOT NULL AND s.revoked_at IS NULL;
UPDATE password_reset_tokens SET expires_at = UTC_TIMESTAMP()
WHERE used_at IS NULL AND expires_at > UTC_TIMESTAMP();
COMMIT;
DROP TEMPORARY TABLE n03_preflight, n03_conflicts, n03_numbers;
