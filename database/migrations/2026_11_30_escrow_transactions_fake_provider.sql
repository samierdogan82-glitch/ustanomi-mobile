-- G2 (docs/s0-durum.md): FakeGateway is the only PaymentGateway implemented
-- today (includes/payments/fake_gateway.php) and checkout.php must record a
-- HELD escrow_transactions row for every FakeGateway checkout, but the
-- existing provider ENUM only allows 'PAYTR'/'IYZICO'. Adding 'FAKE' is
-- additive and backward compatible — existing PAYTR/IYZICO rows are
-- untouched.
--
-- NOT APPLIED TO ANY DATABASE YET. Must run BEFORE the code change that
-- inserts provider='FAKE' (api/checkout.php) — see docs/PAKET3_PLAN.md
-- Aşama G2 runbook. Deploying the code first would make every checkout
-- fail: an invalid ENUM value is rejected under strict SQL mode (the
-- server's sql_mode was not verified from this session — no DB access).
ALTER TABLE escrow_transactions
  MODIFY provider ENUM('PAYTR', 'IYZICO', 'FAKE') NOT NULL;
