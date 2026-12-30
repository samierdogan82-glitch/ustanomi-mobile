-- Daily counters for things no table records on its own (includes/feed-stats.php).
-- First use: profile_views, counted when a pro profile is opened by someone else.
CREATE TABLE IF NOT EXISTS feed_daily_counters (
  stat_date DATE NOT NULL,
  metric VARCHAR(40) NOT NULL,
  count INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (stat_date, metric)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
