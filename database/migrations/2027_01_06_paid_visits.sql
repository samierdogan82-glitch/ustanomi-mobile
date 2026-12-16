-- Apply once before deploying the appointment endpoints. Dates use UTC.
ALTER TABLE service_requests
  ADD COLUMN visit_issue ENUM('CANCELLED','PRO_ABSENT','CUSTOMER_ABSENT') NULL,
  ADD COLUMN visit_at DATETIME NULL,
  ADD COLUMN visit_offer_at DATETIME NULL,
  ADD COLUMN visit_offer_by BIGINT UNSIGNED NULL,
  ADD COLUMN visit_revision INT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN visit_changed_at DATETIME NULL;
