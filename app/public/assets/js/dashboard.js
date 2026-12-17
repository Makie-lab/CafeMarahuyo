/* Dashboard: KPIs, stock-flow chart, stock health, alerts, breakdowns. */
(function () {
  'use strict';
  const { api, fmt, esc, icon, delta, toast } = window.CM;

  const COLORS = { ok: '#6B9A4F', low: '#D9A02E', out: '#C0472C', ink: '#29261F', prev: '#B8A98C' };
  const METRICS = {
    used: { label: 'Usage', key: 'UsedValue', prevKey: 'PrevUsedValue', verb: 'used', better: null },
    purchase: { label: 'Deliveries', key: 'PurchaseValue', prevKey: 'PrevPurchaseValue', verb: 'received', better: null },
    waste: { label: 'Waste', key: 'WasteValue', prevKey: 'PrevWasteValue', verb: 'written off', better: 'down' },
  };

  let trendRows = [];
  let trendChart = null;
  let healthChart = null;
  let categoryChart = null;

  const metric = CM.segmented(document.getElementById('trend-metric'), renderTrend);
  const compare = CM.segmented(document.getElementById('trend-compare'), renderTrend);
  const daysSelect = document.getElementById('trend-days');
  daysSelect.addEventListener('change', loadTrend);

  /* ── KPIs ──────────────────────────────────────────────────────── */
  function renderKpis(s) {
    const attention = Number(s.LowCount) + Number(s.OutCount);
    const kpis = [
      {
        href: '/items.php?sort=value&dir=desc', label: 'Inventory value', iconName: 'wallet',
        value: fmt.money(s.StockValue), foot: delta(s.StockValue, s.StockValue7dAgo, { suffix: 'vs 7 days ago' }),
      },
      {
        href: '/movements.php?type=OUT&reason=usage&range=7', label: 'Stock used · 7 days', iconName: 'trending-down',
        value: fmt.money(s.Used7d), foot: delta(s.Used7d, s.UsedPrev7d),
      },
      {
        href: '/movements.php?type=IN&reason=purchase&range=7', label: 'Deliveries · 7 days', iconName: 'truck',
        value: fmt.money(s.Purchases7d), foot: delta(s.Purchases7d, s.PurchasesPrev7d),
      },
      {
        href: '/movements.php?type=OUT&reason=waste&range=7', label: 'Waste · 7 days', iconName: 'trash-2',
        value: fmt.money(s.Waste7d), foot: delta(s.Waste7d, s.WastePrev7d, { better: 'down' }),
      },
      {
        href: '/items.php?status=low', label: 'Items to reorder', iconName: 'triangle-alert',
        value: `${fmt.number(attention)} <span class="muted" style="font-size:15px;font-weight:500">of ${fmt.number(s.ActiveItems)}</span>`,
        foot: `<span class="${Number(s.OutCount) ? 'text-red fw-600' : ''}">${fmt.number(s.OutCount)} out of stock</span> · <span class="${Number(s.ExpiryAlertItems) ? 'text-amber fw-600' : ''}">${fmt.number(s.ExpiryAlertItems)} expiring</span>`,
      },
    ];
    document.getElementById('kpis').innerHTML = kpis.map((k) => `
      <a class="kpi" href="${k.href}">
        <div class="kpi-label">${icon(k.iconName, 'icon-sm')} ${esc(k.label)}</div>
        <div class="kpi-value">${k.value}</div>
        <div class="kpi-foot">${k.foot}</div>
      </a>`).join('');

    const today = Number(s.TodayMovements);
    document.getElementById('dash-subtitle').textContent =
      today === 0 ? 'No stock movements yet today.' : `${fmt.number(today)} stock movement${today === 1 ? '' : 's'} recorded today.`;
  }

  /* ── Stock health donut ────────────────────────────────────────── */
  function renderHealth(s) {
    const parts = [
      { label: 'In stock', value: Number(s.OkCount), color: COLORS.ok, href: '/items.php?status=ok' },
      { label: 'Low stock', value: Number(s.LowCount), color: COLORS.low, href: '/items.php?status=low' },
      { label: 'Out of stock', value: Number(s.OutCount), color: COLORS.out, href: '/items.php?status=out' },
    ];
    const total = Number(s.ActiveItems) || 0;
    document.getElementById('health-total').textContent = fmt.number(total);
    document.getElementById('health-legend').innerHTML = parts.map((p) => `
      <li><span class="dot" style="background:${p.color}"></span>
        <a class="grow" href="${p.href}">${p.label}</a>
        <strong>${fmt.number(p.value)}</strong>
        <span class="muted" style="width:44px;text-align:right">${total ? Math.round((p.value / total) * 100) : 0}%</span></li>`).join('') +
      `<li><span class="dot" style="background:${COLORS.prev}"></span><a class="grow" href="/items.php?status=expiring">Expiring within 7 days</a><strong>${fmt.number(s.ExpiryAlertItems)}</strong><span style="width:44px"></span></li>`;

    const data = { labels: parts.map((p) => p.label), datasets: [{ data: parts.map((p) => p.value), backgroundColor: parts.map((p) => p.color), borderWidth: 0, hoverOffset: 4 }] };
    if (healthChart) { healthChart.data = data; healthChart.update(); return; }
    healthChart = new Chart(document.getElementById('health-chart'), {
      type: 'doughnut', data,
      options: { cutout: '74%', plugins: { tooltip: { callbacks: { label: (c) => ` ${c.label}: ${c.parsed} item${c.parsed === 1 ? '' : 's'}` } } } },
    });
  }

  /* ── Alerts ────────────────────────────────────────────────────── */
  function renderLow(rows) {
    document.getElementById('low-count').textContent = rows.length;
    const list = document.getElementById('low-list');
    if (!rows.length) {
      list.innerHTML = `<li class="empty compact">${icon('circle-check')}<strong>Everything is above its reorder level</strong><p>Items appear here when stock drops to the reorder level.</p></li>`;
      return;
    }
    list.innerHTML = rows.map((r) => {
      const cover = r.DaysOfCover === null || r.DaysOfCover === undefined ? 'no recent usage'
        : (Number(r.DaysOfCover) === 0 ? 'less than a day of stock left' : `about ${fmt.number(r.DaysOfCover)} day${Number(r.DaysOfCover) === 1 ? '' : 's'} of stock left`);
      const suggested = Math.max(0, Number(r.SuggestedOrderQty) || 0);
      return `<li class="list-item">
        ${CM.swatch(r.CategoryColor, CM.initials(r.Name))}
        <div class="grow">
          <a class="title cell-title" href="/item.php?id=${r.ItemId}">${esc(r.Name)}</a>
          <div class="sub"><span class="${r.StockStatus === 'out' ? 'text-red fw-600' : 'text-amber fw-600'}">${esc(fmt.qty(r.QuantityOnHand, r.Unit))} left</span> · reorder at ${fmt.number(r.ReorderLevel)} · ${esc(cover)}</div>
        </div>
        <button type="button" class="btn btn-secondary btn-sm" data-stock="in" data-item-id="${r.ItemId}" ${suggested ? `data-qty="${suggested}"` : ''} title="${suggested ? `Suggested order: ${suggested} ${esc(r.Unit)}` : 'Record a delivery'}">${icon('package-plus')} Restock</button>
      </li>`;
    }).join('');
  }

  function renderExpiring(rows) {
    document.getElementById('exp-count').textContent = rows.length;
    const list = document.getElementById('exp-list');
    if (!rows.length) {
      list.innerHTML = `<li class="empty compact">${icon('circle-check')}<strong>Nothing expires in the next 7 days</strong><p>Batches with an expiry date show up here a week ahead.</p></li>`;
      return;
    }
    list.innerHTML = rows.map((r) => {
      const days = Number(r.DaysLeft);
      const tone = days <= 0 ? 'waste' : '';
      const action = days <= 0
        ? `<button type="button" class="btn btn-ghost btn-sm" data-stock="out" data-item-id="${r.ItemId}" data-qty="${r.QuantityRemaining}" data-reason="expired">Write off</button>`
        : '';
      return `<li class="list-item">
        <span class="list-icon ${tone}">${icon(days <= 0 ? 'circle-alert' : 'hourglass')}</span>
        <div class="grow">
          <a class="title cell-title" href="/item.php?id=${r.ItemId}">${esc(r.ItemName)}</a>
          <div class="sub">${esc(fmt.qty(r.QuantityRemaining, r.Unit))} in this batch · worth ${fmt.money(r.Value)}</div>
        </div>
        ${CM.expiryBadge(r.ExpirationDate)}
        ${action}
      </li>`;
    }).join('');
  }

  /* ── Breakdown cards ───────────────────────────────────────────── */
  function renderCategories(rows) {
    const total = rows.reduce((sum, r) => sum + Number(r.StockValue), 0);
    document.getElementById('cat-total').textContent = fmt.moneyWhole(total);
    document.getElementById('cat-legend').innerHTML = rows.map((r) => `
      <li><span class="dot" style="background:${esc(r.Color)}"></span>
        <a class="grow" href="/items.php?categoryId=${r.CategoryId}">${esc(r.Name)}</a>
        <strong>${fmt.moneyWhole(r.StockValue)}</strong>
        <span class="muted" style="width:40px;text-align:right">${total ? Math.round((Number(r.StockValue) / total) * 100) : 0}%</span></li>`).join('');
    const data = { labels: rows.map((r) => r.Name), datasets: [{ data: rows.map((r) => Number(r.StockValue)), backgroundColor: rows.map((r) => r.Color), borderWidth: 0, hoverOffset: 4 }] };
    if (categoryChart) { categoryChart.data = data; categoryChart.update(); return; }
    categoryChart = new Chart(document.getElementById('category-chart'), {
      type: 'doughnut', data,
      options: { cutout: '72%', plugins: { tooltip: { callbacks: { label: (c) => ` ${c.label}: ${fmt.money(c.parsed)}` } } } },
    });
  }

  function renderTop(rows) {
    const box = document.getElementById('top-bars');
    if (!rows.length) {
      box.innerHTML = `<div class="empty compact">${icon('trending-down')}<strong>No usage recorded yet</strong><p>Record stock outs to see which items you use most.</p></div>`;
      return;
    }
    const max = Math.max(...rows.map((r) => Number(r.OutValue)), 1);
    box.innerHTML = rows.map((r) => `
      <div class="bar-row">
        <div class="bar-head"><a href="/item.php?id=${r.ItemId}">${esc(r.Name)}</a><span class="muted tabular">${fmt.moneyWhole(r.OutValue)} · ${esc(fmt.qty(r.OutQty, r.Unit))}</span></div>
        <div class="bar-track"><div class="bar-fill" style="width:${(Number(r.OutValue) / max) * 100}%;background:${esc(r.CategoryColor)}"></div></div>
      </div>`).join('');
  }

  function renderRecent(rows) {
    const list = document.getElementById('recent-list');
    if (!rows.length) {
      list.innerHTML = `<li class="empty compact">${icon('history')}<strong>No activity yet</strong></li>`;
      return;
    }
    list.innerHTML = rows.map((r) => {
      const isIn = r.MovementType === 'IN';
      const waste = CM.WASTE.includes(r.Reason);
      return `<li class="list-item">
        <span class="list-icon ${isIn ? 'in' : (waste ? 'waste' : 'out')}">${icon(isIn ? 'package-plus' : (waste ? 'trash-2' : 'package-minus'))}</span>
        <div class="grow">
          <div class="title"><span class="${isIn ? 'text-green' : ''} tabular">${isIn ? '+' : '−'}${esc(fmt.qty(r.Quantity, r.Unit))}</span> ${esc(r.ItemName)}</div>
          <div class="sub">${esc(CM.REASONS[r.Reason] || r.Reason)} · ${esc(r.UserName)} · ${esc(fmt.relative(r.MovementDate))}</div>
        </div>
      </li>`;
    }).join('');
  }

  /* ── Trend chart ───────────────────────────────────────────────── */
  async function loadTrend() {
    try {
      trendRows = await api.get('dashboard.php', { action: 'trend', days: daysSelect.value });
      renderTrend();
    } catch (e) {
      toast(e.message, 'error');
    }
  }

  function renderTrend() {
    if (!trendRows.length) return;
    const m = METRICS[metric.value] || METRICS.used;
    const comparing = compare.value === 'compare';
    const days = trendRows.length;
    const labels = trendRows.map((r) => fmt.shortDate(r.DayDate));
    const current = trendRows.map((r) => Number(r[m.key]));
    const previous = trendRows.map((r) => Number(r[m.prevKey]));
    const sum = (a) => a.reduce((x, y) => x + y, 0);

    document.getElementById('trend-current-label').textContent = `${fmt.shortDate(trendRows[0].DayDate)} – ${fmt.shortDate(trendRows[days - 1].DayDate)}`;
    document.getElementById('trend-prev-label').textContent = `${fmt.shortDate(trendRows[0].PrevDayDate)} – ${fmt.shortDate(trendRows[days - 1].PrevDayDate)}`;
    document.getElementById('trend-prev-legend').hidden = !comparing;
    document.getElementById('trend-total').innerHTML =
      `${fmt.money(sum(current))} ${esc(m.verb)} in the last ${days} days · ${delta(sum(current), sum(previous), { better: m.better, suffix: `vs the ${days} days before` })}`;

    const ctx = document.getElementById('trend-chart');
    const gradient = ctx.getContext('2d').createLinearGradient(0, 0, 0, 300);
    gradient.addColorStop(0, 'rgba(146,56,6,0.14)');
    gradient.addColorStop(1, 'rgba(146,56,6,0)');

    const datasets = [{
      label: 'This period', data: current, borderColor: COLORS.ink, backgroundColor: gradient, fill: true,
      borderWidth: 2, tension: 0.35, pointRadius: days <= 14 ? 3 : 0, pointHoverRadius: 5, pointBackgroundColor: COLORS.ink,
    }];
    if (comparing) {
      datasets.push({
        label: 'Previous period', data: previous, borderColor: COLORS.prev, borderDash: [5, 5], fill: false,
        borderWidth: 2, tension: 0.35, pointRadius: 0, pointHoverRadius: 4, pointBackgroundColor: COLORS.prev,
      });
    }
    const config = {
      type: 'line',
      data: { labels, datasets },
      options: {
        interaction: { mode: 'index', intersect: false },
        scales: {
          x: { grid: { display: false }, ticks: { maxRotation: 0, autoSkip: true, maxTicksLimit: 8 } },
          y: { beginAtZero: true, grid: { color: '#ECE5D5' }, border: { display: false }, ticks: { callback: (v) => fmt.moneyWhole(v) } },
        },
        plugins: {
          tooltip: {
            callbacks: {
              title: (items) => fmt.date(trendRows[items[0].dataIndex].DayDate),
              label: (c) => c.datasetIndex === 0
                ? ` ${m.label}: ${fmt.money(c.parsed.y)}`
                : ` ${fmt.shortDate(trendRows[c.dataIndex].PrevDayDate)}: ${fmt.money(c.parsed.y)}`,
            },
          },
        },
      },
    };
    if (trendChart) trendChart.destroy();
    trendChart = new Chart(ctx, config);
  }

  async function loadOverview() {
    try {
      const data = await api.get('dashboard.php', { action: 'overview' });
      renderKpis(data.summary);
      renderHealth(data.summary);
      renderLow(data.lowStock);
      renderExpiring(data.expiring);
      renderCategories(data.categories);
      renderTop(data.topUsed);
      renderRecent(data.recent);
    } catch (e) {
      toast(e.message, 'error');
    }
  }

  document.addEventListener('stock:changed', () => { loadOverview(); loadTrend(); });
  loadOverview();
  loadTrend();
})();
