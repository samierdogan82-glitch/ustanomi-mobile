-- New profession field "Sanat & Yaratıcılık" (ARTS_CREATIVE): painters,
-- music teachers, crafts, dance/theatre, writers, voice actors. talent_posts
-- and pro_social_profiles store the cluster as VARCHAR already; the two live
-- stream tables carry an ENUM and must learn the new code.
ALTER TABLE live_work_streams
  MODIFY COLUMN cluster_code ENUM('HOME_TECH', 'AUTO_LOGISTICS', 'EVENTS_MEDIA', 'DIGITAL_AI', 'PERSONAL_WELLNESS', 'EDUCATION_CONSULT', 'ARTS_CREATIVE') NOT NULL DEFAULT 'HOME_TECH';
ALTER TABLE live_gift_transactions
  MODIFY COLUMN cluster_code ENUM('HOME_TECH', 'AUTO_LOGISTICS', 'EVENTS_MEDIA', 'DIGITAL_AI', 'PERSONAL_WELLNESS', 'EDUCATION_CONSULT', 'ARTS_CREATIVE') NOT NULL;
