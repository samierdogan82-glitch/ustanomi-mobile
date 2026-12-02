-- Per-viewer interests for the personal part of the "Senin için" order
-- (includes/feed-affinity.php). Derived data: rebuilt from the viewer's own
-- actions, removed with the account.
CREATE TABLE IF NOT EXISTS user_cluster_affinity (
  user_id INT UNSIGNED NOT NULL,
  cluster_code VARCHAR(40) NOT NULL,
  score DOUBLE NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, cluster_code),
  CONSTRAINT fk_affinity_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS user_feed_profiles (
  user_id INT UNSIGNED NOT NULL PRIMARY KEY,
  home_city VARCHAR(80) NULL,
  computed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_feed_profile_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
