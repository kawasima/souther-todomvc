<?php

declare(strict_types=1);

namespace App\Sqlite;

use Todo\Example\Todomvc\Todo;

/** A row of `todos` read back as a Todo through the model's own decoder, which checks every invariant again. */
final class Rows
{
    public const COLUMNS = 'id, title, completed, todo_order';

    /** @param array{id: int|string, title: string, completed: int|string, todo_order: int|string} $row */
    public static function todo(array $row): Todo
    {
        return Todo::decoder()->decode([
            'id' => (int) $row['id'],
            'title' => $row['title'],
            'completed' => (bool) $row['completed'],
            'order' => (int) $row['todo_order'],
        ])->getOrThrow();
    }
}
