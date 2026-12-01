-- Checkout consent (includes/consent.php, api/checkout.php): accepting an
-- offer now requires the customer to confirm the Ön Bilgilendirme Formu and
-- the Mesafeli Hizmet Sözleşmesi. Each acceptance is kept in user_consents
-- like the sign-in consents, with the escrow job it belongs to so a dispute
-- can prove which text version was accepted for which job. NULL for the
-- sign-in rows (kullanim-kosullari, kvkk).

ALTER TABLE user_consents
  ADD COLUMN service_request_id INT UNSIGNED NULL AFTER ip,
  ADD INDEX idx_consent_request (service_request_id),
  ADD CONSTRAINT fk_consent_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE SET NULL;
