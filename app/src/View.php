<?php

declare(strict_types=1);

namespace App;

/** Renders PHP templates from app/templates. */
final class View
{
    /**
     * Main navigation under the masthead: key => [label, icon, url, permission|null, short label].
     * The short label is used in the bottom bar on phones.
     */
    public const NAV = [
        'dashboard' => ['Dashboard', 'layout-dashboard', '/dashboard.php', null, 'Dashboard'],
        'items' => ['Inventory', 'package', '/items.php', null, 'Inventory'],
        'movements' => ['Stock movements', 'arrow-left-right', '/movements.php', null, 'Movements'],
        'suppliers' => ['Suppliers', 'truck', '/suppliers.php', null, 'Suppliers'],
        'categories' => ['Categories', 'tags', '/categories.php', null, 'Categories'],
        'users' => ['User accounts', 'users', '/users.php', 'users.manage', 'Users'],
    ];

    /**
     * Renders templates/pages/{$template}.php inside the app layout.
     *
     * @param array<string,mixed> $data title, active (nav key), scripts (list of js files), charts (bool)
     */
    public static function page(string $template, array $data = []): void
    {
        $data += ['title' => '', 'active' => '', 'scripts' => [], 'charts' => false, 'dialogs' => []];
        $data['user'] = Auth::user();
        $data['content'] = self::render('pages/' . $template, $data);
        echo self::render('layout', $data);
    }

    /** @param array<string,mixed> $vars */
    public static function render(string $template, array $vars = []): string
    {
        $file = dirname(__DIR__) . '/templates/' . $template . '.php';
        if (!is_file($file)) {
            throw new \RuntimeException("Template not found: {$template}");
        }
        extract($vars, EXTR_SKIP);
        ob_start();
        try {
            include $file;
            return (string) ob_get_clean();
        } catch (\Throwable $e) {
            ob_end_clean();
            throw $e;
        }
    }

    public static function initials(string $name): string
    {
        $parts = array_values(array_filter(preg_split('/\s+/u', trim($name)) ?: [], static fn ($w) => preg_match('/^[\p{L}\p{N}]/u', $w) === 1));
        $letters = '';
        foreach (array_slice($parts, 0, 2) as $part) {
            $letters .= mb_strtoupper(mb_substr($part, 0, 1));
        }
        return $letters !== '' ? $letters : '?';
    }
}
