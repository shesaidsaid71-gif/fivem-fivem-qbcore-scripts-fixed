-- srp_inventory - database schema
-- One row per occupied (citizenid, container, slot). Empty slots are simply absent.
-- The composite primary key lets us UPSERT a single slot cheaply and guarantees that
-- a slot can hold at most one stack.

CREATE TABLE IF NOT EXISTS `player_inventory` (
    `citizenid` VARCHAR(64)  NOT NULL,
    `container` VARCHAR(16)   NOT NULL,            -- 'player' | 'hotbar' | 'ground'
    `slot`      INT           NOT NULL,
    `item`      VARCHAR(64)   NOT NULL,
    `count`     INT           NOT NULL DEFAULT 1,
    `metadata`  JSON          NULL,                -- reserved for future per-item data
    PRIMARY KEY (`citizenid`, `container`, `slot`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
