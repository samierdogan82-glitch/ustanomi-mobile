-- X08. Times are UTC. The public lead projection never contains the address.
ALTER TABLE leads
  ADD COLUMN district VARCHAR(80) NULL,
  ADD COLUMN slot_start DATETIME NULL,
  ADD COLUMN slot_end DATETIME NULL,
  ADD COLUMN budget_kurus BIGINT UNSIGNED NULL,
  ADD INDEX idx_lead_area_slot (state, city, district, slot_start),
  ADD CONSTRAINT chk_lead_slot CHECK (
    (slot_start IS NULL AND slot_end IS NULL AND district IS NULL)
    OR (slot_start IS NOT NULL AND slot_end IS NOT NULL AND slot_end > slot_start AND district IS NOT NULL)
  );

CREATE TABLE lead_addresses (
  lead_id INT UNSIGNED NOT NULL PRIMARY KEY,
  private_address VARCHAR(360) NOT NULL,
  FOREIGN KEY (lead_id) REFERENCES leads(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE service_requests
  ADD COLUMN visit_end_at DATETIME NULL,
  ADD INDEX idx_pro_visits (master_id, visit_at, visit_end_at);
