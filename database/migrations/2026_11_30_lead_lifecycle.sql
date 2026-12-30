-- Lead lifecycle (includes/leads.php, api/leads.php): the owner may cancel an
-- OPEN_FOR_OFFERS lead (cancelled_at), open leads expire 14 days after creation
-- (expires_at is set by the application on insert; leads.php marks the state
-- EXPIRED lazily on read, no cron). Customers attach 1-5 photos to a lead as
-- uploaded_documents LEAD_PHOTO rows via lead_id (leads.id is INT UNSIGNED, so
-- the FK column must match that type).

ALTER TABLE leads
  ADD COLUMN cancelled_at DATETIME NULL,
  ADD COLUMN expires_at DATETIME NULL,
  ADD INDEX idx_leads_state_expires (state, expires_at);

ALTER TABLE uploaded_documents
  MODIFY COLUMN doc_category ENUM('SITE_PHOTO', 'DAMAGE_REPORT', 'MEB_MYK_CERTIFICATE', 'BEFORE_PHOTO', 'AFTER_PHOTO', 'WET_SIGNATURE', 'CARGO_WAYBILL', 'KYC_DOCUMENT', 'LEAD_PHOTO') NOT NULL,
  ADD COLUMN lead_id INT UNSIGNED NULL,
  ADD INDEX idx_doc_lead (lead_id, doc_category),
  ADD CONSTRAINT fk_doc_lead FOREIGN KEY (lead_id) REFERENCES leads(id) ON DELETE CASCADE ON UPDATE CASCADE;
