-- Job reviews (api/reviews.php, includes/reviews.php): once the customer
-- releases the escrow (CUSTOMER_APPROVED_RELEASED) they may rate the pro once
-- per job; the pro may answer once. Visible reviews feed the pro's
-- rating_avg / rating_count on pro_social_profiles (recompute_rating_sql()).

CREATE TABLE IF NOT EXISTS job_reviews (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  service_request_id INT UNSIGNED NOT NULL UNIQUE,
  reviewer_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  stars TINYINT UNSIGNED NOT NULL,
  comment VARCHAR(1000) NULL,
  reply VARCHAR(1000) NULL,
  replied_at DATETIME NULL,
  moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_review_pro (pro_user_id, moderation_state, created_at),
  INDEX idx_review_reviewer (reviewer_user_id),
  CONSTRAINT chk_review_stars CHECK (stars BETWEEN 1 AND 5),
  CONSTRAINT fk_review_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE CASCADE,
  CONSTRAINT fk_review_reviewer FOREIGN KEY (reviewer_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_review_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE pro_social_profiles
  ADD COLUMN rating_avg DECIMAL(3,2) NOT NULL DEFAULT 0,
  ADD COLUMN rating_count INT UNSIGNED NOT NULL DEFAULT 0;

-- Reviews can be reported like posts and comments (owner = reviewer).
ALTER TABLE moderation_reports
  MODIFY COLUMN target_type ENUM('TALENT_POST', 'COMMENT', 'DM_MESSAGE', 'LIVE_STREAM', 'PROFILE', 'STORY', 'JOB_REVIEW') NOT NULL;
