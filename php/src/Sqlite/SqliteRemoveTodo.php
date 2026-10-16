<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\RemoveTodo;
use Todo\Example\Todomvc\Removed;
use Todo\Example\Todomvc\Todo;

/** `removeTodo`: deletes the todo's row. */
final class SqliteRemoveTodo extends RemoveTodo
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(Todo $todo): Removed
    {
        $this->pdo->prepare('DELETE FROM todos WHERE id = ?')->execute([$todo->id()->value()]);
        return Removed::of()->getOrThrow();
    }
}
