<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\ReadTodos;
use Todo\Example\Todomvc\Todo;

/** `readTodos`: every row, by `order` and then by id. */
final class SqliteReadTodos extends ReadTodos
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    /** @return list<Todo> */
    public function apply(): array
    {
        $rows = $this->pdo->query('SELECT ' . Rows::COLUMNS . ' FROM todos ORDER BY todo_order, id')
            ->fetchAll(PDO::FETCH_ASSOC);
        return array_map(Rows::todo(...), $rows);
    }
}
