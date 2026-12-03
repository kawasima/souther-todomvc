<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\Position;
use Todo\Example\Todomvc\StoreTodo;
use Todo\Example\Todomvc\Title;
use Todo\Example\Todomvc\Todo;
use Todo\Example\Todomvc\TodoId;

/** `StoreTodo`: inserts a row, not completed, and answers it with the id SQLite handed out. */
final class SqliteStoreTodo extends StoreTodo
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(Title $title, Position $order): Todo
    {
        $this->pdo->prepare('INSERT INTO todos (title, completed, todo_order) VALUES (?, 0, ?)')
            ->execute([$title->value(), $order->value()]);
        $id = TodoId::of((int) $this->pdo->lastInsertId())->getOrThrow();
        return Todo::of($id, $title, false, $order)->getOrThrow();
    }
}
