-- X09. Never fabricate an item split for a legacy offer.
CREATE TABLE offer_versions (
  offer_id INT UNSIGNED NOT NULL,
  revision INT UNSIGNED NOT NULL,
  base_revision INT UNSIGNED NULL,
  status ENUM('CURRENT','PROPOSED','REPLACED','DECLINED','EXPIRED') NOT NULL,
  kind ENUM('FINAL','ESTIMATE') NOT NULL,
  labor_kurus BIGINT UNSIGNED NOT NULL,
  material_kurus BIGINT UNSIGNED NOT NULL,
  travel_kurus BIGINT UNSIGNED NOT NULL,
  tax_kurus BIGINT UNSIGNED NOT NULL,
  total_kurus BIGINT UNSIGNED NOT NULL,
  exclusions VARCHAR(500) NOT NULL,
  change_note VARCHAR(500) NOT NULL DEFAULT '',
  source_message_id BIGINT UNSIGNED NULL,
  valid_until DATETIME NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  decided_at DATETIME NULL,
  decided_by INT UNSIGNED NULL,
  live_status VARCHAR(12) GENERATED ALWAYS AS
    (CASE WHEN status IN ('CURRENT','PROPOSED') THEN status ELSE NULL END) STORED,
  PRIMARY KEY (offer_id, revision),
  UNIQUE KEY uq_offer_live (offer_id, live_status),
  FOREIGN KEY (offer_id) REFERENCES pro_offers(id) ON DELETE CASCADE,
  CHECK (total_kurus = labor_kurus + material_kurus + travel_kurus + tax_kurus),
  CHECK (total_kurus BETWEEN 1000 AND 1000000000)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
