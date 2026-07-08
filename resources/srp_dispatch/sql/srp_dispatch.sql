-- srp_dispatch / sql/srp_dispatch.sql
-- Audit log of every dispatch call. The live system runs from an in-memory table;
-- this table is the persisted history (and survives a server restart for reporting).

CREATE TABLE IF NOT EXISTS `dispatch_calls` (
    `row_id`      INT          NOT NULL AUTO_INCREMENT, -- stable DB primary key (never collides across restarts)
    `id`          INT          NOT NULL,                -- live in-memory call id (resets each restart; for cross-reference only)
    `code`        VARCHAR(16)  DEFAULT NULL,
    `title`       VARCHAR(200) NOT NULL,
    `description` VARCHAR(255) DEFAULT NULL,
    `x`           DOUBLE       NOT NULL,
    `y`           DOUBLE       NOT NULL,
    `z`           DOUBLE       NOT NULL,
    `jobs`        LONGTEXT     DEFAULT NULL,            -- JSON array of job names that received it
    `priority`    TINYINT      NOT NULL DEFAULT 2,      -- 1=high, 2=med, 3=low
    `status`      VARCHAR(16)  NOT NULL DEFAULT 'pending',
    `created_at`  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`row_id`),
    KEY `idx_id` (`id`),
    KEY `idx_status` (`status`),
    KEY `idx_created` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
