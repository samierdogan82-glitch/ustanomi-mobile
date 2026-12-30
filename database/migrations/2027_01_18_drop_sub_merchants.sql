-- N03-SAKLAMA S-2 (O6): Remove unused legacy sub_merchants table containing plaintext iban column (superseded by pro_payout_profiles).
DROP TABLE IF EXISTS sub_merchants;
