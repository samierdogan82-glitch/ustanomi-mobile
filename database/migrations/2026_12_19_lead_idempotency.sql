-- Leads: one retry key per create (api/leads.php clientRequestId) so a
-- retried request never opens a second lead and never notifies twice.
ALTER TABLE leads
  ADD COLUMN client_request_id VARCHAR(64) NULL AFTER version,
  ADD UNIQUE KEY uq_leads_client_request (owner_customer_id, client_request_id);
