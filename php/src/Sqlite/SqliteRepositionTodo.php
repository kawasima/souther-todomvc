<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\Position;
use Todo\Example\Todomvc\RepositionTodo;
use Todo\Example\Todomvc\Todo;

/** `repositionTodo`: sets the `order` and answers the todo as it now is. */
final class SqliteRepositionTodo extends RepositionTodo
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(Todo $todo, Position $order): Todo
    {
        $this->pdo->prepare('UPDATE todos SET todo_order = ? WHERE id = ?')
            ->execute([$order->value(), $todo->id()->value()]);
        return Todo::of($todo->id(), $todo->title(), $todo->completed(), $order)->getOrThrow();
    }
}
