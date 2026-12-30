-- Pro profile district (ilçe) is now set by the pro (me.php update_profile /
-- become_pro) and filtered on by search_marketplace.php?district=. The old
-- default 'Kadıköy' was a placeholder: it is dropped, and rows that still
-- carry it outside İstanbul (where no Kadıköy exists) are cleared.
ALTER TABLE pro_social_profiles
  ALTER COLUMN district SET DEFAULT '';
UPDATE pro_social_profiles
   SET district = ''
 WHERE district = 'Kadıköy' AND city <> 'İstanbul';
