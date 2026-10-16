<?php

declare(strict_types=1);

// php -d ffi.enable=1 -S localhost:8080 public/index.php

require __DIR__ . '/../vendor/autoload.php';

use App\Http\Request;
use App\TodoApp;
use Todo\Binding;

$database = getenv('TODO_DATABASE') ?: __DIR__ . '/../build/todos.sqlite';

TodoApp::create(Binding::load(TodoApp::library()), new \PDO('sqlite:' . $database))
    ->handle(Request::fromGlobals())
    ->send();
