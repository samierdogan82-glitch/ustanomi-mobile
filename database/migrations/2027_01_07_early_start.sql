-- New checkouts only. Never assume historical consent.
ALTER TABLE service_requests
  ADD COLUMN visit_early_until DATETIME NULL,
  ADD COLUMN visit_consent JSON NULL;
