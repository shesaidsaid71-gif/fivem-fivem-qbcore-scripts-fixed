-- ==========================================================================
-- srp_delivery - sql/srp_delivery.sql
-- Stores per-character delivery progression (XP and level).
-- One row per character, keyed by citizenid. Created automatically on first
-- use by the server, but you can run this manually to pre-create the table.
-- ==========================================================================

CREATE TABLE IF NOT EXISTS `player_delivery_xp` (
    `citizenid` VARCHAR(50) NOT NULL,
    `xp` INT NOT NULL DEFAULT 0,
    `level` INT NOT NULL DEFAULT 1,
    PRIMARY KEY (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
