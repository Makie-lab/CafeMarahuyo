/* Inventory list: status tabs, filters, sorting, paging and row actions. */
(function () {
  'use strict';
  const { api, fmt, esc, icon, toast } = window.CM;

  const DEFAULTS = { status: 'all', categoryId: '', supplierId: '', search: '', sort: 'name', dir: 'asc', page: 1, pageSize: 12 };
  const initial = CM.urlState.read();
  const state = {
    ...DEFAULTS,
    ...Object.fromEntries(Object.keys(DEFAULTS).filter((k) => initial[k] !== undefined).map((k) => [k, initial[k]])),
  };
  state.page = Number(state.page) || 1;
  state.pageSize = [12, 24, 48].includes(Number(state.pageSize)) ? Number(state.pageSize) : 12;

  const body = document.getElementById('items-body');
  const foot = document.getElementById('items-foot');
  const searchInput = document.getElementById('search-input');
  const categorySelect = document.getElementById('filter-category');
  const supplierSelect = document.getElementById('filter-supplier');
  let rowsById = new Map();
  let requestNo = 0;

  const tabs = CM.segmented(document.getElementById('status-tabs'), (value) => { state.status = value; state.page = 1; load(); });
  tabs.set(state.status);
  searchInput.value = state.search;

  async function initFilters() {
    try {
      const { categories, suppliers } = await CM.lookups();
      categorySelect.insertAdjacentHTML('beforeend', categories.map((c) => `<option value="${c.CategoryId}">${esc(c.Name)}</option>`).join(''));
      supplierSelect.insertAdjacentHTML('beforeend', suppliers.map((s) => `<option value="${s.SupplierId}">${esc(s.Name)}</option>`).join(''));
      categorySelect.value = state.categoryId;
      supplierSelect.value = state.supplierId;
    } catch (e) {
      toast(e.message, 'error');
    }
  }

  categorySelect.addEventListener('change', () => { state.categoryId = categorySelect.value; state.page = 1; load(); });
  supplierSelect.addEventListener('change', () => { state.supplierId = supplierSelect.value; state.page = 1; load(); });
  document.getElementById('search-form').addEventListener('submit', (e) => { e.preventDefault(); applySearch(); });
  searchInput.addEventListener('input', CM.debounce(applySearch, 350));
  function applySearch() {
    if (state.search === searchInput.value.trim()) return;
    state.search = searchInput.value.trim();
    state.page = 1;
    load();
  }
  document.addEventListener('keydown', (e) => {
    if (e.key === '/' && !e.target.closest('input, textarea, select, dialog')) { e.preventDefault(); searchInput.focus(); }
  });

  document.querySelectorAll('.th-sort').forEach((b) => b.addEventListener('click', () => {
    const key = b.dataset.sort;
    if (state.sort === key) state.dir = state.dir === 'asc' ? 'desc' : 'asc';
    else { state.sort = key; state.dir = ['quantity', 'value', 'updated'].includes(key) ? 'desc' : 'asc'; }
    state.page = 1;
    load();
  }));

  function markSort() {
    document.querySelectorAll('.th-sort').forEach((b) => {
      const sorted = b.dataset.sort === state.sort;
      b.classList.toggle('is-sorted', sorted);
      b.closest('th').setAttribute('aria-sort', sorted ? (state.dir === 'asc' ? 'ascending' : 'descending') : 'none');
      b.querySelector('use').setAttribute('href', b.querySelector('use').getAttribute('href').replace(/#.*$/, sorted ? (state.dir === 'asc' ? '#arrow-up' : '#arrow-down') : '#chevrons-up-down'));
    });
  }

  function meter(r) {
    const qty = Number(r.QuantityOnHand);
    const target = Math.max(Number(r.ReorderLevel) * 3, 1);
    const pct = r.StockStatus === 'out' ? 0 : Math.max(4, Math.min(100, (qty / target) * 100));
    const cls = r.StockStatus === 'ok' ? '' : r.StockStatus;
    return `<div class="meter ${cls}" aria-hidden="true"><span style="width:${pct}%"></span></div>`;
  }

  function row(r) {
    const archived = Number(r.IsArchived) === 1;
    const sub = [r.Sku, r.SupplierName].filter(Boolean).map(esc).join(' · ');
    const actions = archived ? '' : `
      <button type="button" class="btn btn-ghost btn-icon btn-sm" data-stock="in" data-item-id="${r.ItemId}" title="Stock in" aria-label="Stock in ${esc(r.Name)}">${icon('circle-plus')}</button>
      <button type="button" class="btn btn-ghost btn-icon btn-sm" data-stock="out" data-item-id="${r.ItemId}" title="Stock out" aria-label="Stock out ${esc(r.Name)}" ${Number(r.QuantityOnHand) <= 0 ? 'disabled' : ''}>${icon('circle-minus')}</button>`;
    return `<tr data-id="${r.ItemId}">
      <td class="cell-primary"><div class="cell-item">${CM.swatch(r.CategoryColor, CM.initials(r.Name))}
        <div><a class="cell-title" href="/item.php?id=${r.ItemId}">${esc(r.Name)}</a><div class="cell-sub">${sub}</div></div></div></td>
      <td class="hide-md"><span class="tag"><span class="dot" style="background:${esc(r.CategoryColor)};width:7px;height:7px;margin-right:6px"></span>${esc(r.CategoryName)}</span></td>
      <td data-label="On hand"><span class="qty">${fmt.number(r.QuantityOnHand)}</span><span class="qty-unit">${esc(r.Unit)}</span>${meter(r)}</td>
      <td class="num hide-xl tabular" data-label="Reorder at">${fmt.number(r.ReorderLevel)}</td>
      <td class="num hide-lg tabular" data-label="Unit cost">${fmt.money(r.UnitCost)}</td>
      <td class="num tabular" data-label="Value">${fmt.money(r.StockValue)}</td>
      <td class="hide-sm" data-label="Next expiry">${CM.expiryBadge(r.NextExpiry)}</td>
      <td>${CM.statusPill(r.StockStatus, r.IsArchived)}</td>
      <td class="actions">${actions}
        <button type="button" class="btn btn-ghost btn-icon btn-sm" data-row-menu="${r.ItemId}" aria-label="More actions for ${esc(r.Name)}" aria-haspopup="menu">${icon('ellipsis')}</button></td>
    </tr>`;
  }

  async function load() {
    CM.urlState.write(state, DEFAULTS);
    markSort();
    const ticket = ++requestNo;
    body.style.opacity = '0.55';
    try {
      const data = await api.get('items.php', { action: 'list', ...state });
      if (ticket !== requestNo) return;
      rowsById = new Map(data.rows.map((r) => [String(r.ItemId), r]));
      document.querySelectorAll('[data-count]').forEach((el) => { el.textContent = fmt.number(data.counts[el.dataset.count] ?? 0); });
      const attention = Number(data.counts.LowCount || 0) + Number(data.counts.OutCount || 0);
      const active = Number(data.counts.AllCount || 0);
      document.getElementById('items-subtitle').textContent =
        `${fmt.number(active)} active item${active === 1 ? '' : 's'} · ${attention ? `${attention} need${attention === 1 ? 's' : ''} reordering` : 'nothing needs reordering'}`;

      if (!data.rows.length && data.total > 0 && state.page > 1) {
        state.page = Math.ceil(data.total / state.pageSize);
        load();
        return;
      }
      if (!data.rows.length) {
        const filtered = state.search || state.categoryId || state.supplierId || state.status !== 'all';
        body.innerHTML = CM.emptyRow(9, filtered
          ? { iconName: 'search', title: 'No items match these filters', text: 'Try another status tab, category or search term.' }
          : { iconName: 'package', title: 'No items yet', text: 'Add the things you keep in stock to start tracking them.',
              action: CM.can.manageItems ? `<button type="button" class="btn btn-primary" data-add-item>${icon('plus')} Add item</button>` : '' });
      } else {
        body.innerHTML = data.rows.map(row).join('');
      }
      CM.pagination(foot, { page: data.page, pageSize: data.pageSize, total: data.total }, (p) => {
        state.page = p.page;
        state.pageSize = p.pageSize;
        load();
      });
    } catch (e) {
      if (ticket === requestNo) {
        body.innerHTML = CM.emptyRow(9, { iconName: 'circle-alert', title: 'Could not load items', text: e.message });
      }
    } finally {
      if (ticket === requestNo) body.style.opacity = '';
    }
  }

  async function editItem(itemId) {
    try {
      const detail = await api.get('items.php', { action: 'get', id: itemId });
      window.ItemForm.open({ item: detail.item, saved: load });
    } catch (e) {
      toast(e.message, 'error');
    }
  }

  async function archive(item, archived) {
    if (archived) {
      const ok = await CM.confirm({
        title: `Archive ${item.Name}?`,
        message: 'Archived items are hidden from the inventory list, pickers and totals. Their history is kept and you can restore them later.',
        confirmLabel: 'Archive item',
      });
      if (!ok) return;
    }
    try {
      await api.post(`items.php?action=${archived ? 'archive' : 'restore'}`, { itemId: item.ItemId });
      toast(archived ? `${item.Name} was archived.` : `${item.Name} was restored.`);
      CM.stock.refresh();
      CM.refreshBadge();
      load();
    } catch (e) {
      toast(e.message, 'error');
    }
  }

  body.addEventListener('click', (e) => {
    const menuBtn = e.target.closest('[data-row-menu]');
    if (menuBtn) {
      const item = rowsById.get(menuBtn.dataset.rowMenu);
      const archived = Number(item.IsArchived) === 1;
      CM.rowMenu(menuBtn, [
        { label: 'View details', icon: 'eye', onClick: () => { location.href = `/item.php?id=${item.ItemId}`; } },
        { label: 'Movement history', icon: 'history', onClick: () => { location.href = `/movements.php?itemId=${item.ItemId}&range=90`; } },
        { label: 'Edit details', icon: 'pencil', hidden: !CM.can.manageItems, onClick: () => editItem(item.ItemId) },
        { divider: true, hidden: !CM.can.manageItems },
        { label: 'Archive item', icon: 'archive', danger: true, hidden: !CM.can.manageItems || archived, onClick: () => archive(item, true) },
        { label: 'Restore item', icon: 'archive-restore', hidden: !CM.can.manageItems || !archived, onClick: () => archive(item, false) },
      ]);
      return;
    }
    if (e.target.closest('[data-add-item]')) window.ItemForm.open({ saved: load });
  });

  document.getElementById('btn-add-item')?.addEventListener('click', () => window.ItemForm.open({ saved: load }));
  document.addEventListener('stock:changed', load);

  initFilters().then(load);
})();
