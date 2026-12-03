<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\DeleteAllTodos;
use Todo\Example\Todomvc\Removed;

/** `DeleteAllTodos`: deletes every row, completed or not. */
final class SqliteDeleteAllTodos extends DeleteAllTodos
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(): Removed
    {
        $this->pdo->exec('DELETE FROM todos');
        return Removed::of()->getOrThrow();
    }
}
