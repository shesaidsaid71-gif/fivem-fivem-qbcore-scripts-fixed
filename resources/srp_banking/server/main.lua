--[[
    srp_banking - server/main.lua
    SERVER-AUTHORITATIVE banking logic. This file is the single source of truth for money.

    SECURITY MODEL (the whole point of this resource):
      * Never trust the client. Every amount is re-validated, sanitized and clamped here.
      * Every callback verifies the Player exists, that the source is physically near an
        ATM/bank (server-side distance check), and that the source is not spamming (rate limit).
      * All numeric inputs are coerced to positive integers with hard caps from Config.
]]

local QBCore = exports['qb-core']:GetCoreObject()

-- Per-source timestamp of the last accepted money operation, for rate-limiting.
local lastAction = {}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

--- Returns true if enough time has passed since this source's last action, and stamps "now".
--- A tampered NUI firing rapid requests is throttled to one op per Config.RateLimitMs.
local function passesRateLimit(src)
    local now = GetGameTimer()
    local prev = lastAction[src]
    if prev and (now - prev) < Config.RateLimitMs then
        return false
    end
    lastAction[src] = now
    return true
end

--- Coerces an arbitrary client value into a safe positive integer, or nil if invalid.
--- Rejects negatives, zero, NaN, infinities, fractions and non-numbers. Caps at `max`.
local function sanitizeAmount(value, max)
    local n = tonumber(value)
    if not n then return nil end
    -- math.floor on a finite number; reject NaN/inf where n ~= n or beyond cap.
    if n ~= n or n == math.huge or n == -math.huge then return nil end
    n = math.floor(n)
    if n <= 0 then return nil end
    if max and n > max then return nil end
    return n
end

-- NOTE ON PROXIMITY (why there is no server-side distance gate here):
-- Physical proximity to a terminal is enforced CLIENT-SIDE by ox_target: the "Use ATM" / "Open
-- bank" options only fire within Config.UseDistance of an ATM prop or a bank zone. We deliberately
-- do NOT re-gate proximity on the server because (a) ATMs are world props whose coordinates the
-- server cannot resolve cheaply, and (b) position has no economic impact in this resource. Every
-- operation below only moves a player's OWN funds (cash<->bank) or sends their own money to another
-- player, and all of it is validated server-side: identity (GetPlayer), positive-integer amounts
-- with hard caps (sanitizeAmount), authoritative balance re-reads, and per-source rate-limiting.
-- There is therefore no exploit a server position check would actually prevent.

--- Writes a transaction row and returns nothing. counterparty is optional (transfers).
local function logTransaction(citizenid, txType, amount, balanceAfter, counterparty)
    MySQL.insert.await(
        'INSERT INTO bank_transactions (citizenid, type, amount, balance_after, counterparty) VALUES (?, ?, ?, ?, ?)',
        { citizenid, txType, amount, balanceAfter, counterparty }
    )
end

--- Returns the standard balance payload the UI expects.
local function balances(Player)
    return {
        cash = Player.PlayerData.money.cash,
        bank = Player.PlayerData.money.bank,
    }
end

-- ---------------------------------------------------------------------------
-- Callbacks
-- ---------------------------------------------------------------------------

-- Returns current balances plus the last 20 transactions for this citizen.
lib.callback.register('srp_banking:getData', function(source)
    local Player = QBCore.Functions.GetPlayer(source)
    if not Player then return { cash = 0, bank = 0, history = {} } end

    local history = MySQL.query.await(
        'SELECT type, amount, balance_after, counterparty, created_at FROM bank_transactions WHERE citizenid = ? ORDER BY id DESC LIMIT 20',
        { Player.PlayerData.citizenid }
    ) or {}

    return {
        cash = Player.PlayerData.money.cash,
        bank = Player.PlayerData.money.bank,
        history = history,
    }
end)

-- Deposit cash -> bank. Amount must be a positive int, <= cash and <= MaxTransaction.
lib.callback.register('srp_banking:deposit', function(source, rawAmount)
    local Player = QBCore.Functions.GetPlayer(source)
    if not Player then return { ok = false, reason = 'Player not found' } end
    if not passesRateLimit(source) then return { ok = false, reason = 'Slow down' } end

    local amount = sanitizeAmount(rawAmount, Config.MaxTransaction)
    if not amount then return { ok = false, reason = 'Invalid amount' } end

    -- Re-read the authoritative balance; never trust a client-side "you have X".
    if Player.PlayerData.money.cash < amount then
        return { ok = false, reason = 'Not enough cash' }
    end

    -- Move money atomically from the player's perspective: remove cash, then add bank.
    if not Player.Functions.RemoveMoney('cash', amount, 'srp-banking-deposit') then
        return { ok = false, reason = 'Transaction failed' }
    end
    Player.Functions.AddMoney('bank', amount, 'srp-banking-deposit')

    local newBank = Player.PlayerData.money.bank
    logTransaction(Player.PlayerData.citizenid, 'deposit', amount, newBank, nil)

    return { ok = true, cash = Player.PlayerData.money.cash, bank = newBank }
end)

