<?php
/** @var ?string $error @var ?string $notice @var string $username @var string $next */
use App\Csrf;
?><!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Sign in · Cafe Marahuyo Inventory</title>
    <link rel="icon" href="<?= e(asset('img/favicon.svg')) ?>" type="image/svg+xml">
    <link rel="stylesheet" href="<?= e(asset('css/app.css')) ?>">
</head>
<body>
<main class="auth">
    <section class="auth-hero">
        <p class="auth-eyebrow">Stock room · Inventory Management System</p>
        <h1 class="auth-title"><img src="<?= e(asset('img/logo-cream.png')) ?>" alt="Cafe Marahuyo, flavors of comfort" width="587" height="277"></h1>
        <p class="auth-tagline">Every delivery, every batch and every stock out of the café, kept in one record.</p>
        <ul class="auth-points">
            <li><?= icon('calendar-clock') ?><div><strong>First expired, first out</strong><span>Stock outs always take the batch that expires first.</span></div></li>
            <li><?= icon('triangle-alert') ?><div><strong>Reorder on time</strong><span>Low stock and expiring batches show on the dashboard.</span></div></li>
            <li><?= icon('history') ?><div><strong>Every movement logged</strong><span>Each stock in and stock out keeps who, when and why.</span></div></li>
        </ul>
        <div class="auth-mark" aria-hidden="true">Marahuyo</div>
    </section>

    <section class="auth-panel">
        <div class="auth-card">
            <h2 class="auth-heading">Sign in</h2>
            <p class="auth-lead">Enter your username and password to continue.</p>

            <?php if ($notice): ?>
                <div class="notice"><?= icon('info') ?><span><?= e($notice) ?></span></div>
            <?php endif; ?>
            <?php if ($error): ?>
                <div class="notice red" role="alert"><?= icon('circle-alert') ?><span><?= e($error) ?></span></div>
            <?php endif; ?>

            <form method="post" action="/login.php" novalidate>
                <input type="hidden" name="csrf" value="<?= e(Csrf::token()) ?>">
                <input type="hidden" name="next" value="<?= e($next) ?>">
                <div class="field">
                    <label for="username">Username</label>
                    <input type="text" id="username" name="username" class="input" value="<?= e($username) ?>"
                           autocomplete="username" autocapitalize="none" spellcheck="false" required <?= $username === '' ? 'autofocus' : '' ?>>
                </div>
                <div class="field">
                    <label for="password">Password</label>
                    <div class="password-wrap">
                        <input type="password" id="password" name="password" class="input" autocomplete="current-password" required <?= $username !== '' ? 'autofocus' : '' ?>>
                        <button type="button" class="password-toggle" data-toggle-password="password" aria-label="Show password"><?= icon('eye', 'icon-sm') ?></button>
                    </div>
                </div>
                <button type="submit" class="btn btn-primary btn-block auth-submit">Sign in</button>
            </form>

            <p class="auth-help">Forgot your password? Ask your administrator.</p>
        </div>
    </section>
</main>
<script src="<?= e(asset('js/login.js')) ?>"></script>
</body>
</html>
