-- PaymentGateway::refund() result (docs/ROADMAP.md:728): the provider-side
-- refund id, written once an admin escrow approval or a dispute decision
-- actually refunds the customer. NULL for rows that were never refunded.
ALTER TABLE escrow_transactions
  ADD COLUMN refund_reference VARCHAR(120) NULL AFTER provider_reference;
