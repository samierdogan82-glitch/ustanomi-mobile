-- Business profile on top of a pro account (e.g. a manufacturer with its own
-- service team). Shown on the public pro profile ONLY once an admin verified
-- it (verified_at). No prices, stock or catalogue here: those live in the
-- business's own store; website_url is a plain link.

CREATE TABLE IF NOT EXISTS business_profiles (
  user_id INT UNSIGNED NOT NULL PRIMARY KEY,
  legal_name VARCHAR(200) NOT NULL,
  brand_mark VARCHAR(80) NOT NULL,
  categories_json JSON NOT NULL,
  service_area VARCHAR(120) NOT NULL DEFAULT 'Türkiye geneli',
  website_url VARCHAR(255) NULL,
  verified_at DATETIME NULL,
  verified_by_admin_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_business_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
