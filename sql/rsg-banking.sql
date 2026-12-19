CREATE TABLE IF NOT EXISTS rsg_banking_transactions (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    citizenid VARCHAR(12) NOT NULL,
    kind VARCHAR(10) NOT NULL,
    amount INT UNSIGNED NOT NULL,
    cash_after INT NOT NULL,
    bank_after INT NOT NULL,
    created INT UNSIGNED NOT NULL,
    KEY citizen_id (citizenid, id)
);
