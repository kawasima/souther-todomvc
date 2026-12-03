<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\SetCompleted;
use Todo\Example\Todomvc\Todo;

/** `SetCompleted`: sets `completed` to the value given, not a flip of the stored one, and answers the todo as it now is. */
final class SqliteSetCompleted extends SetCompleted
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(Todo $todo, bool $completed): Todo
    {
        $this->pdo->prepare('UPDATE todos SET completed = ? WHERE id = ?')
            ->execute([$completed ? 1 : 0, $todo->id()->value()]);
        return Todo::of($todo->id(), $todo->title(), $completed, $todo->order())->getOrThrow();
    }
}
