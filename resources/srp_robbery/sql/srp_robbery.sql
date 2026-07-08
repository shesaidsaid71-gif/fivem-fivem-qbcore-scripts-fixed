-- srp_robbery / sql/srp_robbery.sql
-- Audit log of completed store robberies. One row per successful payout.
-- Run this once against your QBCore database before starting the resource.

CREATE TABLE IF NOT EXISTS `srp_robbery_log` (
    `id`          INT             NOT NULL AUTO_INCREMENT,
    `citizenid`   VARCHAR(64)     NOT NULL,
    `store`       VARCHAR(128)    NOT NULL,
    `reward`      INT             NOT NULL DEFAULT 0,
    `created_at`  TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `idx_srp_robbery_citizenid` (`citizenid`),
    KEY `idx_srp_robbery_created_at` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
