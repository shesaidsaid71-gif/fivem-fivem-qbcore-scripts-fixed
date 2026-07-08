/*
    srp_banking - html/script.js
    Vanilla JS NUI controller. Renders balances/history and forwards user intent to the Lua
    client via fetch() to the registered NUI callbacks. The SERVER validates everything;
    client-side checks here are purely for UX (instant feedback) and never authoritative.

    --- MESSAGE PROTOCOL ---
    Lua client -> page (window 'message' event):
        { action: 'open',  label, allowTransfer, maxTransaction, maxTransfer }  show + reset UI
        { action: 'close' }                                                      hide UI

    page -> Lua client (fetch to NUI callbacks, JSON body):
        POST getData    {}                       -> { cash, bank, history }
        POST deposit    { amount }               -> { ok, cash, bank, reason }
        POST withdraw   { amount }               -> { ok, cash, bank, reason }
        POST transfer   { target, amount }       -> { ok, cash, bank, reason }
        POST close      {}                       -> 'ok'
*/

(function () {
    'use strict';

    // Resource name is needed to build the NUI callback URL.
    const RESOURCE = 'srp_banking';

    // UI configuration received from the client on open. Defaults are safe.
    let cfg = { allowTransfer: true, maxTransaction: 1000000, maxTransfer: 500000 };

    // Cached DOM references.
    const el = {
        app: document.getElementById('app'),
        label: document.getElementById('bank-label'),
        cash: document.getElementById('cash-value'),
        bank: document.getElementById('bank-value'),
        status: document.getElementById('status'),
        history: document.getElementById('history-list'),
        tabTransfer: document.getElementById('tab-transfer'),
        depAmount: document.getElementById('deposit-amount'),
        wdAmount: document.getElementById('withdraw-amount'),
        trTarget: document.getElementById('transfer-target'),
        trAmount: document.getElementById('transfer-amount'),
    };

    // ---------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------

    // POST a JSON body to a NUI callback and return the parsed JSON response.
    async function post(name, body) {
        try {
            const res = await fetch(`https://${RESOURCE}/${name}`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json; charset=UTF-8' },
                body: JSON.stringify(body || {}),
            });
            return await res.json();
        } catch (e) {
            return { ok: false, reason: 'Network error' };
        }
    }

    // Format a number as a US-style dollar string.
    function money(n) {
        const v = Number(n) || 0;
        return '$' + v.toLocaleString('en-US');
    }

    // Show a transient status banner (error or success).
    let statusTimer = null;
    function showStatus(message, kind) {
        el.status.textContent = message;
        el.status.className = 'status ' + (kind || 'error');
        if (statusTimer) clearTimeout(statusTimer);
        statusTimer = setTimeout(() => el.status.classList.add('hidden'), 3500);
    }

    // Coerce a UI input string into a positive integer or null (mirrors the server, UX only).
    function parseAmount(raw) {
        const n = Math.floor(Number(raw));
        if (!isFinite(n) || n <= 0) return null;
        return n;
    }

    // Update the balance cards.
    function setBalances(cash, bank) {
        if (typeof cash === 'number') el.cash.textContent = money(cash);
        if (typeof bank === 'number') el.bank.textContent = money(bank);
    }

    // Render the transaction history list.
    function renderHistory(rows) {
        el.history.innerHTML = '';
        if (!rows || rows.length === 0) {
            const li = document.createElement('li');
            li.className = 'history-empty';
            li.textContent = 'No transactions yet.';
            el.history.appendChild(li);
            return;
        }

        rows.forEach((row) => {
            // Credit types add money to the bank (shown green, +); the rest are debits (red, -).
            const isCredit = row.type === 'deposit' || row.type === 'transfer_in';
            const li = document.createElement('li');
            li.className = 'history-item';

            const meta = document.createElement('div');
            meta.className = 'history-meta';

            const type = document.createElement('span');
            type.className = 'history-type';
            type.textContent = prettyType(row.type, row.counterparty);

            const date = document.createElement('span');
            date.className = 'history-date';
            date.textContent = row.created_at || '';

            meta.appendChild(type);
            meta.appendChild(date);

            const amount = document.createElement('span');
            amount.className = 'history-amount ' + (isCredit ? 'in' : 'out');
            amount.textContent = (isCredit ? '+' : '-') + money(row.amount).slice(1);

            li.appendChild(meta);
            li.appendChild(amount);
            el.history.appendChild(li);
        });
    }

    // Human-readable label for a transaction type.
    function prettyType(type, counterparty) {
        switch (type) {
            case 'deposit': return 'Deposit';
            case 'withdraw': return 'Withdrawal';
            case 'transfer_out': return 'Transfer to ' + (counterparty || '');
            case 'transfer_in': return 'Transfer from ' + (counterparty || '');
            default: return type;
        }
    }

    // Pull fresh data from the server and refresh the whole UI.
    async function refresh() {
        const data = await post('getData', {});
        setBalances(data.cash, data.bank);
        renderHistory(data.history);
    }

    // ---------------------------------------------------------------------
    // Open / close
    // ---------------------------------------------------------------------

    function openUI(msg) {
        cfg.allowTransfer = msg.allowTransfer !== false;
        cfg.maxTransaction = msg.maxTransaction || cfg.maxTransaction;
        cfg.maxTransfer = msg.maxTransfer || cfg.maxTransfer;

        el.label.textContent = msg.label || 'Bank Terminal';

        // Hide the Transfer tab entirely if the server disabled transfers.
        el.tabTransfer.style.display = cfg.allowTransfer ? '' : 'none';

        // Reset inputs and status each time we open.
        el.depAmount.value = '';
        el.wdAmount.value = '';
        el.trTarget.value = '';
        el.trAmount.value = '';
        el.status.classList.add('hidden');

        // Default to the Deposit tab.
        activateTab('deposit');

        el.app.classList.remove('hidden');
        refresh();
    }

    function closeUI() {
        el.app.classList.add('hidden');
    }

    // Tell the Lua client to release focus, then hide locally.
    function requestClose() {
        post('close', {});
        closeUI();
    }

    // ---------------------------------------------------------------------
    // Tabs
    // ---------------------------------------------------------------------

    function activateTab(name) {
        document.querySelectorAll('.tab-btn').forEach((b) => {
            b.classList.toggle('active', b.dataset.tab === name);
        });
        document.querySelectorAll('.tab-panel').forEach((p) => {
            p.classList.toggle('active', p.dataset.panel === name);
        });
        // Refresh history each time the History tab is opened.
        if (name === 'history') refresh();
    }

    document.querySelectorAll('.tab-btn').forEach((btn) => {
        btn.addEventListener('click', () => activateTab(btn.dataset.tab));
    });

    // ---------------------------------------------------------------------
    // Actions
    // ---------------------------------------------------------------------

    document.getElementById('btn-deposit').addEventListener('click', async () => {
        const amount = parseAmount(el.depAmount.value);
        if (!amount) return showStatus('Enter a valid amount', 'error');
        const res = await post('deposit', { amount });
        if (res.ok) {
            setBalances(res.cash, res.bank);
            el.depAmount.value = '';
            showStatus('Deposited ' + money(amount), 'success');
            refresh();
        } else {
            showStatus(res.reason || 'Deposit failed', 'error');
        }
    });

    document.getElementById('btn-withdraw').addEventListener('click', async () => {
        const amount = parseAmount(el.wdAmount.value);
        if (!amount) return showStatus('Enter a valid amount', 'error');
        const res = await post('withdraw', { amount });
        if (res.ok) {
            setBalances(res.cash, res.bank);
            el.wdAmount.value = '';
            showStatus('Withdrew ' + money(amount), 'success');
            refresh();
        } else {
            showStatus(res.reason || 'Withdrawal failed', 'error');
        }
    });

    document.getElementById('btn-transfer').addEventListener('click', async () => {
        const target = (el.trTarget.value || '').trim();
        const amount = parseAmount(el.trAmount.value);
        if (!target) return showStatus('Enter a recipient', 'error');
        if (!amount) return showStatus('Enter a valid amount', 'error');
        const res = await post('transfer', { target, amount });
        if (res.ok) {
            setBalances(res.cash, res.bank);
            el.trTarget.value = '';
            el.trAmount.value = '';
            showStatus('Transferred ' + money(amount), 'success');
            refresh();
        } else {
            showStatus(res.reason || 'Transfer failed', 'error');
        }
    });

    document.getElementById('btn-close').addEventListener('click', requestClose);

    // ESC closes the UI.
    document.addEventListener('keyup', (e) => {
        if (e.key === 'Escape') requestClose();
    });

    // ---------------------------------------------------------------------
    // Inbound messages from the Lua client
    // ---------------------------------------------------------------------

    window.addEventListener('message', (event) => {
        const msg = event.data || {};
        if (msg.action === 'open') {
            openUI(msg);
        } else if (msg.action === 'close') {
            closeUI();
        }
    });
})();
