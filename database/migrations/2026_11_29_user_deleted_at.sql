-- Account deletion (api/delete_account.php, includes/account-deletion.php):
-- the users row stays for the escrow / ledger retention, anonymised as
-- "Silinmiş Kullanıcı" with is_active = 0. deleted_at records when; the DM
-- API renders such a sender as "Silinmiş Kullanıcı" without a profile link.

ALTER TABLE users
  ADD COLUMN deleted_at DATETIME NULL AFTER deletion_requested_at;
