-- Every account has a handle and a city, not only pros (includes/social.php
-- user_handle_*). pro_social_profiles.handle/city stay and are kept equal for
-- pros; a customer gets a handle the first time one is needed.
ALTER TABLE users
  ADD COLUMN handle VARCHAR(64) NULL,
  ADD COLUMN city VARCHAR(80) NULL,
  ADD UNIQUE KEY uq_users_handle (handle);

UPDATE users u
  JOIN pro_social_profiles sp ON sp.user_id = u.id
  SET u.handle = sp.handle, u.city = sp.city;
