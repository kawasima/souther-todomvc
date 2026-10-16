<?php

declare(strict_types=1);

namespace App\Http;

use Raoh\Issues;

/** A status, headers, and a body that is JSON text where there is one. Every response carries CORS. */
final readonly class Response
{
    private const CORS = [
        'Access-Control-Allow-Origin' => '*',
        'Access-Control-Allow-Methods' => 'GET, POST, PATCH, DELETE, OPTIONS',
        'Access-Control-Allow-Headers' => 'Content-Type, Accept',
        'Access-Control-Expose-Headers' => 'X-Remaining-Count',
    ];

    /** @param array<string, string> $headers */
    private function __construct(public int $status, public ?string $body, public array $headers = [])
    {
    }

    /** @param array<string, string> $headers */
    public static function ok(string $json, array $headers = []): self
    {
        return new self(200, $json, $headers);
    }

    public static function created(string $json): self
    {
        return new self(201, $json);
    }

    public static function noContent(): self
    {
        return new self(204, null);
    }

    public static function notFound(): self
    {
        return new self(404, self::json(['error' => 'not_found']));
    }

    public static function methodNotAllowed(): self
    {
        return new self(405, self::json(['error' => 'method_not_allowed']));
    }

    /** raoh-php's issues, each with its path, as the binding's decoders answered them. */
    public static function badRequest(Issues $issues): self
    {
        return new self(400, self::json([
            'issues' => array_map(
                static fn (array $issue): array => ['meta' => (object) $issue['meta']] + $issue,
                $issues->toJsonList()),
        ]));
    }

    public static function json(mixed $body): string
    {
        return json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    }

    public function send(): void
    {
        http_response_code($this->status);
        foreach (self::CORS + $this->headers as $name => $value) {
            header("$name: $value");
        }
        if ($this->body !== null) {
            header('Content-Type: application/json');
            echo $this->body;
        }
    }
}
