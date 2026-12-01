-- Profile photo: the stored file name under uploads/avatars/ (random hex .jpg,
-- re-encoded by includes/avatar.php so no EXIF/GPS survives). NULL = none.

ALTER TABLE users
  ADD COLUMN avatar_path VARCHAR(64) NULL AFTER bio;
