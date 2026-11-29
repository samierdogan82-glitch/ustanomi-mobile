-- Marketplace notifications (includes/notifications.php marketplace_notification):
-- a pro learns that the offer was accepted (OFFER_ACCEPTED, link /jobs) or that the
-- lead went to another pro (OFFER_REJECTED, link /requests/:leadId/offer). Job
-- transitions and dispute decisions keep using JOB_STATUS, KYC decisions SYSTEM.

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM'
  ) NOT NULL;
