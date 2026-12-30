-- "X videonu beğendi": a NEW_LIKE notification for the post owner
-- (api/social.php like toggle). The type is mutable in Ayarlar > Bildirimler.

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD', 'MENTION', 'NEW_LIKE'
  ) NOT NULL;
