-- Customer -> pro switch with KYC application (api/me.php action=become_pro,
-- includes/kyc.php, api/admin/kyc.php). The applicant uploads an ID_CARD scan
-- and optional CERTIFICATE(s) via upload_document.php; the application stores
-- the id card in document_id and the first certificate in
-- certificate_document_id. Only the TCKN hash and its last two digits are kept.
-- Pros are never verified automatically any more (auth_kyc.php register_kyc
-- now inserts PENDING_REVIEW / is_verified_master = 0 for MASTER).

ALTER TABLE uploaded_documents
  MODIFY COLUMN doc_category ENUM('SITE_PHOTO', 'DAMAGE_REPORT', 'MEB_MYK_CERTIFICATE', 'BEFORE_PHOTO', 'AFTER_PHOTO', 'WET_SIGNATURE', 'CARGO_WAYBILL', 'KYC_DOCUMENT', 'LEAD_PHOTO', 'ID_CARD', 'CERTIFICATE') NOT NULL;

ALTER TABLE user_kyc_identities
  ADD COLUMN certificate_document_id BIGINT UNSIGNED NULL,
  ADD INDEX idx_kyc_status_created (kyc_status, created_at);
