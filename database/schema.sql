-- ============================================================================
-- Ustanomi - Güvenli Havuz (Escrow) & Doğrulanmış Usta Ağı (MySQL 8.0+ Schema)
-- InnoDB, UTF8MB4, Foreign Keys, Escrow State Machine & Document Upload Audit
-- ============================================================================

-- Veritabanı burada oluşturulmaz/seçilmez: scripts/migrate.php DB_NAME ile bağlanır.
-- Elle yüklerken: mysql -u USER -p DB_NAME < database/schema.sql (DB utf8mb4_unicode_ci ile oluşturulmuş olmalı).

CREATE TABLE IF NOT EXISTS users (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  email VARCHAR(190) NOT NULL UNIQUE,
  phone VARCHAR(20) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  full_name VARCHAR(150) NOT NULL,
  role ENUM('CUSTOMER', 'MASTER', 'ADMIN') NOT NULL DEFAULT 'CUSTOMER',
  is_verified_master TINYINT(1) NOT NULL DEFAULT 0,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_users_role_active (role, is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS service_requests (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  request_code VARCHAR(32) NOT NULL UNIQUE,
  customer_id INT UNSIGNED NOT NULL,
  master_id INT UNSIGNED NULL,
  category VARCHAR(80) NOT NULL,
  city VARCHAR(80) NOT NULL,
  district VARCHAR(80) NOT NULL,
  title VARCHAR(180) NOT NULL,
  description TEXT NOT NULL,
  agreed_amount_cents BIGINT UNSIGNED NOT NULL DEFAULT 0,
  escrow_status ENUM(
    'PENDING_PAYMENT',
    'FUNDS_HELD_IN_POOL',
    'WORK_IN_PROGRESS',
    'CUSTOMER_APPROVED_RELEASED',
    'DISPUTED',
    'REFUNDED',
    'PAYMENT_FAILED'
  ) NOT NULL DEFAULT 'PENDING_PAYMENT',
  work_done_at DATETIME NULL,
  review_requested_at DATETIME NULL,
  visit_issue ENUM('CANCELLED','PRO_ABSENT','CUSTOMER_ABSENT') NULL,
  visit_at DATETIME NULL,
  visit_offer_at DATETIME NULL,
  visit_offer_by BIGINT UNSIGNED NULL,
  visit_revision INT UNSIGNED NOT NULL DEFAULT 0,
  visit_changed_at DATETIME NULL,
  visit_early_until DATETIME NULL,
  visit_consent JSON NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_req_customer FOREIGN KEY (customer_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_req_master FOREIGN KEY (master_id) REFERENCES users(id) ON DELETE SET NULL ON UPDATE CASCADE,
  INDEX idx_req_customer_status (customer_id, escrow_status),
  INDEX idx_req_master_status (master_id, escrow_status),
  INDEX idx_sr_auto_release (escrow_status, work_done_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS escrow_transactions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  service_request_id INT UNSIGNED NOT NULL,
  provider ENUM('PAYTR', 'IYZICO', 'FAKE') NOT NULL,
  provider_reference VARCHAR(120) NOT NULL UNIQUE,
  refund_reference VARCHAR(120) NULL,
  amount_cents BIGINT UNSIGNED NOT NULL,
  status ENUM('PENDING', 'HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER', 'FAILED') NOT NULL DEFAULT 'HELD',
  webhook_verified TINYINT(1) NOT NULL DEFAULT 1,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_escrow_req FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT uq_escrow_tx_service_request UNIQUE (service_request_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS uploaded_documents (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  uploader_user_id INT UNSIGNED NOT NULL,
  service_request_id INT UNSIGNED NULL,
  doc_category ENUM('SITE_PHOTO', 'DAMAGE_REPORT', 'MEB_MYK_CERTIFICATE') NOT NULL,
  stored_filename VARCHAR(120) NOT NULL UNIQUE,
  detected_mime VARCHAR(64) NOT NULL,
  file_size_bytes INT UNSIGNED NOT NULL,
  sha256_checksum CHAR(64) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_doc_user FOREIGN KEY (uploader_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_doc_req FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE SET NULL ON UPDATE CASCADE,
  INDEX idx_doc_user_cat (uploader_user_id, doc_category)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS security_audit_logs (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  actor_user_id INT UNSIGNED NULL,
  actor_role VARCHAR(32) NULL,
  action VARCHAR(80) NOT NULL,
  target_type VARCHAR(50) NOT NULL,
  target_id VARCHAR(64) NULL,
  ip_address VARCHAR(45) NOT NULL,
  metadata_json JSON NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_audit_action_created (action, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- AI Studio Lead -> Pro Offer -> Single Acceptance & Split-Payment Tables
-- ============================================================================

CREATE TABLE IF NOT EXISTS leads (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  owner_customer_id INT UNSIGNED NOT NULL,
  phone VARCHAR(20) NOT NULL,
  service_title VARCHAR(180) NOT NULL,
  category VARCHAR(80) NOT NULL DEFAULT 'Genel Tadilat',
  city VARCHAR(80) NOT NULL DEFAULT 'İstanbul',
  details TEXT NOT NULL,
  urgency VARCHAR(80) NOT NULL DEFAULT 'Bu Hafta İçinde',
  verified TINYINT(1) NOT NULL DEFAULT 1,
  state ENUM(
    'DRAFT',
    'OPEN_FOR_OFFERS',
    'OFFER_ACCEPTED',
    'IN_PROGRESS',
    'COMPLETED',
    'CANCELLED',
    'EXPIRED'
  ) NOT NULL DEFAULT 'OPEN_FOR_OFFERS',
  accepted_offer_id INT UNSIGNED NULL,
  assigned_pro_user_id INT UNSIGNED NULL,
  assigned_job_id VARCHAR(48) NULL,
  version INT UNSIGNED NOT NULL DEFAULT 1,
  client_request_id VARCHAR(64) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uq_leads_client_request (owner_customer_id, client_request_id),
  CONSTRAINT fk_lead_owner FOREIGN KEY (owner_customer_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_leads_state_category (state, category, city),
  INDEX idx_leads_owner (owner_customer_id, state)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS pro_offers (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  lead_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  sub_merchant_id VARCHAR(64) NOT NULL,
  pro_display_name VARCHAR(150) NOT NULL,
  category VARCHAR(80) NOT NULL,
  price_kurus BIGINT UNSIGNED NOT NULL,
  estimated_duration VARCHAR(80) NOT NULL,
  warranty_label VARCHAR(120) NOT NULL,
  proposal_note TEXT NOT NULL,
  state ENUM(
    'PENDING',
    'ACCEPTED',
    'COMPLETED',
    'REJECTED',
    'WITHDRAWN',
    'EXPIRED'
  ) NOT NULL DEFAULT 'PENDING',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_offer_lead FOREIGN KEY (lead_id) REFERENCES leads(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_offer_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_offers_lead_state (lead_id, state),
  INDEX idx_offers_pro_state (pro_user_id, state)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS ledger_transactions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  transaction_id VARCHAR(64) NOT NULL UNIQUE,
  idempotency_key VARCHAR(96) NOT NULL UNIQUE,
  lead_id INT UNSIGNED NOT NULL,
  offer_id INT UNSIGNED NOT NULL,
  sub_merchant_id VARCHAR(64) NOT NULL,
  total_amount_kurus BIGINT UNSIGNED NOT NULL,
  sub_merchant_share_kurus BIGINT UNSIGNED NOT NULL,
  platform_commission_kurus BIGINT UNSIGNED NOT NULL,
  payment_gateway ENUM('IYZICO_ESCROW', 'PAYTR_ESCROW') NOT NULL DEFAULT 'IYZICO_ESCROW',
  escrow_status ENUM('HAVUZ_HESAPTA', 'USTAYA_AKTARILDI', 'IADE_EDILDI') NOT NULL DEFAULT 'HAVUZ_HESAPTA',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_ledger_lead FOREIGN KEY (lead_id) REFERENCES leads(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_ledger_offer FOREIGN KEY (offer_id) REFERENCES pro_offers(id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Universal Professions, Urgent Job Feed & Instagram/TikTok Pro Showcase Tables
-- ============================================================================

CREATE TABLE IF NOT EXISTS pro_social_profiles (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL UNIQUE,
  handle VARCHAR(64) NOT NULL UNIQUE,
  profession_title VARCHAR(140) NOT NULL,
  cluster_code VARCHAR(40) NOT NULL DEFAULT 'HOME_TECH',
  city VARCHAR(80) NOT NULL DEFAULT 'İstanbul',
  district VARCHAR(80) NOT NULL DEFAULT '',
  work_mode ENUM('ONSITE', 'REMOTE', 'WORKSHOP', 'HYBRID') NOT NULL DEFAULT 'ONSITE',
  warranty_months TINYINT UNSIGNED NOT NULL DEFAULT 0,
  availability_mode ENUM('OPEN', 'CLOSED', 'ON_DUTY_24_7', 'AUTO') NOT NULL DEFAULT 'AUTO',
  open_hour TINYINT UNSIGNED NOT NULL DEFAULT 8,
  close_hour TINYINT UNSIGNED NOT NULL DEFAULT 20,
  response_time_minutes SMALLINT UNSIGNED NOT NULL DEFAULT 4,
  followers_count INT UNSIGNED NOT NULL DEFAULT 0,
  price_menu_json JSON NULL,
  story_highlights_json JSON NULL,
  media_grid_json JSON NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_social_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE,
  INDEX idx_social_cluster_mode (cluster_code, availability_mode, city)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS urgent_job_posts (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  urgent_post_code VARCHAR(32) NOT NULL UNIQUE,
  customer_user_id INT UNSIGNED NOT NULL,
  cluster_code VARCHAR(40) NOT NULL,
  urgency_code ENUM('EMERGENCY_30M', 'TODAY', 'SCHEDULED') NOT NULL DEFAULT 'EMERGENCY_30M',
  city VARCHAR(80) NOT NULL DEFAULT 'İstanbul',
  district VARCHAR(80) NOT NULL DEFAULT 'Kadıköy',
  title VARCHAR(180) NOT NULL,
  description TEXT NOT NULL,
  estimated_budget_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  status ENUM('OPEN', 'MATCHED', 'COMPLETED', 'CANCELLED') NOT NULL DEFAULT 'OPEN',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_urgent_customer FOREIGN KEY (customer_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_urgent_open_cluster (status, urgency_code, cluster_code, city)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Talent Discovery Feed (Like-Boosted Ranking) & "Seninle Çalışmak İstiyorum" Direct Hire
-- ============================================================================

CREATE TABLE IF NOT EXISTS talent_posts (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  pro_user_id INT UNSIGNED NOT NULL,
  pro_handle VARCHAR(64) NOT NULL,
  cluster_code VARCHAR(40) NOT NULL DEFAULT 'HOME_TECH',
  skill_title VARCHAR(180) NOT NULL,
  description TEXT NOT NULL,
  starting_price_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  video_filename VARCHAR(80) NULL,
  video_mime VARCHAR(40) NULL,
  video_size_bytes BIGINT UNSIGNED NULL,
  video_sha256 CHAR(64) NULL,
  client_request_id VARCHAR(64) NULL,
  video_duration_ms INT UNSIGNED NULL,
  poster_filename VARCHAR(80) NULL,
  likes_count INT UNSIGNED NOT NULL DEFAULT 0,
  work_requests_count INT UNSIGNED NOT NULL DEFAULT 0,
  total_gift_coins BIGINT UNSIGNED NOT NULL DEFAULT 0,
  trending_score INT UNSIGNED NOT NULL DEFAULT 100,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_talent_video_sha (pro_user_id, video_sha256),
  UNIQUE KEY uq_talent_client_request (pro_user_id, client_request_id),
  CONSTRAINT fk_talent_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE,
  INDEX idx_talent_trending (trending_score DESC, likes_count DESC)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS direct_hire_requests (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  request_code VARCHAR(32) NOT NULL UNIQUE,
  talent_post_id INT UNSIGNED NOT NULL,
  customer_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  offered_budget_kurus BIGINT UNSIGNED NOT NULL,
  pro_net_share_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  customer_note TEXT NOT NULL,
  preferred_schedule VARCHAR(120) NOT NULL DEFAULT 'En Kısa Sürede',
  status ENUM('SENT', 'ACCEPTED_BY_PRO', 'IN_ESCROW', 'COMPLETED', 'DECLINED') NOT NULL DEFAULT 'SENT',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_hire_talent FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_hire_customer FOREIGN KEY (customer_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_hire_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_hire_pro_status (pro_user_id, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Commercial KYC Identity Verification (TCKN / VKN / IBAN) & Password Reset OTP
-- ============================================================================

CREATE TABLE IF NOT EXISTS user_kyc_identities (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL UNIQUE,
  tckn_sha256 CHAR(64) NOT NULL UNIQUE,
  tckn_masked CHAR(11) NOT NULL,
  vkn_masked VARCHAR(16) NULL,
  iban_masked VARCHAR(34) NULL,
  birth_year SMALLINT UNSIGNED NULL,
  kvkk_consent_at DATETIME NOT NULL,
  escrow_contract_consent_at DATETIME NOT NULL,
  kyc_status ENUM('VERIFIED_ALGORITHMIC', 'NVİ_KPS_VERIFIED', 'SUSPENDED') NOT NULL DEFAULT 'VERIFIED_ALGORITHMIC',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_kyc_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS password_reset_tokens (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  token_sha256 CHAR(64) NOT NULL,
  expires_at DATETIME NOT NULL,
  used_at DATETIME NULL,
  request_ip VARCHAR(45) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_reset_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE,
  INDEX idx_reset_user_expires (user_id, expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- B2B Industrial / Auto Repair / Spare Parts Tenders & Sealed Private Proforma Bids
-- ============================================================================

CREATE TABLE IF NOT EXISTS b2b_tenders (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  tender_code VARCHAR(32) NOT NULL UNIQUE,
  buyer_user_id INT UNSIGNED NOT NULL,
  tender_category ENUM('AUTO_REPAIR_PARTS', 'INDUSTRIAL_MANUFACTURING', 'WHOLESALE_PROCUREMENT') NOT NULL DEFAULT 'AUTO_REPAIR_PARTS',
  title VARCHAR(180) NOT NULL,
  vehicle_or_machine_spec VARCHAR(180) NOT NULL,
  parts_bom_list TEXT NOT NULL,
  city VARCHAR(80) NOT NULL DEFAULT 'İstanbul',
  status ENUM('OPEN_FOR_SEALED_BIDS', 'PROFORMA_CONTRACT_LOCKED', 'IN_ESCROW_POOL', 'DELIVERED_RELEASED', 'CANCELLED') NOT NULL DEFAULT 'OPEN_FOR_SEALED_BIDS',
  locked_proforma_id BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_tender_buyer FOREIGN KEY (buyer_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_tender_cat_status (tender_category, status, city)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS b2b_sealed_proforma_bids (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  proforma_ref_code VARCHAR(40) NOT NULL UNIQUE,
  contract_ref_code VARCHAR(40) NOT NULL UNIQUE,
  tender_id INT UNSIGNED NOT NULL,
  supplier_user_id INT UNSIGNED NOT NULL,
  supplier_company_title VARCHAR(160) NOT NULL,
  part_origin_type ENUM('ORIGINAL_OEM', 'CERTIFIED_EQUIVALENT', 'CUSTOM_MANUFACTURED') NOT NULL DEFAULT 'ORIGINAL_OEM',
  parts_description TEXT NOT NULL,
  parts_amount_kurus BIGINT UNSIGNED NOT NULL,
  labor_amount_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  kdv_rate_percent TINYINT UNSIGNED NOT NULL DEFAULT 20,
  kdv_amount_kurus BIGINT UNSIGNED NOT NULL,
  grand_total_kurus BIGINT UNSIGNED NOT NULL,
  supplier_net_share_kurus BIGINT UNSIGNED NOT NULL,
  escrow_pool_fee_kurus BIGINT UNSIGNED NOT NULL,
  warranty_months SMALLINT UNSIGNED NOT NULL DEFAULT 12,
  delivery_days SMALLINT UNSIGNED NOT NULL DEFAULT 2,
  valid_until_date DATE NOT NULL,
  escrow_provider ENUM('IYZICO_ESCROW', 'PAYTR_ESCROW') NOT NULL DEFAULT 'IYZICO_ESCROW',
  status ENUM('SEALED_SUBMITTED', 'BUYER_ACCEPTED_ESCROW', 'REJECTED') NOT NULL DEFAULT 'SEALED_SUBMITTED',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_proforma_tender FOREIGN KEY (tender_id) REFERENCES b2b_tenders(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_proforma_supplier FOREIGN KEY (supplier_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_proforma_tender_supplier (tender_id, supplier_user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Omnichannel Social Media & Commercial Marketplace Auto-Sync (Sahibinden, IG, TikTok, Maps, WA)
-- ============================================================================

CREATE TABLE IF NOT EXISTS external_commerce_connections (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  connector_code ENUM(
    'SAHIBINDEN_STORE',
    'INSTAGRAM_BUSINESS',
    'TIKTOK_CREATOR',
    'GOOGLE_BUSINESS_MAPS',
    'WHATSAPP_CATALOG',
    'TRENDYOL_HEPSIBURADA'
  ) NOT NULL,
  source_url VARCHAR(500) NOT NULL,
  external_handle_or_store VARCHAR(140) NOT NULL,
  imported_items_count INT UNSIGNED NOT NULL DEFAULT 0,
  auto_sync_enabled TINYINT(1) NOT NULL DEFAULT 1,
  synced_payload_json JSON NULL,
  last_synced_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_ext_conn_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE,
  UNIQUE KEY uq_user_connector (user_id, connector_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Instagram Direct (DM) Chat & In-Thread Proforma Escrow Approval Table
-- ============================================================================

CREATE TABLE IF NOT EXISTS dm_messages (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  thread_code VARCHAR(48) NOT NULL,
  sender_user_id INT UNSIGNED NOT NULL,
  recipient_user_id INT UNSIGNED NOT NULL,
  message_type ENUM('TEXT', 'PROFORMA_ESCROW_CARD', 'LOCATION_PIN') NOT NULL DEFAULT 'TEXT',
  message_body TEXT NOT NULL,
  proforma_total_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  pro_net_share_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  is_escrow_locked TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_dm_sender FOREIGN KEY (sender_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_dm_recipient FOREIGN KEY (recipient_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_dm_thread_created (thread_code, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Work-In-Progress Live Streams & Profession-Specific Gift Ledger (Kuruş-Exact)
-- ============================================================================

CREATE TABLE IF NOT EXISTS live_work_streams (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  stream_code VARCHAR(32) NOT NULL UNIQUE,
  streamer_user_id INT UNSIGNED NOT NULL,
  cluster_code ENUM('HOME_TECH', 'AUTO_LOGISTICS', 'EVENTS_MEDIA', 'DIGITAL_AI', 'PERSONAL_WELLNESS', 'EDUCATION_CONSULT', 'ARTS_CREATIVE') NOT NULL DEFAULT 'HOME_TECH',
  work_title VARCHAR(180) NOT NULL,
  current_stage_label VARCHAR(140) NOT NULL,
  city VARCHAR(80) NOT NULL DEFAULT 'İstanbul',
  viewer_count INT UNSIGNED NOT NULL DEFAULT 0,
  total_gift_coins BIGINT UNSIGNED NOT NULL DEFAULT 0,
  creator_net_earned_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  stream_status ENUM('LIVE', 'ENDED', 'SUSPENDED') NOT NULL DEFAULT 'LIVE',
  started_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  ended_at DATETIME NULL,
  CONSTRAINT fk_live_streamer FOREIGN KEY (streamer_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_live_cluster_status (cluster_code, stream_status, viewer_count)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS live_gift_transactions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  receipt_code VARCHAR(64) NOT NULL UNIQUE,
  stream_id BIGINT UNSIGNED NOT NULL,
  sender_user_id INT UNSIGNED NOT NULL,
  streamer_user_id INT UNSIGNED NOT NULL,
  cluster_code ENUM('HOME_TECH', 'AUTO_LOGISTICS', 'EVENTS_MEDIA', 'DIGITAL_AI', 'PERSONAL_WELLNESS', 'EDUCATION_CONSULT', 'ARTS_CREATIVE') NOT NULL,
  gift_code VARCHAR(40) NOT NULL,
  gift_tier ENUM('STANDARD', 'PRO', 'LEGEND') NOT NULL DEFAULT 'STANDARD',
  quantity SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  total_coins INT UNSIGNED NOT NULL,
  gross_amount_kurus BIGINT UNSIGNED NOT NULL,
  creator_net_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  supporter_note VARCHAR(240) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_gift_stream FOREIGN KEY (stream_id) REFERENCES live_work_streams(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_gift_sender FOREIGN KEY (sender_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_gift_streamer FOREIGN KEY (streamer_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_gift_streamer_created (streamer_user_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- MIGRATION 2026_11_26_001 — Admin Console (Yönetim Paneli)
-- Additive only: new tables + ADD COLUMN / ENUM value extensions. No column is dropped.
-- All money columns are BIGINT kuruş. Run once on an existing database.
-- ============================================================================

CREATE TABLE IF NOT EXISTS admin_users (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  email VARCHAR(190) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  full_name VARCHAR(150) NOT NULL,
  role ENUM('SUPER_ADMIN', 'FINANCE', 'MODERATOR', 'SUPPORT') NOT NULL DEFAULT 'SUPPORT',
  role_changed_at DATETIME NULL,
  totp_secret_enc VARBINARY(255) NULL,
  totp_enabled TINYINT(1) NOT NULL DEFAULT 0,
  last_totp_step BIGINT UNSIGNED NULL,
  linked_user_id INT UNSIGNED NULL,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  failed_login_count SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  locked_until DATETIME NULL,
  last_login_at DATETIME NULL,
  created_by_admin_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_admin_linked_user FOREIGN KEY (linked_user_id) REFERENCES users(id) ON DELETE SET NULL ON UPDATE CASCADE,
  INDEX idx_admin_role_active (role, is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS admin_sessions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  admin_user_id INT UNSIGNED NOT NULL,
  session_token_sha256 CHAR(64) NOT NULL UNIQUE,
  csrf_token CHAR(64) NOT NULL,
  totp_verified TINYINT(1) NOT NULL DEFAULT 0,
  ip_address VARCHAR(45) NOT NULL,
  user_agent VARCHAR(255) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_activity_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  revoked_at DATETIME NULL,
  CONSTRAINT fk_admin_session_user FOREIGN KEY (admin_user_id) REFERENCES admin_users(id) ON DELETE CASCADE ON UPDATE CASCADE,
  INDEX idx_admin_session_active (admin_user_id, revoked_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Append-only, hash-chained audit trail. The application exposes no UPDATE/DELETE path.
CREATE TABLE IF NOT EXISTS admin_audit_log (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  admin_user_id INT UNSIGNED NULL,
  admin_role VARCHAR(20) NOT NULL DEFAULT 'ANONYMOUS',
  action VARCHAR(80) NOT NULL,
  target_type VARCHAR(50) NOT NULL,
  target_id VARCHAR(64) NULL,
  -- LONGTEXT (not JSON) keeps the exact bytes that were hashed, so the chain can be re-verified.
  before_json LONGTEXT NULL,
  after_json LONGTEXT NULL,
  reason VARCHAR(500) NOT NULL DEFAULT '',
  ip_address VARCHAR(45) NOT NULL,
  prev_hash CHAR(64) NOT NULL,
  row_hash CHAR(64) NOT NULL UNIQUE,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_admin_audit_action (action, created_at),
  INDEX idx_admin_audit_target (target_type, target_id),
  INDEX idx_admin_audit_ip (ip_address, action, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS moderation_reports (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  reporter_user_id INT UNSIGNED NOT NULL,
  target_type ENUM('TALENT_POST', 'COMMENT', 'DM_MESSAGE', 'LIVE_STREAM', 'PROFILE') NOT NULL,
  target_id BIGINT UNSIGNED NOT NULL,
  target_owner_user_id INT UNSIGNED NULL,
  reason_code ENUM('SPAM', 'FRAUD', 'ABUSE', 'OFF_PLATFORM_PAYMENT', 'INAPPROPRIATE', 'OTHER') NOT NULL DEFAULT 'OTHER',
  details VARCHAR(500) NOT NULL DEFAULT '',
  status ENUM('OPEN', 'HIDDEN', 'DELETED', 'WARNED', 'DISMISSED') NOT NULL DEFAULT 'OPEN',
  handled_by_admin_id INT UNSIGNED NULL,
  handled_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_modrep_reporter FOREIGN KEY (reporter_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_modrep_admin FOREIGN KEY (handled_by_admin_id) REFERENCES admin_users(id) ON DELETE SET NULL ON UPDATE CASCADE,
  INDEX idx_modrep_status (status, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Versioned settings: a new row per change. Readers pick the row whose effective_from
-- is the latest one <= the transaction timestamp, so rate changes never apply retroactively.
CREATE TABLE IF NOT EXISTS platform_settings (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  setting_key VARCHAR(80) NOT NULL,
  setting_value_json JSON NOT NULL,
  effective_from DATETIME NOT NULL,
  created_by_admin_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_settings_admin FOREIGN KEY (created_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  UNIQUE KEY uq_setting_version (setting_key, effective_from)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS payout_batches (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  batch_code VARCHAR(40) NOT NULL UNIQUE,
  idempotency_key VARCHAR(96) NOT NULL UNIQUE,
  status ENUM('PENDING_APPROVAL', 'APPROVED', 'PAID', 'CANCELLED') NOT NULL DEFAULT 'PENDING_APPROVAL',
  items_count INT UNSIGNED NOT NULL,
  gross_kurus BIGINT UNSIGNED NOT NULL,
  pro_net_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  items_json JSON NOT NULL,
  created_by_admin_id INT UNSIGNED NOT NULL,
  approved_by_admin_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  approved_at DATETIME NULL,
  paid_at DATETIME NULL,
  paid_by_admin_id INT UNSIGNED NULL,
  bank_reference VARCHAR(64) NULL,
  -- G6: ON UPDATE CASCADE yerine RESTRICT — admin_users.id hiçbir kod
  -- yolunda UPDATE edilmiyor (grep ile doğrulandı), CASCADE zaten hiç
  -- tetiklenmiyordu; RESTRICT, chk_payout_four_eyes CHECK'iyle çakışan
  -- MySQL hata 3823'ü (CASCADE'li FK sütunu CHECK'te kullanılamaz) çözer.
  CONSTRAINT fk_payout_creator FOREIGN KEY (created_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_payout_approver FOREIGN KEY (approved_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_payout_payer FOREIGN KEY (paid_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_payout_conservation CHECK (pro_net_kurus + platform_fee_kurus = gross_kurus),
  CONSTRAINT chk_payout_four_eyes CHECK (approved_by_admin_id IS NULL OR approved_by_admin_id <> created_by_admin_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Four-eyes (çift imza) queue for manual escrow release/refund.
CREATE TABLE IF NOT EXISTS admin_dual_approvals (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  idempotency_key VARCHAR(96) NOT NULL UNIQUE,
  action_type ENUM('ESCROW_RELEASE', 'ESCROW_REFUND', 'DISPUTE_DECISION') NOT NULL,
  service_request_id INT UNSIGNED NOT NULL,
  amount_kurus BIGINT UNSIGNED NOT NULL,
  pro_net_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  customer_refund_kurus BIGINT UNSIGNED NOT NULL DEFAULT 0,
  dispute_final_decision VARCHAR(32) NULL,
  suggested_decision VARCHAR(40) NULL,
  refund_reference VARCHAR(120) NULL,
  reason VARCHAR(500) NOT NULL,
  status ENUM('PENDING', 'EXECUTING', 'EXECUTED', 'REJECTED') NOT NULL DEFAULT 'PENDING',
  requested_by_admin_id INT UNSIGNED NOT NULL,
  decided_by_admin_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  decided_at DATETIME NULL,
  CONSTRAINT fk_dual_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  -- G6: aynı gerekçe (yukarıdaki payout_batches'a bkz.) — RESTRICT,
  -- chk_dual_four_eyes CHECK'iyle çakışan hata 3823'ü çözer.
  CONSTRAINT fk_dual_requester FOREIGN KEY (requested_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_dual_decider FOREIGN KEY (decided_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_dual_conservation CHECK (pro_net_kurus + platform_fee_kurus + customer_refund_kurus = amount_kurus),
  CONSTRAINT chk_dual_four_eyes CHECK (decided_by_admin_id IS NULL OR decided_by_admin_id <> requested_by_admin_id),
  INDEX idx_dual_status (status, created_at),
  INDEX idx_dual_request_status (service_request_id, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS escrow_dispute_decisions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  idempotency_key VARCHAR(96) NOT NULL UNIQUE,
  service_request_id INT UNSIGNED NOT NULL UNIQUE,
  total_kurus BIGINT UNSIGNED NOT NULL,
  suggested_decision VARCHAR(40) NOT NULL,
  final_decision ENUM('RELEASE_FULL_TO_PRO', 'PARTIAL_SETTLEMENT', 'FULL_REFUND_TO_CUSTOMER') NOT NULL,
  customer_refund_kurus BIGINT UNSIGNED NOT NULL,
  pro_payout_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  evidence_json JSON NOT NULL,
  reason VARCHAR(500) NOT NULL,
  decided_by_admin_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_dispute_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_dispute_admin FOREIGN KEY (decided_by_admin_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT chk_dispute_conservation CHECK (customer_refund_kurus + pro_payout_kurus + platform_fee_kurus = total_kurus)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS admin_user_notes (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  admin_user_id INT UNSIGNED NOT NULL,
  note VARCHAR(1000) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_note_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT fk_note_admin FOREIGN KEY (admin_user_id) REFERENCES admin_users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_note_user (user_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Additive column / ENUM extensions on existing tables
ALTER TABLE users
  ADD COLUMN is_suspended TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN suspended_reason VARCHAR(500) NULL,
  ADD COLUMN suspended_at DATETIME NULL,
  ADD COLUMN efatura_badge TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN deletion_requested_at DATETIME NULL,
  ADD COLUMN deleted_at DATETIME NULL;

ALTER TABLE user_kyc_identities
  MODIFY COLUMN kyc_status ENUM('VERIFIED_ALGORITHMIC', 'NVİ_KPS_VERIFIED', 'SUSPENDED', 'PENDING_REVIEW', 'REJECTED') NOT NULL DEFAULT 'VERIFIED_ALGORITHMIC',
  ADD COLUMN document_id BIGINT UNSIGNED NULL,
  ADD COLUMN rejection_reason VARCHAR(500) NULL,
  ADD COLUMN reviewed_by_admin_id INT UNSIGNED NULL,
  ADD COLUMN reviewed_at DATETIME NULL;

ALTER TABLE service_requests
  ADD COLUMN released_milestones TINYINT UNSIGNED NOT NULL DEFAULT 0;

ALTER TABLE escrow_transactions
  ADD COLUMN efatura_status ENUM('NOT_ISSUED', 'QUEUED', 'ISSUED', 'FAILED') NOT NULL DEFAULT 'NOT_ISSUED',
  ADD COLUMN efatura_uuid CHAR(36) NULL,
  ADD COLUMN payout_batch_id BIGINT UNSIGNED NULL,
  ADD INDEX idx_escrow_payout (status, payout_batch_id);

ALTER TABLE uploaded_documents
  MODIFY COLUMN doc_category ENUM('SITE_PHOTO', 'DAMAGE_REPORT', 'MEB_MYK_CERTIFICATE', 'BEFORE_PHOTO', 'AFTER_PHOTO', 'WET_SIGNATURE', 'CARGO_WAYBILL', 'KYC_DOCUMENT') NOT NULL;

ALTER TABLE live_work_streams
  ADD COLUMN suspended_by_admin_id INT UNSIGNED NULL,
  ADD COLUMN suspended_reason VARCHAR(500) NULL;

ALTER TABLE talent_posts
  ADD COLUMN moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE';

-- Owner-side soft delete (api/social.php action=delete_post): file kept 30 days, then purged.
ALTER TABLE talent_posts
  ADD COLUMN deleted_at DATETIME NULL AFTER moderation_state;

ALTER TABLE dm_messages
  ADD COLUMN moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE';

CREATE TABLE IF NOT EXISTS talent_likes (
  user_id INT UNSIGNED NOT NULL,
  talent_post_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, talent_post_id),
  INDEX idx_like_post (talent_post_id),
  CONSTRAINT fk_like_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_like_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS talent_saves (
  user_id INT UNSIGNED NOT NULL,
  talent_post_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, talent_post_id),
  INDEX idx_save_user_time (user_id, created_at),
  CONSTRAINT fk_save_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_save_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS pro_follows (
  follower_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (follower_user_id, pro_user_id),
  INDEX idx_follow_pro (pro_user_id),
  CONSTRAINT fk_follow_follower FOREIGN KEY (follower_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_follow_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS talent_comments (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  talent_post_id INT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  body VARCHAR(500) NOT NULL,
  moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_comment_post (talent_post_id, moderation_state, id),
  CONSTRAINT fk_comment_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE,
  CONSTRAINT fk_comment_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN comments_count INT UNSIGNED NOT NULL DEFAULT 0 AFTER likes_count;

CREATE TABLE IF NOT EXISTS dm_thread_reads (
  user_id INT UNSIGNED NOT NULL,
  thread_code VARCHAR(48) NOT NULL,
  last_read_message_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, thread_code),
  CONSTRAINT fk_dmread_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS user_notifications (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  notif_type ENUM('NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM') NOT NULL,
  title VARCHAR(120) NOT NULL,
  body VARCHAR(255) NOT NULL DEFAULT '',
  deep_link VARCHAR(160) NOT NULL DEFAULT '',
  is_read TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_notif_user (user_id, is_read, id),
  CONSTRAINT fk_notif_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS device_push_tokens (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  platform ENUM('ANDROID', 'IOS', 'WEB') NOT NULL,
  token VARCHAR(255) NOT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uq_push_token (token),
  INDEX idx_push_user (user_id),
  CONSTRAINT fk_push_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Inbox query: latest message per thread for a user.
ALTER TABLE dm_messages
  ADD INDEX idx_dm_recipient (recipient_user_id, id),
  ADD INDEX idx_dm_sender (sender_user_id, id);

CREATE TABLE IF NOT EXISTS pro_stories (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  pro_user_id INT UNSIGNED NOT NULL,
  media_type ENUM('IMAGE', 'VIDEO') NOT NULL,
  media_filename VARCHAR(80) NOT NULL,
  media_mime VARCHAR(40) NOT NULL,
  media_size_bytes BIGINT UNSIGNED NOT NULL,
  duration_ms INT UNSIGNED NOT NULL DEFAULT 5000,
  caption VARCHAR(200) NOT NULL DEFAULT '',
  moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  INDEX idx_story_active (moderation_state, expires_at, pro_user_id),
  INDEX idx_story_pro (pro_user_id, expires_at),
  CONSTRAINT fk_story_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS story_views (
  story_id BIGINT UNSIGNED NOT NULL,
  viewer_user_id INT UNSIGNED NOT NULL,
  viewed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (story_id, viewer_user_id),
  INDEX idx_story_view_viewer (viewer_user_id),
  CONSTRAINT fk_sv_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_sv_viewer FOREIGN KEY (viewer_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Stories can be reported like posts and comments.
ALTER TABLE moderation_reports
  MODIFY COLUMN target_type ENUM('TALENT_POST', 'COMMENT', 'DM_MESSAGE', 'LIVE_STREAM', 'PROFILE', 'STORY') NOT NULL;

CREATE TABLE IF NOT EXISTS rate_limits (
  bucket VARCHAR(64) NOT NULL,
  subject VARCHAR(80) NOT NULL,
  window_start DATETIME NOT NULL,
  hits INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (bucket, subject, window_start),
  INDEX idx_rl_window (window_start)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Phone sign-in looks users up by phone.
ALTER TABLE users ADD INDEX idx_users_phone (phone);

-- User blocks: a blocked user's videos, stories, comments and messages are
-- hidden from the blocker (and vice versa). Store requirement for UGC apps.
CREATE TABLE IF NOT EXISTS user_blocks (
  blocker_user_id INT UNSIGNED NOT NULL,
  blocked_user_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (blocker_user_id, blocked_user_id),
  INDEX idx_block_blocked (blocked_user_id),
  CONSTRAINT fk_block_blocker FOREIGN KEY (blocker_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_block_blocked FOREIGN KEY (blocked_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 18+ gate and consent records (includes/consent.php): latest state on users,
-- one user_consents row per accepted document and version.
ALTER TABLE users
  ADD COLUMN birth_date DATE NULL,
  ADD COLUMN age_confirmed_at DATETIME NULL,
  ADD COLUMN terms_version VARCHAR(16) NULL,
  ADD COLUMN terms_accepted_at DATETIME NULL;

CREATE TABLE IF NOT EXISTS user_consents (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  doc_slug VARCHAR(40) NOT NULL,
  version VARCHAR(16) NOT NULL,
  accepted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  ip VARCHAR(45) NULL,
  -- Checkout consents (on-bilgilendirme, mesafeli-sozlesme) point at the escrow
  -- job they were given for; NULL for the sign-in documents.
  service_request_id INT UNSIGNED NULL,
  INDEX idx_consent_user_doc (user_id, doc_slug, accepted_at),
  INDEX idx_consent_request (service_request_id),
  CONSTRAINT fk_consent_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_consent_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Job reviews (includes/reviews.php, api/reviews.php): one review per released
-- job by its customer, one reply by the pro; visible rows feed rating_avg/count.
CREATE TABLE IF NOT EXISTS job_reviews (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  service_request_id INT UNSIGNED NOT NULL UNIQUE,
  reviewer_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  stars TINYINT UNSIGNED NOT NULL,
  comment VARCHAR(1000) NULL,
  reply VARCHAR(1000) NULL,
  replied_at DATETIME NULL,
  moderation_state ENUM('VISIBLE', 'HIDDEN', 'DELETED') NOT NULL DEFAULT 'VISIBLE',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  edited_at DATETIME NULL,
  INDEX idx_review_pro (pro_user_id, moderation_state, created_at),
  INDEX idx_review_reviewer (reviewer_user_id),
  CONSTRAINT chk_review_stars CHECK (stars BETWEEN 1 AND 5),
  CONSTRAINT fk_review_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE CASCADE,
  CONSTRAINT fk_review_reviewer FOREIGN KEY (reviewer_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_review_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE pro_social_profiles
  ADD COLUMN rating_avg DECIMAL(3,2) NOT NULL DEFAULT 0,
  ADD COLUMN rating_count INT UNSIGNED NOT NULL DEFAULT 0;

-- Reviews can be reported like posts and comments (owner = reviewer).
ALTER TABLE moderation_reports
  MODIFY COLUMN target_type ENUM('TALENT_POST', 'COMMENT', 'DM_MESSAGE', 'LIVE_STREAM', 'PROFILE', 'STORY', 'JOB_REVIEW') NOT NULL;

-- Dispute center (includes/escrow-jobs.php, api/escrow_jobs.php): reason +
-- description when the customer disputes, one pro reply; the admin decision in
-- escrow_dispute_decisions closes the case (RESOLVED_*). Evidence photos are
-- uploaded_documents DAMAGE_REPORT rows on the same service_request_id.
CREATE TABLE IF NOT EXISTS dispute_cases (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  service_request_id INT UNSIGNED NOT NULL UNIQUE,
  opened_by_user_id INT UNSIGNED NOT NULL,
  reason_code ENUM('NOT_STARTED', 'INCOMPLETE', 'POOR_QUALITY', 'DAMAGE', 'OVERCHARGE', 'OTHER') NOT NULL,
  description VARCHAR(2000) NOT NULL,
  status ENUM('OPEN', 'PRO_REPLIED', 'RESOLVED_CUSTOMER', 'RESOLVED_PRO', 'RESOLVED_SPLIT') NOT NULL DEFAULT 'OPEN',
  pro_reply VARCHAR(2000) NULL,
  replied_at DATETIME NULL,
  resolved_at DATETIME NULL,
  decision_note VARCHAR(500) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_dispute_case_status (status, created_at),
  CONSTRAINT fk_dispute_case_request FOREIGN KEY (service_request_id) REFERENCES service_requests(id) ON DELETE CASCADE,
  CONSTRAINT fk_dispute_case_opener FOREIGN KEY (opened_by_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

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

-- Pro payout profile (includes/payout.php, api/pro_payout_profile.php): the
-- legal name (unvan / ad soyad), a SHA-256 of the TCKN or VKN and the IBAN
-- encrypted with AES-256-GCM under USTANOMI_PAYOUT_KEY (12-byte nonce +
-- 16-byte tag + ciphertext). Only iban_masked / iban_last4 are ever returned.
-- A pro may bid (api/pro_offers.php) only with a READY or ACTIVE row.
--
-- Relation to old sub_merchants: that legacy table (plaintext iban) was
-- dropped in 2027_01_18_drop_sub_merchants.sql (replaced by pro_payout_profiles).
-- pro_offers.sub_merchant_id now comes from pro_payout_profiles.sub_merchant_key
-- once a payment provider onboarded the pro (provider IYZICO/PAYTR, Package 3);
-- while provider is NONE the old 'IYZ-SM-<user id>' placeholder is kept.
CREATE TABLE IF NOT EXISTS pro_payout_profiles (
  user_id INT UNSIGNED PRIMARY KEY,
  legal_name VARCHAR(150) NOT NULL,
  tax_id_hash CHAR(64) NOT NULL,
  iban_encrypted VARBINARY(255) NOT NULL,
  iban_masked VARCHAR(34) NOT NULL,
  iban_last4 CHAR(4) NOT NULL,
  provider ENUM('NONE', 'IYZICO', 'PAYTR') NOT NULL DEFAULT 'NONE',
  sub_merchant_key VARCHAR(64) NULL,
  status ENUM('DRAFT', 'READY', 'PROVIDER_PENDING', 'ACTIVE', 'REJECTED') NOT NULL DEFAULT 'READY',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_payout_tax_hash (tax_id_hash),
  CONSTRAINT fk_payout_profile_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- No legacy provider approval or transfer method is inferred.
ALTER TABLE pro_payout_profiles
  ADD COLUMN provider_acceptance_ref VARCHAR(120) NULL,
  ADD COLUMN provider_accepted_at DATETIME NULL,
  ADD COLUMN transfer_method ENUM('BANK_FILE') NULL;
ALTER TABLE service_requests ADD COLUMN payout_binding CHAR(64) NULL;

-- Direct hire bridge ("Teklif al" on a video or a pro profile, includes/leads.php
-- lead_target_*): a lead may be addressed to one pro (target_pro_user_id); only
-- that pro and the owner see it in the open-leads list. source_talent_post_id
-- remembers the video that started the request. NEW_LEAD is the notification
-- that tells the pro (link /requests/:leadId/offer).
ALTER TABLE leads
  ADD COLUMN target_pro_user_id INT UNSIGNED NULL,
  ADD COLUMN source_talent_post_id INT UNSIGNED NULL,
  ADD INDEX idx_leads_target_pro (target_pro_user_id, state),
  ADD CONSTRAINT fk_lead_target_pro FOREIGN KEY (target_pro_user_id) REFERENCES users(id) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT fk_lead_source_post FOREIGN KEY (source_talent_post_id) REFERENCES talent_posts(id) ON DELETE SET NULL ON UPDATE CASCADE;

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD'
  ) NOT NULL;

-- Sign in with Apple / Google: one row per provider account (provider_subject
-- is Apple's / Google's stable "sub"). A user created this way has no phone
-- (users.phone = '') and a placeholder or relay e-mail; api/apple_login.php
-- finds the user through this table, never through the e-mail.

CREATE TABLE IF NOT EXISTS user_identities (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  provider ENUM('APPLE', 'GOOGLE') NOT NULL,
  provider_subject VARCHAR(255) NOT NULL,
  email VARCHAR(190) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_login_at DATETIME NULL,
  UNIQUE KEY uq_identity_provider_subject (provider, provider_subject),
  INDEX idx_identity_user (user_id),
  CONSTRAINT fk_identity_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Profile bio (TikTok/Instagram style line under the name), any role.
-- Set through api/me.php action=update_profile; cleared on account deletion.

ALTER TABLE users
  ADD COLUMN bio VARCHAR(300) NULL AFTER full_name;

-- Profile photo: the stored file name under uploads/avatars/ (random hex .jpg,
-- re-encoded by includes/avatar.php so no EXIF/GPS survives). NULL = none.

ALTER TABLE users
  ADD COLUMN avatar_path VARCHAR(64) NULL AFTER bio;
-- Notification preferences: comma list of muted notif_type values (only the
-- social ones in USTANOMI_NOTIF_MUTABLE; offers, jobs and SYSTEM always arrive).

ALTER TABLE users
  ADD COLUMN notif_muted VARCHAR(120) NULL AFTER avatar_path;
-- Video views: one counted view per viewer per post per UTC day.
-- viewer_key = sha256('u:<user id>') for signed-in viewers,
-- sha256('s:<session id>') for guests; the raw session id is never stored.
-- viewer_user_id keeps the watch history of signed-in users; it is removed
-- with the account (ON DELETE CASCADE) while views_count stays as a total.

CREATE TABLE IF NOT EXISTS talent_post_views (
  talent_post_id INT UNSIGNED NOT NULL,
  viewer_key CHAR(64) NOT NULL,
  view_date DATE NOT NULL,
  viewer_user_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (talent_post_id, viewer_key, view_date),
  INDEX idx_views_user (viewer_user_id, created_at),
  CONSTRAINT fk_views_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE,
  CONSTRAINT fk_views_user FOREIGN KEY (viewer_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN views_count INT UNSIGNED NOT NULL DEFAULT 0 AFTER likes_count;
-- Comment replies (one level, TikTok/Instagram style), likes and one pinned
-- comment per post. Like and reply counts are counted on read, so deletions
-- and account removal never leave a stale counter.

ALTER TABLE talent_comments
  ADD COLUMN parent_comment_id BIGINT UNSIGNED NULL AFTER user_id,
  ADD COLUMN pinned_at DATETIME NULL AFTER moderation_state,
  ADD INDEX idx_comment_parent (parent_comment_id, moderation_state, id),
  ADD CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id) REFERENCES talent_comments(id) ON DELETE CASCADE;

CREATE TABLE IF NOT EXISTS talent_comment_likes (
  user_id INT UNSIGNED NOT NULL,
  comment_id BIGINT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, comment_id),
  INDEX idx_comment_likes_comment (comment_id),
  CONSTRAINT fk_clike_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_clike_comment FOREIGN KEY (comment_id) REFERENCES talent_comments(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Hashtags of a post's description (normalized: Turkish-aware lowercase,
-- letters/digits/_ only), rewritten whenever the description changes.
-- MENTION: a pro was @mentioned in a post or comment (mutable in prefs).

CREATE TABLE IF NOT EXISTS talent_post_hashtags (
  talent_post_id INT UNSIGNED NOT NULL,
  tag VARCHAR(50) NOT NULL,
  PRIMARY KEY (talent_post_id, tag),
  INDEX idx_hashtag_tag (tag, talent_post_id),
  CONSTRAINT fk_hashtag_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD', 'MENTION'
  ) NOT NULL;
-- Photo posts: a talent_post with media_type PHOTO has 1-10 photos (in
-- order) instead of a video. Photos are re-encoded JPEGs (no EXIF / GPS);
-- the first one is also the post's poster, so every grid keeps working.

ALTER TABLE talent_posts
  ADD COLUMN media_type ENUM('VIDEO', 'PHOTO') NOT NULL DEFAULT 'VIDEO' AFTER cluster_code;

CREATE TABLE IF NOT EXISTS talent_post_photos (
  talent_post_id INT UNSIGNED NOT NULL,
  position TINYINT UNSIGNED NOT NULL,
  filename VARCHAR(80) NOT NULL,
  width SMALLINT UNSIGNED NOT NULL,
  height SMALLINT UNSIGNED NOT NULL,
  PRIMARY KEY (talent_post_id, position),
  CONSTRAINT fk_photo_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Direct messages: reply to a message, one emoji reaction per person per
-- message, and photo messages. A photo is uploaded first (dm_media_uploads,
-- owned by the uploader, single use) and then sent as a PHOTO message.

ALTER TABLE dm_messages
  MODIFY COLUMN message_type ENUM('TEXT', 'PROFORMA_ESCROW_CARD', 'LOCATION_PIN', 'PHOTO') NOT NULL DEFAULT 'TEXT',
  ADD COLUMN reply_to_message_id BIGINT UNSIGNED NULL AFTER message_body,
  ADD COLUMN media_filename VARCHAR(80) NULL AFTER reply_to_message_id;

CREATE TABLE IF NOT EXISTS dm_message_reactions (
  message_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  emoji VARCHAR(16) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (message_id, user_id),
  CONSTRAINT fk_dmreact_message FOREIGN KEY (message_id) REFERENCES dm_messages(id) ON DELETE CASCADE,
  CONSTRAINT fk_dmreact_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS dm_media_uploads (
  filename VARCHAR(80) NOT NULL PRIMARY KEY,
  uploader_user_id INT UNSIGNED NOT NULL,
  message_id BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_dm_media_uploader (uploader_user_id, created_at),
  CONSTRAINT fk_dmmedia_user FOREIGN KEY (uploader_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Message requests: a thread can sit in the recipient's "İstekler" box until
-- they accept it (or reply). DECLINED hides it until a newer message than
-- message_id arrives (the sender may write again, as on other platforms).

CREATE TABLE IF NOT EXISTS dm_thread_states (
  user_id INT UNSIGNED NOT NULL,
  thread_code VARCHAR(48) NOT NULL,
  state ENUM('ACCEPTED', 'DECLINED') NOT NULL,
  message_id BIGINT UNSIGNED NOT NULL DEFAULT 0,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, thread_code),
  CONSTRAINT fk_dmstate_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Story stickers: one per story (TEXT, POLL or QUESTION), validated and
-- normalized by includes/stories.php normalize_story_sticker before storing.
-- Poll: one vote per viewer. Question: answers only the story owner reads.

ALTER TABLE pro_stories
  ADD COLUMN sticker_json VARCHAR(600) NULL AFTER caption;

CREATE TABLE IF NOT EXISTS story_poll_votes (
  story_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  option_index TINYINT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (story_id, user_id),
  CONSTRAINT fk_spv_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_spv_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS story_question_answers (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  story_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  body VARCHAR(200) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_sqa_story (story_id, id),
  CONSTRAINT fk_sqa_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_sqa_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Close friends: a story can go to the owner's close-friends list only.
-- story_audience snapshots the list when the story is posted; a viewer must
-- be in that snapshot AND still on the owner's list (added later: no access
-- to older stories; removed: access ends at once). Existing stories stay
-- PUBLIC. client_request_id makes a retried publish return the same story.

CREATE TABLE IF NOT EXISTS close_friends (
  owner_user_id INT UNSIGNED NOT NULL,
  friend_user_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (owner_user_id, friend_user_id),
  INDEX idx_close_friend (friend_user_id),
  CONSTRAINT fk_cf_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_cf_friend FOREIGN KEY (friend_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE pro_stories
  ADD COLUMN audience ENUM('PUBLIC', 'CLOSE_FRIENDS') NOT NULL DEFAULT 'PUBLIC' AFTER caption,
  ADD COLUMN client_request_id VARCHAR(64) NULL AFTER audience,
  ADD UNIQUE KEY uq_story_client_request (pro_user_id, client_request_id);

CREATE TABLE IF NOT EXISTS story_audience (
  story_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  PRIMARY KEY (story_id, user_id),
  INDEX idx_story_audience_user (user_id),
  CONSTRAINT fk_sa_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE,
  CONSTRAINT fk_sa_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Story highlights: named collections on a profile that keep stories past
-- their 24 hours. Items only link to pro_stories; removing an item or a
-- highlight never touches the story, and a deleted (moderation_state <>
-- VISIBLE) story is no longer served through any highlight. Who may see an
-- item is the same rule as the story itself (close friends, blocks).

CREATE TABLE IF NOT EXISTS story_highlights (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  owner_user_id INT UNSIGNED NOT NULL,
  title VARCHAR(40) NOT NULL,
  cover_story_id BIGINT UNSIGNED NULL,
  client_request_id VARCHAR(64) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_highlight_owner (owner_user_id, id),
  UNIQUE KEY uq_highlight_request (owner_user_id, client_request_id),
  CONSTRAINT fk_hl_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_hl_cover FOREIGN KEY (cover_story_id) REFERENCES pro_stories(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS story_highlight_items (
  highlight_id BIGINT UNSIGNED NOT NULL,
  story_id BIGINT UNSIGNED NOT NULL,
  added_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (highlight_id, story_id),
  INDEX idx_hl_item_story (story_id),
  CONSTRAINT fk_hli_highlight FOREIGN KEY (highlight_id) REFERENCES story_highlights(id) ON DELETE CASCADE,
  CONSTRAINT fk_hli_story FOREIGN KEY (story_id) REFERENCES pro_stories(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 2026_12_13_business_profiles.sql
CREATE TABLE IF NOT EXISTS business_profiles (
  user_id INT UNSIGNED NOT NULL PRIMARY KEY,
  legal_name VARCHAR(200) NOT NULL,
  brand_mark VARCHAR(80) NOT NULL,
  brand_mark_approved TINYINT(1) NOT NULL DEFAULT 0,
  categories_json JSON NOT NULL,
  service_area VARCHAR(120) NOT NULL DEFAULT 'Türkiye geneli',
  website_url VARCHAR(255) NULL,
  review_status ENUM('PENDING','NEEDS_INFO','VERIFIED','REJECTED','DISABLED') NOT NULL DEFAULT 'PENDING',
  review_note VARCHAR(500) NULL,
  reviewed_at DATETIME NULL,
  reviewed_by_admin_id INT UNSIGNED NULL,
  verified_at DATETIME NULL,
  verified_by_admin_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  version INT UNSIGNED NOT NULL DEFAULT 1,
  INDEX idx_business_review (review_status, updated_at),
  CONSTRAINT fk_business_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- Gifts on showcase posts (includes/post_gifts.php): level by likes / jobs,
-- INSERT-only ledger, 85/15 split like live gifts.
-- ============================================================================

CREATE TABLE IF NOT EXISTS post_gift_transactions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  receipt_code VARCHAR(64) NOT NULL UNIQUE,
  talent_post_id INT UNSIGNED NOT NULL,
  sender_user_id INT UNSIGNED NOT NULL,
  pro_user_id INT UNSIGNED NOT NULL,
  cluster_code VARCHAR(40) NOT NULL,
  gift_code VARCHAR(40) NOT NULL,
  gift_tier ENUM('STANDARD', 'PRO', 'LEGEND') NOT NULL DEFAULT 'STANDARD',
  post_level ENUM('BRONZE', 'SILVER', 'GOLD') NOT NULL,
  quantity SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  total_coins INT UNSIGNED NOT NULL,
  gross_amount_kurus BIGINT UNSIGNED NOT NULL,
  creator_net_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  supporter_note VARCHAR(240) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_post_gift_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_post_gift_sender FOREIGN KEY (sender_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_post_gift_pro FOREIGN KEY (pro_user_id) REFERENCES users(id) ON DELETE RESTRICT ON UPDATE CASCADE,
  INDEX idx_post_gift_pro_created (pro_user_id, created_at),
  INDEX idx_post_gift_post (talent_post_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS crash_reports (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  fingerprint CHAR(64) NOT NULL,
  kind VARCHAR(16) NOT NULL,
  message VARCHAR(500) NOT NULL,
  stack TEXT NULL,
  app_version VARCHAR(40) NOT NULL,
  platform VARCHAR(16) NOT NULL,
  os_version VARCHAR(60) NOT NULL DEFAULT '',
  occurrences INT UNSIGNED NOT NULL DEFAULT 1,
  last_user_id INT UNSIGNED NULL,
  first_seen_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_seen_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_crash_fp_version (fingerprint, app_version),
  INDEX idx_crash_last_seen (last_seen_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS auth_sessions (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  token_hash CHAR(64) NOT NULL,
  device_label VARCHAR(80) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_used_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  revoked_at DATETIME NULL,
  revoked_reason VARCHAR(16) NULL,
  UNIQUE KEY uq_auth_session_token (token_hash),
  INDEX idx_auth_session_user (user_id),
  CONSTRAINT fk_auth_session_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS dm_thread_mutes (
  user_id INT UNSIGNED NOT NULL,
  thread_code VARCHAR(48) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, thread_code),
  CONSTRAINT fk_dmmute_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE user_notifications
  MODIFY COLUMN notif_type ENUM(
    'NEW_MESSAGE', 'NEW_COMMENT', 'NEW_FOLLOWER', 'NEW_OFFER', 'OFFER_ACCEPTED', 'OFFER_REJECTED', 'JOB_STATUS', 'SYSTEM', 'NEW_LEAD', 'MENTION', 'NEW_LIKE'
  ) NOT NULL;

ALTER TABLE user_notifications
  ADD COLUMN sms_state ENUM('NONE', 'PENDING', 'SENT', 'SKIPPED', 'FAILED') NOT NULL DEFAULT 'NONE',
  ADD COLUMN sms_at DATETIME NULL,
  ADD INDEX idx_notif_sms (sms_state, created_at);
ALTER TABLE users
  ADD COLUMN sms_fallback TINYINT(1) NOT NULL DEFAULT 1;

-- Push delivery queue (includes/push.php, scripts/push-worker.php).
-- notify_user() adds a row in the same transaction as the in-app
-- notification, only when the user has a registered device. The worker
-- sends it through FCM HTTP v1 and never blocks the request that caused it.
-- Text is read from user_notifications at send time, so a notification
-- removed with its account is never pushed.

CREATE TABLE IF NOT EXISTS push_outbox (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  notification_id BIGINT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  status ENUM('PENDING', 'SENT', 'DEAD') NOT NULL DEFAULT 'PENDING',
  attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  next_attempt_at DATETIME NOT NULL,
  last_error VARCHAR(255) NULL,
  created_at DATETIME NOT NULL,
  sent_at DATETIME NULL,
  INDEX idx_push_due (status, next_attempt_at, id),
  INDEX idx_push_created (created_at),
  CONSTRAINT fk_push_notif FOREIGN KEY (notification_id) REFERENCES user_notifications(id) ON DELETE CASCADE,
  CONSTRAINT fk_push_outbox_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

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

-- Abandoned 3DS payments (includes/payments/paytr_callback.php,
-- scripts/expire-pending-payments.php). PayTR sends no callback when the
-- customer leaves the payment page, so a job could wait at PENDING_PAYMENT
-- forever with its lead locked. After a grace period the row becomes EXPIRED,
-- the job PAYMENT_FAILED and the lead reopens. A success callback that still
-- arrives later means money was taken for a closed order: the row becomes
-- LATE_PAID and waits in the admin panel to be refunded.

ALTER TABLE escrow_transactions
  MODIFY status ENUM('PENDING', 'HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER', 'FAILED', 'EXPIRED', 'LATE_PAID') NOT NULL DEFAULT 'HELD',
  ADD COLUMN late_paid_amount_cents BIGINT UNSIGNED NULL,
  ADD COLUMN late_paid_at DATETIME NULL,
  ADD INDEX idx_escrow_status_created (status, created_at);

-- Existing transactions have no verified breakdown. Never infer one from the price.
ALTER TABLE escrow_transactions
  MODIFY status ENUM('PENDING', 'HELD', 'RELEASED_TO_MASTER', 'REFUNDED_TO_CUSTOMER', 'FAILED', 'EXPIRED', 'LATE_PAID', 'AMOUNT_REVIEW') NOT NULL DEFAULT 'HELD',
  ADD COLUMN collected_kurus BIGINT UNSIGNED NULL,
  ADD COLUMN installment_fee_kurus BIGINT UNSIGNED NULL,
  ADD COLUMN installment_count TINYINT UNSIGNED NULL,
  ADD COLUMN amount_source VARCHAR(40) NULL,
  ADD COLUMN amount_checked_at DATETIME NULL,
  ADD INDEX idx_escrow_checked (provider, amount_checked_at);

-- "Senin için" quality score (includes/feed-rank.php). Filled by
-- scripts/feed-rank.php or lazily by the feed request; 0 until then, so the
-- feed falls back to the old trending order for unscored rows.
ALTER TABLE talent_posts
  ADD COLUMN rank_score DOUBLE NOT NULL DEFAULT 0,
  ADD COLUMN rank_updated_at DATETIME NULL,
  ADD INDEX idx_talent_rank (rank_score DESC, id DESC),
  ADD INDEX idx_talent_rank_updated (rank_updated_at);

-- Per-viewer interests for the personal part of the "Senin için" order
-- (includes/feed-affinity.php). Derived data: rebuilt from the viewer's own
-- actions, removed with the account.
CREATE TABLE IF NOT EXISTS user_cluster_affinity (
  user_id INT UNSIGNED NOT NULL,
  cluster_code VARCHAR(40) NOT NULL,
  score DOUBLE NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, cluster_code),
  CONSTRAINT fk_affinity_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS user_feed_profiles (
  user_id INT UNSIGNED NOT NULL PRIMARY KEY,
  home_city VARCHAR(80) NULL,
  computed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_feed_profile_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Viewer controls for the personal "Senin için" order:
--  * users.feed_personal: 0 = the viewer switched personalisation off; the
--    feed then uses the quality order only and no interests are kept.
--  * post_not_interested: "İlgilenmiyorum" on a post. The post is no longer
--    shown to that viewer and counts against its cluster.
ALTER TABLE users
  ADD COLUMN feed_personal TINYINT(1) NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS post_not_interested (
  user_id INT UNSIGNED NOT NULL,
  talent_post_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, talent_post_id),
  CONSTRAINT fk_notint_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_notint_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Watch time (includes/feed-watch.php): the longest watch per viewer per
-- post per day, and the totals on the post for the quality score.
CREATE TABLE IF NOT EXISTS talent_post_watches (
  talent_post_id INT UNSIGNED NOT NULL,
  viewer_key CHAR(64) NOT NULL,
  watch_date DATE NOT NULL,
  viewer_user_id INT UNSIGNED NULL,
  watched_ms INT UNSIGNED NOT NULL DEFAULT 0,
  completed TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (talent_post_id, viewer_key, watch_date),
  INDEX idx_watch_user (viewer_user_id, created_at),
  INDEX idx_watch_date (watch_date),
  CONSTRAINT fk_watch_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE,
  CONSTRAINT fk_watch_user FOREIGN KEY (viewer_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN watch_count INT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN watch_ms_total BIGINT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN completions_count INT UNSIGNED NOT NULL DEFAULT 0;

-- Daily counters for things no table records on its own (includes/feed-stats.php).
-- First use: profile_views, counted when a pro profile is opened by someone else.
CREATE TABLE IF NOT EXISTS feed_daily_counters (
  stat_date DATE NOT NULL,
  metric VARCHAR(40) NOT NULL,
  count INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (stat_date, metric)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- HLS renditions of showcase videos (includes/video-hls.php).
-- NONE: not queued (photo posts, videos uploaded before HLS). PENDING: waits
-- for scripts/transcode-hls.php. READY: uploads/hls/<hls_dir>/master.m3u8.
-- FAILED: gave up after three attempts; the MP4 keeps playing.
ALTER TABLE talent_posts
  ADD COLUMN hls_state ENUM('NONE', 'PENDING', 'READY', 'FAILED') NOT NULL DEFAULT 'NONE',
  ADD COLUMN hls_dir CHAR(32) NULL,
  ADD COLUMN hls_attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN hls_updated_at DATETIME NULL,
  ADD INDEX idx_talent_hls (hls_state, hls_updated_at, id);

-- Every account has a handle and a city, not only pros (includes/social.php
-- user_handle_*). pro_social_profiles.handle/city stay and are kept equal for
-- pros; a customer gets a handle the first time one is needed.
ALTER TABLE users
  ADD COLUMN handle VARCHAR(64) NULL,
  ADD COLUMN city VARCHAR(80) NULL,
  ADD UNIQUE KEY uq_users_handle (handle);

UPDATE users u
  JOIN pro_social_profiles sp ON sp.user_id = u.id
  SET u.handle = sp.handle, u.city = sp.city;

-- Posts, stories and follows belong to any account, not only pros: the
-- column names say so. RENAME COLUMN is a metadata change (no table copy) and
-- carries the indexes and foreign keys along; index and constraint names stay.
-- Code and this migration must go live together: code from before it reads
-- pro_user_id on these three tables and fails after it.
-- Other tables keep pro_user_id (pro_offers, job_reviews,
-- post_gift_transactions, checkout_agreements, direct_hire_requests): there
-- it really is a pro.
ALTER TABLE talent_posts RENAME COLUMN pro_user_id TO author_user_id;
ALTER TABLE pro_stories RENAME COLUMN pro_user_id TO author_user_id;
ALTER TABLE pro_follows RENAME COLUMN pro_user_id TO target_user_id;

-- 2027_01_04_feed_repost_studio_filters.sql
CREATE TABLE IF NOT EXISTS talent_reposts (
  user_id INT UNSIGNED NOT NULL,
  talent_post_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, talent_post_id),
  INDEX idx_repost_post (talent_post_id, created_at),
  CONSTRAINT fk_repost_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_repost_post FOREIGN KEY (talent_post_id) REFERENCES talent_posts(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE talent_posts
  ADD COLUMN reposts_count INT UNSIGNED NOT NULL DEFAULT 0,
  ADD COLUMN studio_json JSON NULL,
  ADD COLUMN sound_id VARCHAR(64) NULL,
  ADD COLUMN part_type ENUM('ANY', 'ORIGINAL', 'EQUIVALENT') NOT NULL DEFAULT 'ANY',
  ADD COLUMN currency_code ENUM('TRY', 'USD', 'EUR') NOT NULL DEFAULT 'TRY';

ALTER TABLE pro_social_profiles
  ADD COLUMN myk_certified TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN e_invoice TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN installment_12 TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN escrow_eligible TINYINT(1) NOT NULL DEFAULT 1;

-- X06. pro_net_kurus remains the share before deductions. No inferred tax status.
ALTER TABLE payout_batches ADD COLUMN bank_net_kurus BIGINT UNSIGNED NULL;

CREATE TABLE payout_settlements (
  tx_id BIGINT UNSIGNED PRIMARY KEY,
  master_id INT UNSIGNED NOT NULL,
  tax_status ENUM('WITHHOLD','EXEMPT') NOT NULL,
  tax_evidence VARCHAR(96) NOT NULL,
  accountant_ref VARCHAR(96) NOT NULL,
  exemption_reason VARCHAR(255) NULL,
  service_invoice VARCHAR(96) NOT NULL,
  commission_invoice VARCHAR(96) NOT NULL,
  provider_statement VARCHAR(96) NOT NULL,
  refund_kurus BIGINT UNSIGNED NOT NULL,
  gross_kurus BIGINT UNSIGNED NOT NULL,
  vat_kurus BIGINT UNSIGNED NOT NULL,
  base_kurus BIGINT UNSIGNED NOT NULL,
  platform_fee_kurus BIGINT UNSIGNED NOT NULL,
  provider_fee_kurus BIGINT UNSIGNED NOT NULL,
  rate_bps SMALLINT UNSIGNED NOT NULL,
  withheld_kurus BIGINT UNSIGNED NOT NULL,
  bank_net_kurus BIGINT UNSIGNED NOT NULL,
  rule_version VARCHAR(32) NOT NULL,
  recorded_by INT UNSIGNED NOT NULL,
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  idempotency_key VARCHAR(96) NOT NULL UNIQUE,
  FOREIGN KEY (tx_id) REFERENCES escrow_transactions(id) ON DELETE RESTRICT,
  FOREIGN KEY (recorded_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  CHECK (gross_kurus = base_kurus + vat_kurus),
  CHECK (gross_kurus = platform_fee_kurus + provider_fee_kurus + withheld_kurus + bank_net_kurus)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE payment_chargebacks (
  tx_id BIGINT UNSIGNED PRIMARY KEY,
  case_ref VARCHAR(96) CHARACTER SET ascii COLLATE ascii_bin NOT NULL UNIQUE,
  claimed_kurus BIGINT UNSIGNED NOT NULL,
  owner_id INT UNSIGNED NOT NULL,
  batch_id BIGINT UNSIGNED NOT NULL,
  bank_reference VARCHAR(64) NOT NULL,
  bank_net_kurus BIGINT UNSIGNED NOT NULL,
  prior_refund_kurus BIGINT UNSIGNED NOT NULL,
  prior_refund_ref VARCHAR(120) NULL,
  opened_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  open_key VARCHAR(96) NOT NULL UNIQUE,
  status ENUM('OPEN','REJECTED','DEBITED') NOT NULL DEFAULT 'OPEN',
  debited_kurus BIGINT UNSIGNED NULL,
  result_ref VARCHAR(96) NULL,
  closed_at DATETIME NULL,
  close_key VARCHAR(96) NULL UNIQUE,
  FOREIGN KEY (tx_id) REFERENCES escrow_transactions(id) ON DELETE RESTRICT,
  FOREIGN KEY (owner_id) REFERENCES admin_users(id) ON DELETE RESTRICT,
  FOREIGN KEY (batch_id) REFERENCES payout_batches(id) ON DELETE RESTRICT,
  CHECK (claimed_kurus > 0 AND (debited_kurus IS NULL OR debited_kurus <= claimed_kurus))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS service_support_cases (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  job_id INT UNSIGNED NOT NULL,
  reporter_id INT UNSIGNED NOT NULL,
  kind ENUM('DAMAGE','INJURY','REWORK') NOT NULL,
  previous_id INT UNSIGNED NOT NULL DEFAULT 0,
  opened_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  resolved_by INT UNSIGNED NULL,
  resolved_at DATETIME NULL,
  outcome VARCHAR(40) NULL,
  UNIQUE KEY uq_support_attempt (job_id, reporter_id, kind, previous_id),
  KEY ix_support_pending (resolved_at, kind, id),
  FOREIGN KEY (job_id) REFERENCES service_requests(id) ON DELETE RESTRICT,
  FOREIGN KEY (reporter_id) REFERENCES users(id) ON DELETE RESTRICT,
  FOREIGN KEY (resolved_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  CHECK ((outcome IS NULL AND resolved_at IS NULL AND resolved_by IS NULL)
    OR (outcome IS NOT NULL AND resolved_at IS NOT NULL AND resolved_by IS NOT NULL))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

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

-- N03. Multiple phone-less identities are valid. Never share a non-empty phone.
ALTER TABLE users
  ADD COLUMN phone_otp_verified TINYINT(1) NOT NULL DEFAULT 0,
  ADD COLUMN phone_identity VARCHAR(20) GENERATED ALWAYS AS (NULLIF(phone, '')) STORED,
  ADD UNIQUE KEY uq_users_phone_identity (phone_identity),
  ADD CONSTRAINT chk_users_phone_format CHECK (
    OCTET_LENGTH(phone) = 0 OR phone REGEXP '^del_[0-9]+$'
    OR (OCTET_LENGTH(phone) = 13 AND phone REGEXP '^[+]905[0-9]{9}$')
  );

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

-- D-1812 M-5: Indexes for api/post_media.php asset lookups.
ALTER TABLE talent_posts
  ADD INDEX idx_tp_hls_dir (hls_dir),
  ADD INDEX idx_tp_video_filename (video_filename),
  ADD INDEX idx_tp_poster_filename (poster_filename);

ALTER TABLE talent_post_photos
  ADD INDEX idx_tpp_filename_post (filename, talent_post_id);

-- N03-SAKLAMA S-1: Track version of TCKN / VKN hash (1 = legacy unsalted SHA-256, 2 = keyed HMAC-SHA256).
ALTER TABLE user_kyc_identities
  ADD COLUMN tckn_hash_v TINYINT UNSIGNED NOT NULL DEFAULT 1 AFTER tckn_sha256;

ALTER TABLE pro_payout_profiles
  ADD COLUMN tax_id_hash_v TINYINT UNSIGNED NOT NULL DEFAULT 1 AFTER tax_id_hash;

-- FP-PARA. Existing approvals and orders stay recoverable.
ALTER TABLE admin_dual_approvals
  MODIFY action_type ENUM('ESCROW_RELEASE','ESCROW_REFUND','DISPUTE_DECISION','AMOUNT_ACCEPT','AMOUNT_REFUND') NOT NULL,
  ADD COLUMN refund_request_ref VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL UNIQUE,
  ADD COLUMN review_quote_kurus BIGINT UNSIGNED NULL;

ALTER TABLE escrow_transactions
  ADD COLUMN checkout_key VARCHAR(96) NULL UNIQUE,
  ADD COLUMN checkout_payload_hash CHAR(64) CHARACTER SET ascii NULL,
  ADD COLUMN payment_url TEXT NULL,
  ADD COLUMN payment_expires_at DATETIME NULL;

-- A bank may open a case before there is a batch, a settlement or a transfer.
ALTER TABLE payment_chargebacks
  MODIFY batch_id BIGINT UNSIGNED NULL,
  MODIFY bank_reference VARCHAR(64) NULL,
  MODIFY bank_net_kurus BIGINT UNSIGNED NULL;

-- FP-ADMIN. The generated component does not depend on the cascading FK.
-- Duplicate open requests must be reconciled before upgrade. Never pick one silently.
ALTER TABLE admin_dual_approvals
  ADD COLUMN open_slot TINYINT GENERATED ALWAYS AS
    (IF(status IN ('PENDING','EXECUTING'),1,NULL)) VIRTUAL,
  ADD UNIQUE KEY uq_dual_one_open (service_request_id,open_slot);

ALTER TABLE payout_batches
  ADD COLUMN first_download_by INT UNSIGNED NULL,
  ADD COLUMN first_download_at DATETIME NULL,
  ADD COLUMN last_download_by INT UNSIGNED NULL,
  ADD COLUMN download_count INT UNSIGNED NOT NULL DEFAULT 0;

-- Recover downloads already recorded in the append-only audit trail.
UPDATE payout_batches b JOIN (
    SELECT target_id, MIN(id) first_id, MAX(id) last_id, COUNT(*) n
    FROM admin_audit_log WHERE target_type='PAYOUT_BATCH' AND action='PAYOUT_BANK_FILE_EXPORTED'
    GROUP BY target_id
) d ON d.target_id=CAST(b.id AS CHAR CHARACTER SET utf8mb4) COLLATE utf8mb4_unicode_ci
JOIN admin_audit_log a ON a.id=d.first_id JOIN admin_audit_log z ON z.id=d.last_id
SET b.first_download_by=a.admin_user_id,b.first_download_at=a.created_at,
    b.last_download_by=z.admin_user_id,b.download_count=d.n;

-- Keep voided certificates, their original references and all accounting evidence.
ALTER TABLE payout_settlements
  ADD INDEX idx_settlement_tx (tx_id),
  ADD COLUMN approved_by INT UNSIGNED NULL,
  ADD COLUMN voided_by INT UNSIGNED NULL,
  ADD COLUMN voided_at DATETIME NULL,
  ADD COLUMN live_slot TINYINT GENERATED ALWAYS AS (IF(voided_at IS NULL,1,NULL)) VIRTUAL,
  ADD UNIQUE KEY uq_live_settlement (tx_id,live_slot),
  ADD CONSTRAINT chk_settlement_pair CHECK (approved_by IS NULL OR approved_by <> recorded_by);
ALTER TABLE payout_settlements DROP PRIMARY KEY,
  ADD COLUMN settlement_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY FIRST;

CREATE TABLE finance_reviews (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  kind ENUM('activate_profile','record_settlement','void_settlement','cancel_batch','fee_change') NOT NULL,
  target_id BIGINT UNSIGNED NOT NULL,
  proposal JSON NOT NULL,
  reason VARCHAR(500) NOT NULL,
  requested_by INT UNSIGNED NOT NULL,
  requested_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  request_key VARCHAR(96) NOT NULL UNIQUE,
  status ENUM('PENDING','APPROVED','REJECTED') NOT NULL DEFAULT 'PENDING',
  decided_by INT UNSIGNED NULL,
  decided_at DATETIME NULL,
  pending_slot TINYINT GENERATED ALWAYS AS (IF(status='PENDING',1,NULL)) VIRTUAL,
  UNIQUE KEY uq_pending_finance (kind,target_id,pending_slot),
  FOREIGN KEY (requested_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  FOREIGN KEY (decided_by) REFERENCES admin_users(id) ON DELETE RESTRICT,
  CHECK (decided_by IS NULL OR decided_by <> requested_by)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE admin_money_keys (
  request_key VARCHAR(96) PRIMARY KEY,
  payload_hash CHAR(64) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- One stable link even for old sandbox rows (FAKE-PAY- prefix).
ALTER TABLE ledger_transactions ADD COLUMN escrow_tx_id BIGINT UNSIGNED NULL UNIQUE;
UPDATE ledger_transactions l JOIN escrow_transactions t
 ON t.provider_reference=IF(t.provider='FAKE',CONCAT('FAKE-PAY-',l.transaction_id),l.transaction_id)
SET l.escrow_tx_id=t.id,
    l.escrow_status=CASE t.status WHEN 'REFUNDED_TO_CUSTOMER' THEN 'IADE_EDILDI'
      WHEN 'RELEASED_TO_MASTER' THEN 'USTAYA_AKTARILDI' ELSE l.escrow_status END;
