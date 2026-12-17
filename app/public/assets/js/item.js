/* Item page: details, reorder insight, 30-day chart, batches and history. */
(function () {
  'use strict';
  const { api, fmt, esc, icon, toast } = window.CM;
  const page = document.getElementById('item-page');
  const itemId = Number(page.dataset.itemId);
  let item = null;
  let chart = null;

  function renderHeader(it) {
    document.title = `${it.Name} · Cafe Marahuyo Inventory`;
    document.getElementById('item-name').textContent = it.Name;
    document.getElementById('item-status').innerHTML = CM.statusPill(it.StockStatus, it.IsArchived);
    const updated = it.UpdatedByName ? ` by ${it.UpdatedByName}` : '';
    document.getElementById('item-meta').textContent = `${it.Sku} · ${it.CategoryName} · Last updated ${fmt.datetime(it.UpdatedAt)}${updated}`;
    const archived = Number(it.IsArchived) === 1;
    document.getElementById('item-archived-note').hidden = !archived;
    document.querySelectorAll('[data-item-scope]').forEach((b) => { b.hidden = archived; });
    const outBtn = document.querySelector('[data-stock="out"][data-item-scope]');
    if (outBtn) outBtn.disabled = Number(it.QuantityOnHand) <= 0;
    const menu = document.getElementById('item-menu');
    if (menu) {
      menu.querySelector('[data-action="archive"]').hidden = archived;
      menu.querySelector('[data-action="restore"]').hidden = !archived;
    }
    document.getElementById('history-link').href = `/movements.php?itemId=${it.ItemId}&range=90`;
  }

  function renderKpis(it) {
    const avg = Number(it.AvgDailyUsage);
    const expiringQty = Number(it.ExpiringQty) + Number(it.ExpiredQty);
    const cards = [
      { label: 'On hand', iconName: 'package', value: fmt.qty(it.QuantityOnHand, it.Unit), foot: `Reorder at ${fmt.qty(it.ReorderLevel, it.Unit)}` },
      { label: 'Stock value', iconName: 'wallet', value: fmt.money(it.StockValue), foot: `Last cost ${fmt.money(it.UnitCost)} per ${esc(it.Unit)}` },
      { label: 'Average use per day', iconName: 'trending-down', value: avg > 0 ? fmt.qty(avg, it.Unit) : '—', foot: `${fmt.qty(it.Used30d, it.Unit)} used in 30 days` },
      {
        label: 'Next expiry', iconName: 'hourglass', value: it.NextExpiry ? fmt.date(it.NextExpiry) : 'No expiry',
        foot: expiringQty > 0 ? `<span class="text-amber fw-600">${fmt.qty(expiringQty, it.Unit)} expires within 7 days</span>` : 'Nothing expiring this week',
      },
    ];
    document.getElementById('item-kpis').innerHTML = cards.map((k) => `
      <div class="kpi"><div class="kpi-label">${icon(k.iconName, 'icon-sm')} ${esc(k.label)}</div>
      <div class="kpi-value">${esc(k.value)}</div><div class="kpi-foot">${k.foot}</div></div>`).join('');
  }

  function renderDetails(it) {
    const rows = [
      ['SKU', esc(it.Sku)],
      ['Category', `<span class="dot" style="background:${esc(it.CategoryColor)};width:8px;height:8px;margin-right:6px"></span>${esc(it.CategoryName)}`],
      ['Main supplier', it.SupplierName ? esc(it.SupplierName) : '<span class="muted">None</span>'],
      ['Unit', esc(it.Unit)],
      ['Unit cost (latest)', fmt.money(it.UnitCost)],
      ['Reorder level', esc(fmt.qty(it.ReorderLevel, it.Unit))],
      ['Added', `${esc(fmt.date(it.CreatedAt))}${it.CreatedByName ? ` · ${esc(it.CreatedByName)}` : ''}`],
    ];
    if (it.Description) rows.push(['Description', esc(it.Description)]);
    document.getElementById('item-details').innerHTML = rows.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('');
  }

  function renderInsight(it) {
    const avg = Number(it.AvgDailyUsage);
    const suggested = Math.max(0, Number(it.SuggestedOrderQty) || 0);
    const low = it.StockStatus !== 'ok';
    const cover = it.DaysOfCover === null || it.DaysOfCover === undefined
      ? 'There was no usage in the last 30 days, so days of stock cannot be estimated yet.'
      : `At the current rate of ${fmt.qty(avg, it.Unit)} a day, the stock on hand lasts about <strong>${fmt.number(it.DaysOfCover)} day${Number(it.DaysOfCover) === 1 ? '' : 's'}</strong>.`;
    const archived = Number(it.IsArchived) === 1;
    document.getElementById('item-insight').innerHTML = `
      ${low ? `<div class="notice amber" style="margin-bottom:14px">${icon('triangle-alert')}<span>Stock is at or below the reorder level of ${esc(fmt.qty(it.ReorderLevel, it.Unit))}.</span></div>` : ''}
      <p class="text-2" style="font-size:13.5px">${cover}</p>
      ${low && suggested > 0 ? `
        <div class="stock-preview" style="margin-top:14px">
          <div><div class="label">Suggested order</div><div class="value">${esc(fmt.qty(suggested, it.Unit))}</div></div>
          <div></div>
          <div class="to">${archived ? '' : `<button type="button" class="btn btn-primary btn-sm" data-stock="in" data-item-scope data-qty="${suggested}">${icon('package-plus')} Record delivery</button>`}</div>
        </div>
        <p class="field-hint" style="margin-top:8px">Brings stock to about two weeks of usage, or twice the reorder level.</p>` : ''}`;
  }

  function renderChart(daily) {
    const labels = daily.map((d) => fmt.shortDate(d.DayDate));
    const data = {
      labels,
      datasets: [
        { label: 'Stock in', data: daily.map((d) => Number(d.InQty)), backgroundColor: '#6B9A4F', borderRadius: 3, maxBarThickness: 14 },
        { label: 'Stock out', data: daily.map((d) => Number(d.OutQty)), backgroundColor: '#29261F', borderRadius: 3, maxBarThickness: 14 },
      ],
    };
    if (chart) { chart.data = data; chart.update(); return; }
    chart = new Chart(document.getElementById('item-chart'), {
      type: 'bar', data,
      options: {
        interaction: { mode: 'index', intersect: false },
        scales: {
          x: { grid: { display: false }, ticks: { maxRotation: 0, autoSkip: true, maxTicksLimit: 8 } },
          y: { beginAtZero: true, grid: { color: '#ECE5D5' }, border: { display: false }, ticks: { precision: 0 } },
        },
        plugins: { tooltip: { callbacks: { label: (c) => ` ${c.dataset.label}: ${fmt.qty(c.parsed.y, item?.Unit)}` } } },
      },
    });
  }

  function renderBatches(batches, it) {
    document.getElementById('batch-count').textContent = batches.length;
    const tbody = document.getElementById('batch-body');
    if (!batches.length) {
      tbody.innerHTML = CM.emptyRow(5, { iconName: 'layers', title: 'No stock on hand', text: 'Batches appear here after a stock in.' });
      return;
    }
    tbody.innerHTML = batches.map((b, i) => `
      <tr>
        <td><div class="cell-title">${esc(fmt.date(b.ReceivedAt))}</div>${i === 0 ? '<div class="cell-sub">Used next</div>' : ''}</td>
        <td class="hide-sm"><div>${b.SupplierName ? esc(b.SupplierName) : '<span class="muted">—</span>'}</div><div class="cell-sub">${esc(b.ReferenceNo || '')}</div></td>
        <td class="num tabular"><span class="qty">${fmt.number(b.QuantityRemaining)}</span><span class="muted"> / ${fmt.number(b.QuantityReceived)} ${esc(it.Unit)}</span></td>
        <td class="num hide-sm tabular">${fmt.money(b.UnitCost)}</td>
        <td>${CM.expiryBadge(b.ExpirationDate)}</td>
      </tr>`).join('');
  }

  function renderHistory(rows, it) {
    const list = document.getElementById('history-list');
    if (!rows.length) {
      list.innerHTML = `<li class="empty compact">${icon('history')}<strong>No movements yet</strong></li>`;
      return;
    }
    list.innerHTML = rows.map((m) => {
      const isIn = m.MovementType === 'IN';
      const extra = [m.ReferenceNo, m.Notes].filter(Boolean).map(esc).join(' · ');
      return `<li>
        <div class="log-head"><time>${esc(fmt.datetime(m.MovementDate))}</time><span>By ${esc(m.UserName)}</span></div>
        <p><strong class="${isIn ? 'text-green' : ''} tabular">${isIn ? '+' : '−'}${esc(fmt.qty(m.Quantity, it.Unit))}</strong>
          ${esc(CM.REASONS[m.Reason] || m.Reason)} · stock ${fmt.number(m.QuantityBefore)}${icon('arrow-right', 'arrow-inline')}${fmt.number(m.QuantityAfter)} · ${fmt.money(m.TotalCost)}${extra ? ` · ${extra}` : ''}</p>
      </li>`;
    }).join('');
  }

  async function load() {
    try {
      const data = await api.get('items.php', { action: 'get', id: itemId });
      item = data.item;
      renderHeader(item);
      renderKpis(item);
      renderDetails(item);
      renderInsight(item);
      renderChart(data.daily);
      renderBatches(data.batches, item);
      renderHistory(data.history, item);
    } catch (e) {
      if (e.status === 404) {
        page.innerHTML = `<div class="card" style="max-width:520px;margin:64px auto"><div class="empty">${icon('package-x')}<strong>Item not found</strong><p>It may have been removed.</p><a class="btn btn-primary" href="/items.php">Back to inventory</a></div></div>`;
      } else {
        toast(e.message, 'error');
      }
    }
  }

  document.getElementById('item-menu')?.addEventListener('click', async (e) => {
    const action = e.target.closest('[data-action]')?.dataset.action;
    if (!action || !item) return;
    CM.closeMenu();
    if (action === 'edit') {
      window.ItemForm.open({ item, saved: load });
      return;
    }
    const archiving = action === 'archive';
    if (archiving) {
      const ok = await CM.confirm({
        title: `Archive ${item.Name}?`,
        message: 'Archived items are hidden from the inventory list, pickers and totals. History is kept and you can restore it later.',
        confirmLabel: 'Archive item',
      });
      if (!ok) return;
    }
    try {
      await api.post(`items.php?action=${archiving ? 'archive' : 'restore'}`, { itemId });
      toast(archiving ? `${item.Name} was archived.` : `${item.Name} was restored.`);
      CM.stock.refresh();
      load();
    } catch (err) {
      toast(err.message, 'error');
    }
  });

  document.addEventListener('stock:changed', load);
  load();
})();
