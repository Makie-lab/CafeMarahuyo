<?php /** @var array $user */ ?>
<header class="page-head page-hero">
    <div>
        <p class="eyebrow">Good day, <?= e($user['FullName']) ?></p>
        <h1>Dashboard</h1>
        <p class="page-sub" id="dash-subtitle">Here is what is happening in the stock room.</p>
    </div>
    <div class="page-actions">
        <button type="button" class="btn btn-cream" data-stock="in"><?= icon('package-plus') ?> Stock in</button>
        <button type="button" class="btn btn-outline-light" data-stock="out"><?= icon('package-minus') ?> Stock out</button>
        <a class="btn btn-outline-light" href="/api/export.php?type=inventory"><?= icon('download') ?> Export inventory</a>
    </div>
</header>

<section class="kpis" id="kpis" aria-label="Key figures">
    <?php for ($i = 0; $i < 5; $i++): ?>
        <div class="kpi"><span class="skeleton" style="width:60%"></span><span class="skeleton" style="width:80%;height:24px;margin-top:12px"></span></div>
    <?php endfor; ?>
</section>

<div class="grid grid-main">
    <section class="card" aria-labelledby="trend-title">
        <div class="card-head">
            <h2 id="trend-title">Stock flow</h2>
            <div class="toolbar-group">
                <div class="segmented" id="trend-metric" role="tablist" aria-label="Metric">
                    <button type="button" data-value="used" class="is-active">Usage</button>
                    <button type="button" data-value="purchase">Deliveries</button>
                    <button type="button" data-value="waste">Waste</button>
                </div>
                <select class="select select-auto" id="trend-days" aria-label="Period">
                    <option value="7">Last 7 days</option>
                    <option value="14">Last 14 days</option>
                    <option value="30" selected>Last 30 days</option>
                    <option value="90">Last 90 days</option>
                </select>
            </div>
        </div>
        <div class="card-body">
            <div class="toolbar-group" style="justify-content:space-between;margin-bottom:12px">
                <div class="chart-legend">
                    <span><i></i> <span id="trend-current-label">This period</span></span>
                    <span id="trend-prev-legend"><i class="dashed"></i> <span id="trend-prev-label">Previous period</span></span>
                </div>
                <div class="segmented" id="trend-compare" aria-label="Comparison">
                    <button type="button" data-value="actual">Actuals</button>
                    <button type="button" data-value="compare" class="is-active">Compare periods</button>
                </div>
            </div>
            <div class="chart-box"><canvas id="trend-chart" aria-label="Stock flow chart" role="img"></canvas></div>
            <p class="muted" style="margin-top:10px;font-size:12.5px" id="trend-total"></p>
        </div>
    </section>

    <section class="card" aria-labelledby="health-title">
        <div class="card-head">
            <h2 id="health-title">Stock health</h2>
            <a class="card-link" href="/items.php?status=low">Review <?= icon('chevron-right', 'icon-sm') ?></a>
        </div>
        <div class="card-body">
            <div class="donut-box" style="height:190px;margin-bottom:18px">
                <canvas id="health-chart" aria-label="Stock health chart" role="img"></canvas>
                <div class="donut-center"><div><strong id="health-total">—</strong><span>active items</span></div></div>
            </div>
            <ul class="legend" id="health-legend"></ul>
        </div>
    </section>
</div>

<div class="grid grid-2">
    <section class="card card-butter" aria-labelledby="low-title">
        <div class="card-head">
            <h2 id="low-title">Reorder soon <span class="count-chip red" id="low-count">0</span></h2>
            <a class="card-link" href="/items.php?status=low">All low stock <?= icon('chevron-right', 'icon-sm') ?></a>
        </div>
        <div class="card-body" style="padding:8px 0 4px">
            <ul class="list" id="low-list"><li class="loading"><div class="spinner"></div></li></ul>
        </div>
    </section>

    <section class="card card-band" aria-labelledby="exp-title">
        <div class="card-head">
            <h2 id="exp-title">Expiring within 7 days <span class="count-chip amber" id="exp-count">0</span></h2>
            <a class="card-link" href="/items.php?status=expiring">All expiring <?= icon('chevron-right', 'icon-sm') ?></a>
        </div>
        <div class="card-body" style="padding:8px 0 4px">
            <ul class="list" id="exp-list"><li class="loading"><div class="spinner"></div></li></ul>
        </div>
    </section>
</div>

<div class="grid grid-3">
    <section class="card" aria-labelledby="cat-title">
        <div class="card-head"><h2 id="cat-title">Value by category</h2></div>
        <div class="card-body">
            <div class="donut-box" style="height:180px;margin-bottom:16px">
                <canvas id="category-chart" aria-label="Inventory value by category" role="img"></canvas>
                <div class="donut-center"><div><strong id="cat-total">—</strong><span>total value</span></div></div>
            </div>
            <ul class="legend" id="cat-legend"></ul>
        </div>
    </section>

    <section class="card" aria-labelledby="top-title">
        <div class="card-head">
            <h2 id="top-title">Most used items</h2>
            <span class="hint">Last 30 days, by cost</span>
        </div>
        <div class="card-body"><div class="bars" id="top-bars"></div></div>
    </section>

    <section class="card" aria-labelledby="recent-title">
        <div class="card-head">
            <h2 id="recent-title">Recent activity</h2>
            <a class="card-link" href="/movements.php">View all <?= icon('chevron-right', 'icon-sm') ?></a>
        </div>
        <div class="card-body" style="padding:8px 0 4px"><ul class="list" id="recent-list"></ul></div>
    </section>
</div>
