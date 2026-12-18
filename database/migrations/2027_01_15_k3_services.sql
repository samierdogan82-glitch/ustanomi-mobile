-- K3: district remains the primary service area for older clients.
ALTER TABLE pro_social_profiles
  ADD COLUMN service_districts JSON NULL,
  ADD COLUMN workshop_address VARCHAR(360) NULL;

ALTER TABLE leads
  ALTER COLUMN category SET DEFAULT 'Tadilat & Dekorasyon',
  ALTER COLUMN city SET DEFAULT 'Konya',
  ADD COLUMN service_location ENUM('CUSTOMER','WORKSHOP') NOT NULL DEFAULT 'CUSTOMER',
  ADD COLUMN visit_kind ENUM('START','SURVEY') NOT NULL DEFAULT 'START';

ALTER TABLE service_requests
  ADD COLUMN service_location ENUM('CUSTOMER','WORKSHOP') NOT NULL DEFAULT 'CUSTOMER',
  ADD COLUMN visit_kind ENUM('START','SURVEY') NOT NULL DEFAULT 'START';
