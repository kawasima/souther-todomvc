<?php

declare(strict_types=1);

namespace App\Sqlite;

use PDO;
use Todo\Example\Todomvc\FindTodo;
use Todo\Example\Todomvc\Todo;
use Todo\Example\Todomvc\TodoId;
use Todo\Example\Todomvc\TodoNotFound;

/** `FindTodo`: the row with the id, or the model's `TodoNotFound`. */
final class SqliteFindTodo extends FindTodo
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function apply(TodoId $id): Todo|TodoNotFound
    {
        $select = $this->pdo->prepare('SELECT ' . Rows::COLUMNS . ' FROM todos WHERE id = ?');
        $select->execute([$id->value()]);
        $row = $select->fetch(PDO::FETCH_ASSOC);
        return $row === false ? TodoNotFound::of()->getOrThrow() : Rows::todo($row);
    }
}
