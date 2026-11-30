-- Notification preferences: comma list of muted notif_type values (only the
-- social ones in USTANOMI_NOTIF_MUTABLE; offers, jobs and SYSTEM always arrive).

ALTER TABLE users
  ADD COLUMN notif_muted VARCHAR(120) NULL AFTER avatar_path;
