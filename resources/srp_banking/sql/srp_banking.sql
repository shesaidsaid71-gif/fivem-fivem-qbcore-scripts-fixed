-- srp_banking - sql/srp_banking.sql
-- Transaction ledger for the banking resource. One row per money movement (deposit,
-- withdraw, transfer_out, transfer_in). The NUI history reads the latest 20 rows per citizen.
-- balance_after stores the bank balance immediately after the operation for auditing.

CREATE TABLE IF NOT EXISTS `bank_transactions` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `citizenid` VARCHAR(64) NOT NULL,
    `type` VARCHAR(32) NOT NULL,
    `amount` BIGINT NOT NULL,
    `balance_after` BIGINT NOT NULL DEFAULT 0,
    `counterparty` VARCHAR(64) DEFAULT NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `idx_citizenid` (`citizenid`),
    KEY `idx_created_at` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
