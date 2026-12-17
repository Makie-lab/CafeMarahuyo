/* =====================================================================
   Cafe Marahuyo Inventory — shared front-end helpers (vanilla JS)
   Exposes window.CM: api, fmt, ui helpers and the stock in/out dialogs.
   ===================================================================== */
(function () {
  'use strict';

  const meta = (name) => document.querySelector(`meta[name="${name}"]`)?.content || '';
  const csrfToken = meta('csrf-token');
  const spriteUrl = meta('icon-sprite') || '/assets/icons/sprite.svg';
  const body = document.body;

  /* ── API ─────────────────────────────────────────────────────────── */
  class ApiError extends Error {
    constructor(message, status, fields) {
      super(message);
      this.status = status;
      this.fields = fields || {};
    }
  }

  async function request(url, init = {}) {
    const headers = { Accept: 'application/json' };
    if (init.body) {
      headers['Content-Type'] = 'application/json';
      headers['X-CSRF-Token'] = csrfToken;
    }
    let response;
    try {
      response = await fetch(url, { credentials: 'same-origin', ...init, headers });
    } catch (e) {
      throw new ApiError('Cannot reach the server. Check that the system is running.', 0);
    }
    let payload = null;
    try { payload = await response.json(); } catch (e) { payload = null; }
    if (response.status === 401) {
      window.location.href = '/login.php?next=' + encodeURIComponent(location.pathname + location.search);
      throw new ApiError('Your session has ended.', 401);
    }
    if (!response.ok || !payload || payload.ok === false) {
      throw new ApiError(payload?.error || `Request failed (${response.status}).`, response.status, payload?.fields);
    }
    return payload.data;
  }

  const api = {
    get(path, params = {}) {
      const qs = new URLSearchParams();
      Object.entries(params).forEach(([k, v]) => {
        if (v !== null && v !== undefined && v !== '') qs.set(k, v);
      });
      const sep = path.includes('?') ? '&' : '?';
      return request(`/api/${path}${qs.toString() ? sep + qs : ''}`);
    },
    post(path, data = {}) {
      return request(`/api/${path}`, { method: 'POST', body: JSON.stringify(data) });
    },
  };

  /* ── Formatting ──────────────────────────────────────────────────── */
  const pesoFmt = new Intl.NumberFormat('en-PH', { style: 'currency', currency: 'PHP', minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const pesoWhole = new Intl.NumberFormat('en-PH', { style: 'currency', currency: 'PHP', maximumFractionDigits: 0 });
  const numFmt = new Intl.NumberFormat('en-PH', { maximumFractionDigits: 2 });

  function parseDate(value) {
    if (!value) return null;
    const m = String(value).match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/);
    if (!m) return null;
    return new Date(+m[1], +m[2] - 1, +m[3], +(m[4] || 0), +(m[5] || 0), +(m[6] || 0));
  }

  function isoDate(d) {
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  }

  function daysUntil(value) {
    const d = parseDate(value);
    if (!d) return null;
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    d.setHours(0, 0, 0, 0);
    return Math.round((d - today) / 86400000);
  }

  const fmt = {
    money: (v) => pesoFmt.format(Number(v) || 0),
    moneyWhole: (v) => pesoWhole.format(Number(v) || 0),
    number: (v) => numFmt.format(Number(v) || 0),
    qty: (v, unit) => `${numFmt.format(Number(v) || 0)}${unit ? ' ' + unit : ''}`,
    date(v) {
      const d = parseDate(v);
      return d ? d.toLocaleDateString('en-PH', { month: 'short', day: 'numeric', year: 'numeric' }) : '—';
    },
    shortDate(v) {
      const d = parseDate(v);
      return d ? d.toLocaleDateString('en-PH', { month: 'short', day: 'numeric' }) : '—';
    },
    time(v) {
      const d = parseDate(v);
      return d ? d.toLocaleTimeString('en-PH', { hour: 'numeric', minute: '2-digit' }) : '';
    },
    datetime(v) {
      const d = parseDate(v);
      return d ? `${fmt.date(v)}, ${fmt.time(v)}` : '—';
    },
    relative(v) {
      const d = parseDate(v);
      if (!d) return '—';
      const minutes = Math.round((Date.now() - d.getTime()) / 60000);
      if (minutes < 1) return 'Just now';
      if (minutes < 60) return `${minutes} min ago`;
      const days = -daysUntil(v);
      if (days === 0) return `Today, ${fmt.time(v)}`;
      if (days === 1) return `Yesterday, ${fmt.time(v)}`;
      return fmt.datetime(v);
    },
    pctChange(current, previous) {
      const c = Number(current) || 0;
      const p = Number(previous) || 0;
      if (p === 0) return c === 0 ? 0 : null;
      return ((c - p) / p) * 100;
    },
  };

  function esc(value) {
    return String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  function icon(name, cls = '') {
    return `<svg class="icon ${cls}" aria-hidden="true" focusable="false"><use href="${spriteUrl}#${name}"></use></svg>`;
  }

  /* ── Domain labels ───────────────────────────────────────────────── */
  const REASONS = {
    purchase: 'Delivery', opening: 'Opening stock', return: 'Returned to stock', adjustment: 'Count correction',
    used: 'Used in preparation', sold: 'Sold as is', spoiled: 'Spoiled', expired: 'Expired',
    damaged: 'Damaged', returned: 'Returned to supplier',
  };
  const WASTE = ['spoiled', 'expired', 'damaged'];

  function statusPill(status, archived) {
    if (Number(archived) === 1 || archived === true) return '<span class="pill">Archived</span>';
    const map = { ok: ['In stock', 'pill-green'], low: ['Low stock', 'pill-amber'], out: ['Out of stock', 'pill-red'] };
    const [label, cls] = map[status] || ['Unknown', ''];
    return `<span class="pill ${cls}">${label}</span>`;
  }

  function expiryBadge(date) {
    if (!date) return '<span class="muted">—</span>';
    const days = daysUntil(date);
    if (days < 0) return `<span class="pill pill-red" title="${esc(fmt.date(date))}">Expired</span>`;
    if (days === 0) return `<span class="pill pill-red" title="${esc(fmt.date(date))}">Expires today</span>`;
    if (days <= 7) return `<span class="pill pill-amber" title="${esc(fmt.date(date))}">In ${days} day${days === 1 ? '' : 's'}</span>`;
    return `<span class="nowrap">${esc(fmt.date(date))}</span>`;
  }

  function initials(name) {
    const words = String(name || '').trim().split(/\s+/).filter((w) => /^[\p{L}\p{N}]/u.test(w));
    return words.slice(0, 2).map((w) => w[0].toUpperCase()).join('') || '?';
  }

  function swatch(color, text) {
    const c = /^#[0-9a-f]{6}$/i.test(color || '') ? color : '#71717a';
    return `<span class="swatch" style="background:${c}1f;color:${c}">${esc(text)}</span>`;
  }

  /**
   * Percentage change badge. better: 'up' (rise is good), 'down' (fall is good) or null (neutral).
   */
  function delta(current, previous, { better = null, suffix = 'vs previous 7 days' } = {}) {
    const pct = fmt.pctChange(current, previous);
    if (pct === null) return `<span class="delta flat">New</span> <span>${esc(suffix)}</span>`;
    if (Math.abs(pct) < 0.05) return `<span class="delta flat">0%</span> <span>${esc(suffix)}</span>`;
    const up = pct > 0;
    const tone = better === null ? 'flat' : ((up && better === 'up') || (!up && better === 'down') ? 'good' : 'bad');
    return `<span class="delta ${tone}">${icon(up ? 'arrow-up-right' : 'arrow-down-right')}${up ? '+' : ''}${pct.toFixed(1)}%</span> <span>${esc(suffix)}</span>`;
  }

  /* ── Toasts ──────────────────────────────────────────────────────── */
  function toast(message, type = 'success') {
    const host = document.getElementById('toasts');
    if (!host) return;
    const iconName = { success: 'circle-check', error: 'circle-alert', warning: 'triangle-alert', info: 'info' }[type] || 'info';
    const el = document.createElement('div');
    el.className = `toast ${type}`;
    el.setAttribute('role', type === 'error' ? 'alert' : 'status');
    el.innerHTML = `${icon(iconName)}<p>${esc(message)}</p><button type="button" aria-label="Dismiss">${icon('x', 'icon-sm')}</button>`;
    const remove = () => { el.classList.add('is-leaving'); setTimeout(() => el.remove(), 200); };
    el.querySelector('button').addEventListener('click', remove);
    host.appendChild(el);
    setTimeout(remove, type === 'error' ? 7000 : 4000);
  }

  /* ── Dialogs ─────────────────────────────────────────────────────── */
  document.addEventListener('click', (e) => {
    const closer = e.target.closest('[data-close]');
    if (closer) closer.closest('dialog')?.close();
  });
  document.querySelectorAll('dialog.modal').forEach((d) => {
    d.addEventListener('mousedown', (e) => { d._downOnBackdrop = e.target === d; });
    d.addEventListener('click', (e) => { if (e.target === d && d._downOnBackdrop) d.close(); });
  });

  function confirmDialog({ title, message, confirmLabel = 'Confirm', danger = true }) {
    const dlg = document.getElementById('dlg-confirm');
    dlg.querySelector('[data-slot="title"]').textContent = title;
    dlg.querySelector('[data-slot="message"]').textContent = message || '';
    const btn = dlg.querySelector('[data-slot="confirm"]');
    btn.textContent = confirmLabel;
    btn.className = `btn ${danger ? 'btn-danger' : 'btn-primary'}`;
    return new Promise((resolve) => {
      const form = dlg.querySelector('form');
      let confirmed = false;
      const onSubmit = (e) => { e.preventDefault(); confirmed = true; dlg.close(); };
      const onClose = () => { form.removeEventListener('submit', onSubmit); resolve(confirmed); };
      form.addEventListener('submit', onSubmit);
      dlg.addEventListener('close', onClose, { once: true });
      dlg.showModal();
      btn.focus();
    });
  }

  /* ── Forms ───────────────────────────────────────────────────────── */
  const forms = {
    values(form) {
      const data = {};
      new FormData(form).forEach((value, key) => { data[key] = typeof value === 'string' ? value : ''; });
      return data;
    },
    fill(form, values) {
      Object.entries(values).forEach(([key, value]) => {
        const el = form.elements.namedItem(key);
        if (el && 'value' in el) el.value = value ?? '';
      });
    },
    clearErrors(form) {
      form.querySelectorAll('.field.has-error').forEach((f) => f.classList.remove('has-error'));
      const alert = form.querySelector('[data-slot="alert"]');
      if (alert) { alert.classList.remove('is-visible'); alert.textContent = ''; }
    },
    showError(form, error) {
      forms.clearErrors(form);
      const fields = error?.fields || {};
      let first = null;
      Object.entries(fields).forEach(([name, message]) => {
        const field = form.querySelector(`[data-field="${CSS.escape(name)}"]`);
        if (field) {
          field.classList.add('has-error');
          const holder = field.querySelector('.field-error');
          if (holder) holder.textContent = message;
          first ??= field.querySelector('input, select, textarea');
        }
      });
      const unmatched = Object.keys(fields).length === 0 || !first;
      const alert = form.querySelector('[data-slot="alert"]');
      if (alert && unmatched) {
        alert.innerHTML = `${icon('circle-alert')}<span>${esc(error?.message || 'Something went wrong.')}</span>`;
        alert.classList.add('is-visible');
      } else if (!alert && unmatched) {
        toast(error?.message || 'Something went wrong.', 'error');
      }
      first?.focus();
    },
    async submit(button, task) {
      const label = button.innerHTML;
      button.disabled = true;
      button.innerHTML = `<span class="spinner"></span> Saving…`;
      try { return await task(); } finally { button.disabled = false; button.innerHTML = label; }
    },
  };

  /* ── Segmented controls ──────────────────────────────────────────── */
  function segmented(el, onChange) {
    const buttons = () => Array.from(el.querySelectorAll('button[data-value]'));
    const set = (value, notify = false) => {
      buttons().forEach((b) => {
        const active = b.dataset.value === String(value);
        b.classList.toggle('is-active', active);
        b.setAttribute('aria-pressed', active ? 'true' : 'false');
      });
      if (notify && onChange) onChange(String(value));
    };
    el.addEventListener('click', (e) => {
      const b = e.target.closest('button[data-value]');
      if (!b || !el.contains(b) || b.classList.contains('is-active')) return;
      set(b.dataset.value, true);
    });
    set(buttons().find((b) => b.classList.contains('is-active'))?.dataset.value ?? buttons()[0]?.dataset.value);
    return {
      get value() { return buttons().find((b) => b.classList.contains('is-active'))?.dataset.value ?? ''; },
      set,
    };
  }

  /* ── Popover menus ───────────────────────────────────────────────── */
  let openMenu = null;
  function closeMenu() {
    if (openMenu) { openMenu.hidden = true; openMenu._anchor?.setAttribute('aria-expanded', 'false'); openMenu = null; }
  }
  function placeMenu(menu, anchor) {
    menu.hidden = false;
    const r = anchor.getBoundingClientRect();
    const w = menu.offsetWidth;
    const h = menu.offsetHeight;
    let left;
    let top;
    if (r.left < 90 && r.top > window.innerHeight / 2 && window.innerWidth > 760) {
      left = r.right + 10;
      top = r.bottom - h;
    } else {
      left = Math.min(r.right - w, window.innerWidth - w - 8);
      top = r.bottom + 6;
      if (top + h > window.innerHeight - 8) top = r.top - h - 6;
    }
    menu.style.left = `${Math.max(8, left)}px`;
    menu.style.top = `${Math.max(8, top)}px`;
  }
  function showMenu(menu, anchor) {
    if (openMenu === menu) { closeMenu(); return; }
    closeMenu();
    placeMenu(menu, anchor);
    menu._anchor = anchor;
    anchor.setAttribute('aria-expanded', 'true');
    openMenu = menu;
    menu.querySelector('button:not([hidden]), a')?.focus({ preventScroll: true });
  }
  /** Row action menu built on the fly: items = [{label, icon, onClick, danger, hidden}] */
  function rowMenu(anchor, items) {
    let menu = document.getElementById('row-menu');
    if (!menu) {
      menu = document.createElement('div');
      menu.id = 'row-menu';
      menu.className = 'menu';
      menu.setAttribute('role', 'menu');
      menu.hidden = true;
      document.body.appendChild(menu);
    }
    if (openMenu === menu && menu._anchor === anchor) { closeMenu(); return; }
    menu.innerHTML = '';
    items.filter((i) => !i.hidden).forEach((item) => {
      if (item.divider) { menu.appendChild(document.createElement('hr')); return; }
      const b = document.createElement('button');
      b.type = 'button';
      b.setAttribute('role', 'menuitem');
      if (item.danger) b.className = 'danger';
      b.innerHTML = `${icon(item.icon || 'chevron-right')} ${esc(item.label)}`;
      b.addEventListener('click', () => { closeMenu(); item.onClick(); });
      menu.appendChild(b);
    });
    closeMenu();
    showMenu(menu, anchor);
  }
  document.addEventListener('click', (e) => {
    const trigger = e.target.closest('[data-menu]');
    if (trigger) {
      const menu = document.getElementById(trigger.dataset.menu);
      if (menu) { e.preventDefault(); showMenu(menu, trigger); }
      return;
    }
    if (openMenu && !openMenu.contains(e.target) && !e.target.closest('[data-row-menu]')) closeMenu();
  });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeMenu(); });
  window.addEventListener('resize', closeMenu);
  window.addEventListener('scroll', closeMenu, true);

  /* ── Pagination ──────────────────────────────────────────────────── */
  function pagination(container, { page, pageSize, total }, onChange, { sizes = [12, 24, 48], noun = 'items' } = {}) {
    const pages = Math.max(1, Math.ceil(total / pageSize));
    const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
    const to = Math.min(total, page * pageSize);
    const list = [];
    const add = (p) => { if (!list.includes(p) && p >= 1 && p <= pages) list.push(p); };
    add(1); for (let p = page - 1; p <= page + 1; p++) add(p); add(pages);
    list.sort((a, b) => a - b);
    let pagesHtml = '';
    list.forEach((p, i) => {
      if (i > 0 && p - list[i - 1] > 1) pagesHtml += '<span class="gap">…</span>';
      pagesHtml += `<button type="button" data-page="${p}" class="${p === page ? 'is-active' : ''}" aria-label="Page ${p}" ${p === page ? 'aria-current="page"' : ''}>${p}</button>`;
    });
    container.innerHTML = `
      <span>${from === to ? from : `${from}–${to}`} of ${fmt.number(total)} ${esc(total === 1 ? noun.replace(/s$/, '') : noun)}</span>
      <nav class="pager" aria-label="Pages">
        <button type="button" data-page="1" ${page <= 1 ? 'disabled' : ''} aria-label="First page">${icon('chevrons-left', 'icon-sm')}</button>
        <button type="button" data-page="${page - 1}" ${page <= 1 ? 'disabled' : ''} aria-label="Previous page">${icon('chevron-left', 'icon-sm')}</button>
        ${pagesHtml}
        <button type="button" data-page="${page + 1}" ${page >= pages ? 'disabled' : ''} aria-label="Next page">${icon('chevron-right', 'icon-sm')}</button>
        <button type="button" data-page="${pages}" ${page >= pages ? 'disabled' : ''} aria-label="Last page">${icon('chevrons-right', 'icon-sm')}</button>
      </nav>
      <label class="page-size">${esc(noun.charAt(0).toUpperCase() + noun.slice(1))} per page
        <select class="select">${sizes.map((s) => `<option value="${s}" ${s === pageSize ? 'selected' : ''}>${s}</option>`).join('')}</select>
      </label>`;
    container.querySelectorAll('button[data-page]').forEach((b) => b.addEventListener('click', () => onChange({ page: Number(b.dataset.page), pageSize })));
    container.querySelector('select').addEventListener('change', (e) => onChange({ page: 1, pageSize: Number(e.target.value) }));
  }

  /* ── Misc helpers ────────────────────────────────────────────────── */
  function debounce(fn, wait = 300) {
    let t;
    return (...args) => { clearTimeout(t); t = setTimeout(() => fn(...args), wait); };
  }

  const urlState = {
    read() { return Object.fromEntries(new URLSearchParams(location.search)); },
    write(state, defaults = {}) {
      const qs = new URLSearchParams();
      Object.entries(state).forEach(([k, v]) => {
        if (v !== null && v !== undefined && v !== '' && String(v) !== String(defaults[k] ?? '')) qs.set(k, v);
      });
      const q = qs.toString();
      history.replaceState(null, '', q ? `${location.pathname}?${q}` : location.pathname);
    },
  };

  function emptyRow(colspan, { iconName = 'package', title = 'Nothing here yet', text = '', action = '' } = {}) {
    return `<tr><td colspan="${colspan}"><div class="empty">${icon(iconName)}<strong>${esc(title)}</strong>${text ? `<p>${esc(text)}</p>` : ''}${action}</div></td></tr>`;
  }

  const can = {
    manageItems: body.dataset.canManageItems === '1',
    manageCatalog: body.dataset.canManageCatalog === '1',
  };

  /* ── Lookups cache ───────────────────────────────────────────────── */
  let lookupsPromise = null;
  function lookups(force = false) {
    if (force || !lookupsPromise) {
      lookupsPromise = api.get('lookups.php').catch((e) => { lookupsPromise = null; throw e; });
    }
    return lookupsPromise;
  }

  /* ── Stock in / stock out dialogs ────────────────────────────────── */
  const stock = (() => {
    let itemsPromise = null;
    const loadItems = (force) => {
      if (force || !itemsPromise) itemsPromise = api.get('items.php', { action: 'options' }).catch((e) => { itemsPromise = null; throw e; });
      return itemsPromise;
    };

    function setup(mode) {
      const dlg = document.getElementById(mode === 'in' ? 'dlg-stock-in' : 'dlg-stock-out');
      if (!dlg || dlg._ready) return dlg;
      dlg._ready = true;
      const form = dlg.querySelector('form');
      const select = form.elements.itemId;
      const qty = form.elements.quantity;
      const reasonSeg = mode === 'in' ? segmented(form.querySelector('[data-slot="reason"]')) : null;
      dlg._reason = reasonSeg;

      const update = () => {
        const item = dlg._items?.find((i) => String(i.ItemId) === select.value);
        dlg._item = item || null;
        const unit = item?.Unit || '';
        form.querySelector('[data-slot="unit"]').textContent = unit;
        const current = item ? Number(item.QuantityOnHand) : null;
        form.querySelector('[data-slot="current"]').textContent = item ? fmt.qty(current, unit) : '—';
        const amount = parseInt(qty.value, 10);
        const afterBox = form.querySelector('[data-slot="after-box"]');
        const after = form.querySelector('[data-slot="after"]');
        afterBox.classList.remove('invalid');
        if (!item || !(amount > 0)) {
          after.textContent = '—';
        } else if (mode === 'in') {
          after.textContent = fmt.qty(current + amount, unit);
        } else {
          after.textContent = fmt.qty(current - amount, unit);
          if (amount > current) afterBox.classList.add('invalid');
        }
        renderQuick(item);
      };

      const renderQuick = (item) => {
        const holder = form.querySelector('[data-slot="quick"]');
        if (!item) { holder.innerHTML = ''; return; }
        const chips = mode === 'in' ? [1, 5, 10] : [1, 5, 10].filter((n) => n <= Number(item.QuantityOnHand));
        let html = chips.map((n) => `<button type="button" data-qty="${n}">${mode === 'in' ? '+' : ''}${n}</button>`).join('');
        if (mode === 'in' && Number(item.SuggestedOrderQty) > 0) {
          html += `<button type="button" data-qty="${Number(item.SuggestedOrderQty)}" title="Brings stock to about two weeks of usage">Suggested: ${fmt.number(item.SuggestedOrderQty)}</button>`;
        }
        if (mode === 'out' && Number(item.QuantityOnHand) > 0) {
          html += `<button type="button" data-qty="${Number(item.QuantityOnHand)}">All (${fmt.number(item.QuantityOnHand)})</button>`;
        }
        holder.innerHTML = html;
      };

      form.querySelector('[data-slot="quick"]').addEventListener('click', (e) => {
        const b = e.target.closest('button[data-qty]');
        if (!b) return;
        const n = Number(b.dataset.qty);
        const currentVal = parseInt(qty.value, 10) || 0;
        qty.value = mode === 'in' && n <= 10 ? currentVal + n : n;
        update();
        qty.focus();
      });

      select.addEventListener('change', () => {
        update();
        if (mode === 'in' && dlg._item) {
          form.elements.unitCost.value = Number(dlg._item.UnitCost).toFixed(2);
          form.elements.supplierId.value = dlg._item.SupplierId ? String(dlg._item.SupplierId) : '';
        }
      });
      qty.addEventListener('input', update);
      if (mode === 'in') {
        form.elements.receivedDate.addEventListener('change', () => {
          form.elements.expirationDate.min = form.elements.receivedDate.value || '';
        });
      }

      form.addEventListener('submit', async (e) => {
        e.preventDefault();
        forms.clearErrors(form);
        const values = forms.values(form);
        const payload = { itemId: values.itemId, quantity: values.quantity, notes: values.notes };
        if (mode === 'in') {
          Object.assign(payload, {
            unitCost: values.unitCost, expirationDate: values.expirationDate, receivedDate: values.receivedDate,
            supplierId: values.supplierId, referenceNo: values.referenceNo, reason: reasonSeg.value,
          });
        } else {
          payload.reason = values.reason;
        }
        const button = form.querySelector('button[type="submit"]');
        try {
          const result = await forms.submit(button, () => api.post(`stock.php?action=${mode}`, payload));
          const item = dlg._item;
          dlg.close();
          const amount = fmt.qty(payload.quantity, item?.Unit);
          toast(mode === 'in'
            ? `Added ${amount} to ${item?.Name}. New stock: ${fmt.qty(result.QuantityAfter, item?.Unit)}.`
            : `Removed ${amount} from ${item?.Name}. New stock: ${fmt.qty(result.QuantityAfter, item?.Unit)}.`);
          loadItems(true);
          document.dispatchEvent(new CustomEvent('stock:changed', { detail: { mode, itemId: Number(payload.itemId), result } }));
          dlg._onSaved?.(result);
        } catch (err) {
          forms.showError(form, err);
        }
      });
      return dlg;
    }

    async function open(mode, { itemId = null, lockItem = false, quantity = null, reason = null, onSaved = null } = {}) {
      const dlg = setup(mode);
      if (!dlg) return;
      const form = dlg.querySelector('form');
      form.reset();
      forms.clearErrors(form);
      dlg._onSaved = onSaved;
      const select = form.elements.itemId;
      select.innerHTML = '<option value="">Loading items…</option>';
      select.disabled = true;
      form.querySelector('[data-slot="picker"]').hidden = lockItem && itemId;
      if (mode === 'in') {
        const today = isoDate(new Date());
        form.elements.receivedDate.value = today;
        form.elements.receivedDate.max = today;
        form.elements.expirationDate.min = today;
        dlg._reason.set(reason || 'purchase');
      } else if (reason) {
        const radio = form.querySelector(`input[name="reason"][value="${CSS.escape(reason)}"]`);
        if (radio) radio.checked = true;
      }
      dlg.showModal();

      try {
        const [items, look] = await Promise.all([loadItems(), mode === 'in' ? lookups() : Promise.resolve(null)]);
        dlg._items = items;
        select.innerHTML = '<option value="">Choose an item…</option>' + items.map((i) => {
          const empty = mode === 'out' && Number(i.QuantityOnHand) <= 0;
          return `<option value="${i.ItemId}" ${empty ? 'disabled' : ''}>${esc(i.Name)} — ${esc(fmt.qty(i.QuantityOnHand, i.Unit))}${empty ? ' (none left)' : ''}</option>`;
        }).join('');
        select.disabled = false;
        if (look) {
          form.elements.supplierId.innerHTML = '<option value="">No supplier</option>' +
            look.suppliers.map((s) => `<option value="${s.SupplierId}">${esc(s.Name)}</option>`).join('');
        }
        if (itemId) select.value = String(itemId);
        select.dispatchEvent(new Event('change'));
        if (quantity) { form.elements.quantity.value = quantity; form.elements.quantity.dispatchEvent(new Event('input')); }
        const subtitle = form.querySelector('[data-slot="subtitle"]');
        if (lockItem && dlg._item) {
          subtitle.textContent = `${dlg._item.Name} · ${dlg._item.Sku}`;
        } else {
          subtitle.textContent = mode === 'in'
            ? 'Record a delivery. It is saved as a new batch with its own expiry date.'
            : 'Stock is taken from the batch that expires first.';
        }
        (select.value ? form.elements.quantity : select).focus();
      } catch (err) {
        forms.showError(form, err);
      }
    }

    document.addEventListener('click', (e) => {
      const b = e.target.closest('[data-stock]');
      if (!b) return;
      const scoped = b.hasAttribute('data-item-scope');
      const itemId = b.dataset.itemId || (scoped ? document.querySelector('[data-item-id]')?.dataset.itemId : null);
      open(b.dataset.stock, { itemId, lockItem: scoped, quantity: b.dataset.qty || null, reason: b.dataset.reason || null });
    });

    return { open, refresh: () => loadItems(true) };
  })();

  /* ── Change password (user menu) ─────────────────────────────────── */
  (function initPassword() {
    const dlg = document.getElementById('dlg-password');
    if (!dlg) return;
    const form = dlg.querySelector('form');
    document.querySelector('[data-action="change-password"]')?.addEventListener('click', () => {
      closeMenu();
      form.reset();
      forms.clearErrors(form);
      dlg.showModal();
      form.elements.currentPassword.focus();
    });
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        await forms.submit(form.querySelector('button[type="submit"]'), () => api.post('account.php?action=password', forms.values(form)));
        dlg.close();
        toast('Your password has been changed.');
      } catch (err) {
        forms.showError(form, err);
      }
    });
  })();

  /* ── Navigation badge (items needing reorder) ────────────────────── */
  function refreshBadge() {
    const link = document.querySelector('[data-nav-badge="attention"]');
    if (!link) return;
    api.get('dashboard.php', { action: 'badge' }).then((data) => {
      let badge = link.querySelector('.nav-badge');
      if (data.attention > 0) {
        if (!badge) { badge = document.createElement('span'); badge.className = 'nav-badge'; link.appendChild(badge); }
        badge.textContent = data.attention > 99 ? '99+' : String(data.attention);
        link.setAttribute('aria-label', `Inventory — ${data.attention} item${data.attention === 1 ? '' : 's'} need reordering`);
      } else {
        badge?.remove();
      }
    }).catch(() => {});
  }
  if (document.querySelector('.nav')) {
    refreshBadge();
    document.addEventListener('stock:changed', refreshBadge);
  }

  /* ── Chart.js defaults ───────────────────────────────────────────── */
  if (window.Chart) {
    const C = window.Chart;
    // Same font stack as the page (Inter, then the system font).
    C.defaults.font.family = getComputedStyle(document.documentElement).getPropertyValue('--font').trim()
      || "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
    C.defaults.font.size = 12;
    C.defaults.color = '#756552';
    C.defaults.borderColor = '#ECE5D5';
    C.defaults.plugins.legend.display = false;
    Object.assign(C.defaults.plugins.tooltip, {
      backgroundColor: '#29261F', titleColor: '#F7F1E3', bodyColor: '#E4D9C3', padding: 10,
      cornerRadius: 8, displayColors: true, boxPadding: 4, titleFont: { weight: '600' },
    });
    C.defaults.maintainAspectRatio = false;
  }

  window.CM = {
    api, ApiError, fmt, esc, icon, toast, confirm: confirmDialog, forms, segmented, rowMenu, closeMenu,
    pagination, debounce, urlState, emptyRow, can, lookups, stock, REASONS, WASTE, statusPill, expiryBadge,
    initials, swatch, delta, parseDate, isoDate, daysUntil, refreshBadge,
  };
})();
