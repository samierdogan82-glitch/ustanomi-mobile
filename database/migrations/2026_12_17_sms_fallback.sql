-- SMS fallback for money / job notifications (scripts/sms-fallback.php):
-- a notification marked PENDING that the user has not read after a delay
-- is sent once by SMS. NONE = never by SMS (social events and everything
-- created before this migration). users.sms_fallback is the user's switch.

ALTER TABLE user_notifications
  ADD COLUMN sms_state ENUM('NONE', 'PENDING', 'SENT', 'SKIPPED', 'FAILED') NOT NULL DEFAULT 'NONE',
  ADD COLUMN sms_at DATETIME NULL,
  ADD INDEX idx_notif_sms (sms_state, created_at);

ALTER TABLE users
  ADD COLUMN sms_fallback TINYINT(1) NOT NULL DEFAULT 1;
