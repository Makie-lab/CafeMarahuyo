<?php
/**
 * App shell: masthead (date, café logo, search, account), navigation, main content, footer.
 * @var string $title @var string $active @var array $user @var string $content
 * @var list<string> $scripts @var bool $charts @var list<string> $dialogs
 */
use App\Auth;
use App\Csrf;
use App\View;

$canManageItems = Auth::can('items.manage', $user);
$canManageCatalog = Auth::can('catalog.manage', $user);
?><!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="csrf-token" content="<?= e(Csrf::token()) ?>">
    <meta name="icon-sprite" content="<?= e(asset('icons/sprite.svg')) ?>">
    <title><?= e($title) ?> · Cafe Marahuyo Inventory</title>
    <link rel="icon" href="<?= e(asset('img/favicon.svg')) ?>" type="image/svg+xml">
    <link rel="stylesheet" href="<?= e(asset('css/app.css')) ?>">
</head>
<body data-page="<?= e($active) ?>"
      data-role="<?= e($user['Role'] ?? '') ?>"
      data-can-manage-items="<?= $canManageItems ? '1' : '0' ?>"
      data-can-manage-catalog="<?= $canManageCatalog ? '1' : '0' ?>">
<a class="skip-link" href="#main">Skip to content</a>
<div class="app">
    <header class="masthead">
        <div class="masthead-top">
            <p class="masthead-meta"><?= e(date('l, j F Y')) ?><span> · Stock room</span></p>
            <a class="wordmark" href="/dashboard.php" aria-label="Cafe Marahuyo Inventory — Dashboard">
                <img class="wordmark-logo" src="<?= e(asset('img/logo-mark.png')) ?>" alt="" width="587" height="234">
                <span class="wordmark-sub">Inventory Management</span>
            </a>
            <div class="masthead-actions">
                <form class="masthead-search" method="get" action="/items.php" role="search">
                    <?= icon('search', 'icon-sm') ?>
                    <input type="search" name="search" placeholder="Search items" aria-label="Search items by name or SKU" autocomplete="off">
                </form>
                <button type="button" class="avatar" data-menu="user-menu" aria-haspopup="menu" aria-label="Account menu for <?= e($user['FullName']) ?>">
                    <?= e(View::initials($user['FullName'])) ?>
                </button>
            </div>
        </div>
        <nav class="nav" aria-label="Main navigation">
            <?php foreach (View::NAV as $key => [$label, $iconName, $url, $permission, $short]): ?>
                <?php if ($permission !== null && !Auth::can($permission, $user)) continue; ?>
                <a href="<?= e($url) ?>"
                   class="nav-link<?= $active === $key ? ' is-active' : '' ?>"
                   aria-label="<?= e($label) ?>"
                   <?= $active === $key ? 'aria-current="page"' : '' ?>
                   <?= $key === 'items' ? 'data-nav-badge="attention"' : '' ?>>
                    <?= icon($iconName) ?>
                    <span class="nav-label"><?= e($label) ?></span>
                    <span class="nav-label-short" aria-hidden="true"><?= e($short) ?></span>
                </a>
            <?php endforeach; ?>
        </nav>
    </header>

    <main class="main" id="main">
        <div class="container">
            <?= $content ?>
        </div>
    </main>

    <footer class="site-foot">
        <div class="site-foot-row">
            <span>Cafe Marahuyo · Inventory Management System</span>
            <span>Signed in as <?= e($user['FullName']) ?> · <?= e(Auth::roleLabel($user['Role'])) ?></span>
            <span>© <?= e(date('Y')) ?> Cafe Marahuyo</span>
        </div>
        <div class="site-foot-mark" aria-hidden="true">Cafe Marahuyo</div>
    </footer>
</div>

<div class="menu" id="user-menu" role="menu" hidden>
    <div class="menu-head">
        <strong><?= e($user['FullName']) ?></strong>
        <span>@<?= e($user['Username']) ?> · <?= e(Auth::roleLabel($user['Role'])) ?></span>
    </div>
    <button type="button" role="menuitem" data-action="change-password"><?= icon('key-round') ?> Change password</button>
    <form method="post" action="/logout.php">
        <input type="hidden" name="csrf" value="<?= e(Csrf::token()) ?>">
        <button type="submit" role="menuitem" class="danger"><?= icon('log-out') ?> Sign out</button>
    </form>
</div>

<?= View::render('partials/common-dialogs') ?>
<?php if (in_array('stock', $dialogs, true)): ?>
    <?= View::render('partials/stock-dialogs') ?>
<?php endif; ?>

<div class="toasts" id="toasts" role="status" aria-live="polite"></div>

<?php if ($charts): ?>
    <script src="<?= e(asset('vendor/chart.umd.min.js')) ?>"></script>
<?php endif; ?>
<script src="<?= e(asset('js/app.js')) ?>"></script>
<?php foreach ($scripts as $script): ?>
    <script src="<?= e(asset('js/' . $script)) ?>"></script>
<?php endforeach; ?>
</body>
</html>
