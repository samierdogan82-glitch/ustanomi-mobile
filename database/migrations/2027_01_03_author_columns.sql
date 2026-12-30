-- Posts, stories and follows belong to any account, not only pros: the
-- column names say so. RENAME COLUMN is a metadata change (no table copy) and
-- carries the indexes and foreign keys along; index and constraint names stay.
-- Code and this migration must go live together: code from before it reads
-- pro_user_id on these three tables and fails after it.
-- Other tables keep pro_user_id (pro_offers, job_reviews,
-- post_gift_transactions, checkout_agreements, direct_hire_requests): there
-- it really is a pro.
ALTER TABLE talent_posts RENAME COLUMN pro_user_id TO author_user_id;
ALTER TABLE pro_stories RENAME COLUMN pro_user_id TO author_user_id;
ALTER TABLE pro_follows RENAME COLUMN pro_user_id TO target_user_id;
