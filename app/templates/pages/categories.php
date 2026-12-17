<?php
/** @var array $user */
use App\Auth;

$canManage = Auth::can('catalog.manage', $user);
$colors = ['#7C4A2D', '#923806', '#B8742A', '#C9A227', '#5E7A3A', '#3F6B5A', '#4A6A82', '#7A4E6B', '#A8433A', '#6F6253'];
?>
<header class="page-head">
    <div>
        <h1>Categories</h1>
        <p class="page-sub">Groups used for filtering, reports and the dashboard charts.</p>
    </div>
    <div class="page-actions">
        <?php if ($canManage): ?>
            <button type="button" class="btn btn-primary" id="btn-add-category"><?= icon('plus') ?> Add category</button>
        <?php endif; ?>
    </div>
</header>

<section class="card">
    <div class="table-wrap">
        <table class="table table-flush stack-sm">
            <thead>
            <tr>
                <th>Category</th>
                <th class="num">Items</th>
                <th class="num">Stock value</th>
                <th class="hide-sm">Share of value</th>
                <th class="num hide-sm">Needs reorder</th>
                <th class="actions"><span class="sr-only">Actions</span></th>
            </tr>
            </thead>
            <tbody id="category-body"><tr><td colspan="6"><div class="loading"><div class="spinner"></div></div></td></tr></tbody>
        </table>
    </div>
</section>

<?php if ($canManage): ?>
<dialog class="modal modal-sm" id="dlg-category" aria-labelledby="dlg-category-title">
    <form class="modal-form" method="dialog" novalidate>
        <div class="modal-head">
            <div><h3 id="dlg-category-title">Add category</h3><p>The color is used in charts and item lists.</p></div>
            <button type="button" class="modal-close" data-close aria-label="Close"><?= icon('x') ?></button>
        </div>
        <div class="modal-body">
            <div class="form-alert" data-slot="alert"></div>
            <div class="field" data-field="name">
                <label for="cat-name">Name <span class="req">*</span></label>
                <input type="text" id="cat-name" name="name" class="input" maxlength="60" required>
                <div class="field-error"></div>
            </div>
            <div class="field" data-field="description">
                <label for="cat-desc">Description</label>
                <input type="text" id="cat-desc" name="description" class="input" maxlength="255">
                <div class="field-error"></div>
            </div>
            <div class="field" data-field="color">
                <span class="field-label">Color</span>
                <div class="swatches" data-slot="swatches">
                    <?php foreach ($colors as $c): ?>
                        <button type="button" class="swatch-btn" data-color="<?= e($c) ?>" style="background:<?= e($c) ?>" aria-label="Color <?= e($c) ?>"></button>
                    <?php endforeach; ?>
                </div>
                <input type="hidden" name="color" value="#7C4A2D">
                <div class="field-error"></div>
            </div>
        </div>
        <div class="modal-foot">
            <button type="button" class="btn btn-secondary" data-close>Cancel</button>
            <button type="submit" class="btn btn-primary">Save category</button>
        </div>
    </form>
</dialog>
<?php endif; ?>