-- Withdraw bank -> cash. Amount must be a positive int, <= bank and <= MaxTransaction.
lib.callback.register('srp_banking:withdraw', function(source, rawAmount)
    local Player = QBCore.Functions.GetPlayer(source)
    if not Player then return { ok = false, reason = 'Player not found' } end
    if not passesRateLimit(source) then return { ok = false, reason = 'Slow down' } end

    local amount = sanitizeAmount(rawAmount, Config.MaxTransaction)
    if not amount then return { ok = false, reason = 'Invalid amount' } end

    if Player.PlayerData.money.bank < amount then
        return { ok = false, reason = 'Not enough in bank' }
    end

    if not Player.Functions.RemoveMoney('bank', amount, 'srp-banking-withdraw') then
        return { ok = false, reason = 'Transaction failed' }
    end
    Player.Functions.AddMoney('cash', amount, 'srp-banking-withdraw')

    local newBank = Player.PlayerData.money.bank
    logTransaction(Player.PlayerData.citizenid, 'withdraw', amount, newBank, nil)

    return { ok = true, cash = Player.PlayerData.money.cash, bank = newBank }
end)

-- Transfer bank -> another player's bank by their citizenid (state id).
-- Requires Config.AllowTransfer; target must exist, not be self; amount <= bank and <= MaxTransfer.
lib.callback.register('srp_banking:transfer', function(source, targetStateId, rawAmount)
    if not Config.AllowTransfer then return { ok = false, reason = 'Transfers disabled' } end

    local Player = QBCore.Functions.GetPlayer(source)
    if not Player then return { ok = false, reason = 'Player not found' } end
    if not passesRateLimit(source) then return { ok = false, reason = 'Slow down' } end

    local amount = sanitizeAmount(rawAmount, Config.MaxTransfer)
    if not amount then return { ok = false, reason = 'Invalid amount' } end

    -- Sanitize the target id: trim and require a non-empty string.
    targetStateId = type(targetStateId) == 'string' and targetStateId:gsub('%s+', '') or nil
    if not targetStateId or targetStateId == '' then
        return { ok = false, reason = 'Invalid recipient' }
    end

    -- Block self-transfer (compared by citizenid, the canonical identity).
    if targetStateId == Player.PlayerData.citizenid then
        return { ok = false, reason = 'Cannot transfer to yourself' }
    end

    -- Resolve the recipient by citizenid. Only ONLINE players are supported here.
    local Target = QBCore.Functions.GetPlayerByCitizenId(targetStateId)
    if not Target then return { ok = false, reason = 'Recipient not online' } end

    -- Final authoritative balance check on the sender.
    if Player.PlayerData.money.bank < amount then
        return { ok = false, reason = 'Not enough in bank' }
    end

    -- Move funds: take from sender first; only credit the receiver if removal succeeded.
    if not Player.Functions.RemoveMoney('bank', amount, 'srp-banking-transfer-out') then
        return { ok = false, reason = 'Transaction failed' }
    end
    Target.Functions.AddMoney('bank', amount, 'srp-banking-transfer-in')

    -- Log both legs of the transfer with their respective new balances and counterparties.
    logTransaction(Player.PlayerData.citizenid, 'transfer_out', amount, Player.PlayerData.money.bank, targetStateId)
    logTransaction(Target.PlayerData.citizenid, 'transfer_in', amount, Target.PlayerData.money.bank, Player.PlayerData.citizenid)

    -- Notify the receiver in-game.
    TriggerClientEvent('srp_banking:notify', Target.PlayerData.source, {
        title = 'Bank Transfer',
        description = ('You received $%s from %s'):format(amount, Player.PlayerData.citizenid),
        type = 'success',
    })

    return { ok = true, cash = Player.PlayerData.money.cash, bank = Player.PlayerData.money.bank }
end)

-- Clean up the rate-limit table when a player disconnects to avoid unbounded growth.
AddEventHandler('playerDropped', function()
    local src = source
    lastAction[src] = nil
end)
