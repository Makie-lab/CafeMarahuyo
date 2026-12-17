/* Suppliers: list, search, add / edit, delete. */
(function () {
  'use strict';
  const { api, fmt, esc, icon, toast, forms } = window.CM;
  const tbody = document.getElementById('supplier-body');
  const foot = document.getElementById('supplier-foot');
  const searchInput = document.getElementById('search-input');
  const dlg = document.getElementById('dlg-supplier');
  let rows = [];
  let filter = 'all';
  let editing = null;
  let activeSeg = null;

  const tabs = CM.segmented(document.getElementById('supplier-tabs'), (v) => { filter = v; render(); });
  tabs.set(filter);

  function render() {
    const visible = rows.filter((r) => filter === 'all' || (filter === 'active' ? Number(r.IsActive) === 1 : Number(r.IsActive) === 0));
    foot.innerHTML = `<span>${fmt.number(visible.length)} of ${fmt.number(rows.length)} suppliers</span>`;
    if (!visible.length) {
      tbody.innerHTML = CM.emptyRow(7, rows.length
        ? { iconName: 'search', title: 'No suppliers match', text: 'Try another search or status.' }
        : { iconName: 'truck', title: 'No suppliers yet', text: 'Add the businesses you buy stock from.' });
      return;
    }
    tbody.innerHTML = visible.map((r) => {
      const contact = [r.Phone ? `<div class="nowrap">${esc(r.Phone)}</div>` : '', r.Email ? `<div class="cell-sub"><a href="mailto:${esc(r.Email)}">${esc(r.Email)}</a></div>` : ''].join('');
      const actions = CM.can.manageCatalog
        ? `<button type="button" class="btn btn-ghost btn-icon btn-sm" data-row-menu="${r.SupplierId}" aria-label="Actions for ${esc(r.Name)}">${icon('ellipsis')}</button>`
        : '';
      return `<tr>
        <td class="cell-primary"><div class="cell-item">${CM.swatch('#662817', CM.initials(r.Name))}
          <div><div class="cell-title">${esc(r.Name)}</div><div class="cell-sub">${esc(r.ContactPerson || 'No contact person')}${r.Address ? ` · ${esc(r.Address)}` : ''}</div></div></div></td>
        <td class="hide-sm">${contact || '<span class="muted">—</span>'}</td>
        <td class="num tabular" data-label="Items"><a href="/items.php?supplierId=${r.SupplierId}">${fmt.number(r.ItemCount)}</a></td>
        <td class="hide-md" data-label="Last delivery">${r.LastDeliveryAt ? esc(fmt.date(r.LastDeliveryAt)) : '<span class="muted">Never</span>'}</td>
        <td class="num hide-md tabular" data-label="Purchases (30 days)">${fmt.money(r.Purchases30d)}</td>
        <td>${Number(r.IsActive) === 1 ? '<span class="pill pill-green">Active</span>' : '<span class="pill">Inactive</span>'}</td>
        <td class="actions">${actions}</td>
      </tr>`;
    }).join('');
  }

  async function load() {
    try {
      rows = await api.get('suppliers.php', { action: 'list', search: searchInput.value.trim() });
      render();
    } catch (e) {
      tbody.innerHTML = CM.emptyRow(7, { iconName: 'circle-alert', title: 'Could not load suppliers', text: e.message });
    }
  }

  function open(supplier = null) {
    if (!dlg) return;
    editing = supplier;
    const form = dlg.querySelector('form');
    form.reset();
    forms.clearErrors(form);
    activeSeg ??= CM.segmented(form.querySelector('[data-slot="active"]'));
    dlg.querySelector('#dlg-supplier-title').textContent = supplier ? 'Edit supplier' : 'Add supplier';
    if (supplier) {
      forms.fill(form, { name: supplier.Name, contactPerson: supplier.ContactPerson, phone: supplier.Phone, email: supplier.Email, address: supplier.Address });
    }
    activeSeg.set(supplier ? String(Number(supplier.IsActive)) : '1');
    dlg.showModal();
    form.elements.name.focus();
  }

  dlg?.querySelector('form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const form = e.currentTarget;
    const values = { ...forms.values(form), isActive: activeSeg.value === '1' };
    if (editing) values.supplierId = editing.SupplierId;
    try {
      await forms.submit(form.querySelector('button[type="submit"]'), () => api.post('suppliers.php?action=save', values));
      dlg.close();
      toast(editing ? `Saved ${values.name}.` : `Added ${values.name}.`);
      CM.lookups(true);
      load();
    } catch (err) {
      forms.showError(form, err);
    }
  });

  tbody.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-row-menu]');
    if (!btn) return;
    const s = rows.find((r) => String(r.SupplierId) === btn.dataset.rowMenu);
    CM.rowMenu(btn, [
      { label: 'Edit supplier', icon: 'pencil', onClick: () => open(s) },
      { label: 'View items', icon: 'package', onClick: () => { location.href = `/items.php?supplierId=${s.SupplierId}`; } },
      { divider: true },
      {
        label: 'Delete supplier', icon: 'trash-2', danger: true, onClick: async () => {
          const ok = await CM.confirm({ title: `Delete ${s.Name}?`, message: 'Only suppliers with no items or deliveries can be deleted. Otherwise mark the supplier inactive.', confirmLabel: 'Delete supplier' });
          if (!ok) return;
          try {
            await api.post('suppliers.php?action=delete', { supplierId: s.SupplierId });
            toast(`${s.Name} was deleted.`);
            CM.lookups(true);
            load();
          } catch (err) {
            toast(err.message, 'error');
          }
        },
      },
    ]);
  });

  document.getElementById('btn-add-supplier')?.addEventListener('click', () => open());
  document.getElementById('search-form').addEventListener('submit', (e) => { e.preventDefault(); load(); });
  searchInput.addEventListener('input', CM.debounce(load, 350));
  load();
})();
