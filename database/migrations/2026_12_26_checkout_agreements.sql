-- What exactly the customer agreed to at checkout (includes/consent.php
-- record_checkout_agreement). user_consents only says "pre-information form
-- and distance contract, version X, accepted"; this keeps the filled-in
-- particulars of that job: parties, service, price and split, duration,
-- warranty and the cancellation terms, with a SHA-256 of the canonical JSON.
-- Shown to both parties as the receipt (api/escrow_jobs.php action=receipt).
-- Kept for the legal retention period: no cascade from users.

CREATE TABLE IF NOT EXISTS checkout_agreements (
  service_request_id INT UNSIGNED NOT NULL PRIMARY KEY,
  customer_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  lead_id INT UNSIGNED NOT NULL,
  offer_id INT UNSIGNED NOT NULL,
  terms_version VARCHAR(16) NOT NULL,
  snapshot_json TEXT NOT NULL,
  snapshot_sha256 CHAR(64) NOT NULL,
  accepted_at DATETIME NOT NULL,
  ip VARCHAR(45) NULL,
  INDEX idx_agreement_customer (customer_user_id),
  INDEX idx_agreement_pro (pro_user_id),
  CONSTRAINT fk_agreement_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
