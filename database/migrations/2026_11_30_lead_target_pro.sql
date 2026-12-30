-- Direct hire bridge ("Teklif al" on a video or a pro profile, includes/leads.php
-- lead_target_*): a lead may be addressed to one pro. target_pro_user_id is the
-- MASTER the customer picked; only that pro (and the owner) sees the lead in the
-- open-leads list, everyone else keeps seeing untargeted leads only.
-- source_talent_post_id remembers which video started the request so the
-- video -> job conversion can be measured. Both are NULL for ordinary leads.
-- users.id / talent_posts.id are INT UNSIGNED, so the FK columns match that type.
-- The pro is told with a NEW_LEAD notification (link /requests/:leadId/offer).

ALTER TABLE leads
  ADD COLUMN target_pro_user_id INT UNSIGNED NULL,
  ADD COLUMN source_talent_post_id INT UNSIGNED NULL,
  ADD INDEX idx_leads_target_pro (target_pro_user_id, state),
  ADD CONSTRAINT fk_lead_target_pro FOREIGN KEY (target_pro_user_id) REFERENCES users(id) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT fk_lead_source_post FOREIGN KEY (source_talent_post_id) REFERENCES talent_posts(id) ON DELETE SET NULL ON UPDATE CASCADE;

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD'
  ) NOT NULL;
