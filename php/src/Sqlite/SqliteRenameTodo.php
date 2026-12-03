<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\Title;
use Todo\Example\Todomvc\RenameTodo;
use Todo\Example\Todomvc\Todo;

/** `RenameTodo`: sets the title and answers the todo as it now is. */
final class SqliteRenameTodo extends RenameTodo
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(Todo $todo, Title $title): Todo
    {
        $this->pdo->prepare('UPDATE todos SET title = ? WHERE id = ?')
            ->execute([$title->value(), $todo->id()->value()]);
        return Todo::of($todo->id(), $title, $todo->completed(), $todo->order())->getOrThrow();
    }
}
