CREATE TABLE IF NOT EXISTS rsg_banking_transactions (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    citizenid VARCHAR(12) NOT NULL,
    kind VARCHAR(10) NOT NULL,
    amount INT UNSIGNED NOT NULL,
    cash_after INT NOT NULL,
    bank_after INT NOT NULL,
    created INT UNSIGNED NOT NULL,
    label VARCHAR(40) NOT NULL DEFAULT '',
    detail VARCHAR(80) NOT NULL DEFAULT '',
    KEY citizen_id (citizenid, id)
);
CREATE TABLE IF NOT EXISTS rsg_banking_accounts (
    citizenid VARCHAR(12) NOT NULL PRIMARY KEY,
    number VARCHAR(10) NOT NULL,
    name VARCHAR(60) NOT NULL DEFAULT '',
    savings BIGINT NOT NULL DEFAULT 0,
    score INT NOT NULL DEFAULT 500,
    pin VARCHAR(64) NOT NULL DEFAULT '',
    card_serial VARCHAR(16) NOT NULL DEFAULT '',
    card_tier VARCHAR(12) NOT NULL DEFAULT '',
    card_design INT NOT NULL DEFAULT 1,
    created INT UNSIGNED NOT NULL DEFAULT 0,
    UNIQUE KEY number (number)
);
CREATE TABLE IF NOT EXISTS rsg_banking_pending (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    citizenid VARCHAR(12) NOT NULL,
    amount INT UNSIGNED NOT NULL,
    label VARCHAR(40) NOT NULL,
    detail VARCHAR(80) NOT NULL,
    created INT UNSIGNED NOT NULL,
    KEY citizenid (citizenid)
);
CREATE TABLE IF NOT EXISTS rsg_banking_loans (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    citizenid VARCHAR(12) NOT NULL,
    name VARCHAR(60) NOT NULL,
    bank VARCHAR(20) NOT NULL DEFAULT '',
    principal INT UNSIGNED NOT NULL,
    total INT UNSIGNED NOT NULL,
    paid INT UNSIGNED NOT NULL DEFAULT 0,
    instalment INT UNSIGNED NOT NULL,
    terms INT UNSIGNED NOT NULL,
    missed INT UNSIGNED NOT NULL DEFAULT 0,
    next_due INT UNSIGNED NOT NULL DEFAULT 0,
    status VARCHAR(10) NOT NULL,
    created INT UNSIGNED NOT NULL,
    KEY citizenid (citizenid),
    KEY due (status, next_due),
    KEY bank (bank, status)
);
CREATE TABLE IF NOT EXISTS rsg_banking_company (
    job VARCHAR(40) NOT NULL PRIMARY KEY,
    balance BIGINT NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS rsg_banking_company_log (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    job VARCHAR(40) NOT NULL,
    name VARCHAR(60) NOT NULL,
    kind VARCHAR(10) NOT NULL,
    amount INT NOT NULL,
    detail VARCHAR(80) NOT NULL DEFAULT '',
    created INT UNSIGNED NOT NULL,
    KEY job (job, id)
);
CREATE TABLE IF NOT EXISTS rsg_banking_banks (
    bank VARCHAR(20) NOT NULL PRIMARY KEY,
    owner VARCHAR(12) NOT NULL,
    owner_name VARCHAR(60) NOT NULL,
    price INT UNSIGNED NOT NULL,
    vault BIGINT NOT NULL DEFAULT 0,
    withdraw_fee DOUBLE NOT NULL DEFAULT 0,
    rate_extra INT NOT NULL DEFAULT 0,
    auto_approve TINYINT NOT NULL DEFAULT 0,
    up_vault INT NOT NULL DEFAULT 0,
    up_lending INT NOT NULL DEFAULT 0,
    up_staff INT NOT NULL DEFAULT 0,
    KEY owner (owner)
);
CREATE TABLE IF NOT EXISTS rsg_banking_staff (
    bank VARCHAR(20) NOT NULL,
    citizenid VARCHAR(12) NOT NULL,
    name VARCHAR(60) NOT NULL,
    role VARCHAR(8) NOT NULL,
    PRIMARY KEY (bank, citizenid)
);
CREATE TABLE IF NOT EXISTS rsg_banking_locations (
    id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    type VARCHAR(4) NOT NULL,
    label VARCHAR(60) NOT NULL,
    x DOUBLE NOT NULL,
    y DOUBLE NOT NULL,
    z DOUBLE NOT NULL,
    heading DOUBLE NOT NULL DEFAULT 0,
    blip TINYINT NOT NULL DEFAULT 1,
    prop VARCHAR(40) NOT NULL DEFAULT '',
    ownable TINYINT NOT NULL DEFAULT 0,
    price INT UNSIGNED NOT NULL DEFAULT 0
);
