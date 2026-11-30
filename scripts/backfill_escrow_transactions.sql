-- G2 backfill (docs/s0-durum.md, docs/PAKET3_PLAN.md Aşama G2): synthesizes
-- an escrow_transactions row for every service_request that reached a
-- "money was held" state before this fix existed, so admin refund works
-- for THOSE jobs too, not just new ones.
--
-- NOT RUN. Run the DRY-RUN query first; only proceed with the INSERT if its
-- row count and escrow_status values look right. Requires
-- 2026_11_30_escrow_transactions_fake_provider.sql to be applied first
-- (provider='FAKE' is not valid before that migration).
--
-- Known limitation: backfilled REFUNDED_TO_CUSTOMER rows have no real
-- refund_reference (NULL) — the actual refund (if any) predates this
-- script and its provider-side reference, if it ever existed, was never
-- recorded anywhere in this schema.

-- 1) DRY RUN — preview only, no writes.
SELECT
  sr.id AS service_request_id,
  sr.escrow_status,
  sr.agreed_amount_cents,
  CASE sr.escrow_status
    WHEN 'FUNDS_HELD_IN_POOL'         THEN 'HELD'
    WHEN 'WORK_IN_PROGRESS'           THEN 'HELD'
    WHEN 'DISPUTED'                   THEN 'HELD'
    WHEN 'CUSTOMER_APPROVED_RELEASED' THEN 'RELEASED_TO_MASTER'
    WHEN 'REFUNDED'                   THEN 'REFUNDED_TO_CUSTOMER'
  END AS target_status
FROM service_requests sr
LEFT JOIN escrow_transactions et ON et.service_request_id = sr.id
WHERE sr.escrow_status IN (
  'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED',
  'CUSTOMER_APPROVED_RELEASED', 'REFUNDED'
)
AND et.id IS NULL;

-- 2) ACTUAL BACKFILL — do not run until the dry-run above is reviewed and
--    the provider-enum migration is applied.
-- INSERT INTO escrow_transactions
--   (service_request_id, provider, provider_reference, amount_cents, status, webhook_verified, created_at)
-- SELECT
--   sr.id,
--   'FAKE',
--   CONCAT('BACKFILL-', sr.id),
--   sr.agreed_amount_cents,
--   CASE sr.escrow_status
--     WHEN 'FUNDS_HELD_IN_POOL'         THEN 'HELD'
--     WHEN 'WORK_IN_PROGRESS'           THEN 'HELD'
--     WHEN 'DISPUTED'                   THEN 'HELD'
--     WHEN 'CUSTOMER_APPROVED_RELEASED' THEN 'RELEASED_TO_MASTER'
--     WHEN 'REFUNDED'                   THEN 'REFUNDED_TO_CUSTOMER'
--   END,
--   0,
--   sr.created_at
-- FROM service_requests sr
-- LEFT JOIN escrow_transactions et ON et.service_request_id = sr.id
-- WHERE sr.escrow_status IN (
--   'FUNDS_HELD_IN_POOL', 'WORK_IN_PROGRESS', 'DISPUTED',
--   'CUSTOMER_APPROVED_RELEASED', 'REFUNDED'
-- )
-- AND et.id IS NULL;

-- 3) ROLLBACK — only removes rows this script created.
-- DELETE FROM escrow_transactions WHERE provider_reference LIKE 'BACKFILL-%';
