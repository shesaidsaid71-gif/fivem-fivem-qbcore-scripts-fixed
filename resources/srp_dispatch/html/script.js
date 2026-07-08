/*
    srp_dispatch / html/script.js
    Vanilla-JS controller for the MDT panel.

    MESSAGE PROTOCOL
    ----------------
    Client (Lua) -> NUI (window 'message' event):
        { action: 'open',     calls: [ ...call ] }   // show panel + render
        { action: 'setCalls', calls: [ ...call ] }   // refresh list while open

    NUI -> Client (fetch POST to https://srp_dispatch/<callback>):
        'waypoint' { id }   // set GPS waypoint
        'respond'  { id }   // attach as responder
        'close'    { id }   // close the call
        'closeMdt' {}       // release NUI focus

    A `call` object mirrors the server's publicCall():
        { id, code, title, description, coords:{x,y,z}, priority, status, createdAt, responders }
*/

const RESOURCE = 'srp_dispatch';

const mdtEl = document.getElementById('mdt');
const listEl = document.getElementById('call-list');
const emptyEl = document.getElementById('empty');
const countEl = document.getElementById('call-count');
const closeBtn = document.getElementById('close-btn');

// Map priority number -> short label used in the badge.
const PRIORITY_LABEL = { 1: 'HIGH', 2: 'MED', 3: 'LOW' };

// POST a callback to the Lua side. Failures are swallowed so the UI never throws.
function post(callback, data = {}) {
    fetch(`https://${RESOURCE}/${callback}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json; charset=UTF-8' },
        body: JSON.stringify(data),
    }).catch(() => {});
}

// Convert a unix timestamp (seconds) into a short "HH:MM" + elapsed string.
function formatTime(createdAt) {
    if (!createdAt) return '--:--';
    const d = new Date(createdAt * 1000);
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    const ageSec = Math.max(0, Math.floor(Date.now() / 1000 - createdAt));
    const ageStr = ageSec < 60 ? `${ageSec}s` : `${Math.floor(ageSec / 60)}m`;
    return `${hh}:${mm} (${ageStr} ago)`;
}

// Escape user-supplied strings before injecting into innerHTML (defence in depth;
// the server already sanitises, but the NUI must never trust text either).
function esc(str) {
    return String(str ?? '')
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;');
}

// Count distinct responders on a call object.
function responderCount(call) {
    if (!call.responders || typeof call.responders !== 'object') return 0;
    return Object.keys(call.responders).length;
}

// Build the HTML for a single call card.
function renderCall(call) {
    const p = Number(call.priority) || 2;
    const pLabel = PRIORITY_LABEL[p] || 'MED';
    const statusClass = call.status === 'enroute' ? 'call__status--enroute' : 'call__status--pending';
    const responders = responderCount(call);

    const card = document.createElement('div');
    card.className = `call call--p${p}`;
    card.dataset.id = call.id;

    card.innerHTML = `
        <div class="call__top">
            <span class="call__code">
                <span class="badge badge--p${p}">${pLabel}</span>
                <span>${esc(call.code || 'CALL')} · #${esc(call.id)}</span>
            </span>
            <span class="call__time">${formatTime(call.createdAt)}</span>
        </div>
        <div class="call__title">${esc(call.title)}</div>
        <div class="call__desc">${esc(call.description)}</div>
        <div class="call__foot">
            <span class="call__status ${statusClass}">${esc(call.status || 'pending')}</span>
            <span>${responders} responding</span>
        </div>
        <div class="call__actions">
            <button class="btn btn--wp" data-act="waypoint">Waypoint</button>
            <button class="btn btn--respond" data-act="respond">Respond</button>
            <button class="btn btn--close" data-act="close">Close</button>
        </div>
    `;

    // Wire the three per-call action buttons to their callbacks.
    card.querySelectorAll('.btn[data-act]').forEach((btn) => {
        btn.addEventListener('click', () => {
            post(btn.dataset.act, { id: call.id });
        });
    });

    return card;
}

// Render the full list (newest first; server already sorts but we keep it stable here).
function renderList(calls) {
    const sorted = [...(calls || [])].sort((a, b) => b.id - a.id);
    listEl.innerHTML = '';

    if (sorted.length === 0) {
        emptyEl.classList.remove('hidden');
    } else {
        emptyEl.classList.add('hidden');
        sorted.forEach((c) => listEl.appendChild(renderCall(c)));
    }

    countEl.textContent = `${sorted.length} active`;
}

function openPanel(calls) {
    mdtEl.classList.remove('hidden');
    renderList(calls);
}

function closePanel() {
    mdtEl.classList.add('hidden');
    post('closeMdt');
}

// Receive messages from the Lua client.
window.addEventListener('message', (event) => {
    const msg = event.data || {};
    switch (msg.action) {
        case 'open':
            openPanel(msg.calls || []);
            break;
        case 'setCalls':
            // Only refresh if the panel is currently visible.
            if (!mdtEl.classList.contains('hidden')) {
                renderList(msg.calls || []);
            }
            break;
    }
});

// Header close button.
closeBtn.addEventListener('click', closePanel);

// ESC closes the panel (common MDT UX). Only acts when the panel is open.
document.addEventListener('keyup', (e) => {
    if (e.key === 'Escape' && !mdtEl.classList.contains('hidden')) {
        closePanel();
    }
});
