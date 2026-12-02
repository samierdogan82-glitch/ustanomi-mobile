-- "Senin için" quality score (includes/feed-rank.php). Filled by
-- scripts/feed-rank.php or lazily by the feed request; 0 until then, so the
-- feed falls back to the old trending order for unscored rows.
ALTER TABLE talent_posts
  ADD COLUMN rank_score DOUBLE NOT NULL DEFAULT 0,
  ADD COLUMN rank_updated_at DATETIME NULL,
  ADD INDEX idx_talent_rank (rank_score DESC, id DESC),
  ADD INDEX idx_talent_rank_updated (rank_updated_at);
