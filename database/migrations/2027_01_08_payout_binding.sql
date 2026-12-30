-- No legacy provider approval or transfer method is inferred.
ALTER TABLE pro_payout_profiles
  ADD COLUMN provider_acceptance_ref VARCHAR(120) NULL,
  ADD COLUMN provider_accepted_at DATETIME NULL,
  ADD COLUMN transfer_method ENUM('BANK_FILE') NULL;
ALTER TABLE service_requests ADD COLUMN payout_binding CHAR(64) NULL;
