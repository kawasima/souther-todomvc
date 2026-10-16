#!/usr/bin/env bash
# Runs each case of todo-backend's specs.js against a running server with curl, in the spec's order.
# Usage: bin/check.sh [root]   (default http://localhost:8080/todos)
set -euo pipefail

root="${1:-http://localhost:8080/todos}"
failed=0

check() { # name, actual, expected
    if [[ "$2" == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1: got [$2], want [$3]"; failed=1; fi
}
post() { curl -sf -X POST "$root" -H 'Content-Type: application/json' -d "$1"; }
patch() { curl -sf -X PATCH "$1" -H 'Content-Type: application/json' -d "$2"; }
reset() { curl -sf -o /dev/null -X DELETE "$root"; }

# the pre-requisites
check "root responds to a GET, with CORS" \
    "$(curl -s -o /dev/null -D - -H 'Origin: http://example.com' "$root" | tr -d '\r' | grep -ci '^access-control-allow-origin: \*$')" 1
check "root answers a POST with the todo posted" "$(post '{"title":"a todo"}' | jq -r .title)" "a todo"
check "root responds successfully to a DELETE" "$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$root" | cut -c1)" 2
check "after a DELETE, GET answers []" "$(reset; curl -sf "$root" | jq -c .)" "[]"

# storing new todos by posting to the root url
reset; post '{"title":"walk the dog"}' >/dev/null
check "a posted todo is in the list" "$(curl -sf "$root" | jq -c '[length, .[0].title]')" '[1,"walk the dog"]'
reset
check "a new todo is not completed" "$(post '{"title":"blah"}' | jq .completed),$(curl -sf "$root" | jq '.[0].completed')" "false,false"
reset
check "each new todo has a url" "$(post '{"title":"blah"}' | jq -r '.url|type'),$(curl -sf "$root" | jq -r '.[0].url|type')" "string,string"
check "a new todo's url returns it" "$(curl -sf "$(post '{"title":"my todo"}' | jq -r .url)" | jq -r .title)" "my todo"

# working with an existing todo
reset; post '{"title":"todo the first"}' >/dev/null; post '{"title":"todo the second"}' >/dev/null
first="$(curl -sf "$root" | jq -r '.[0].url')"
check "navigate from the list to a todo by its url" "$(curl -sf "$root" | jq length),$(curl -sf "$first" | jq -r 'has("title")')" "2,true"
reset; url="$(post '{"title":"initial title"}' | jq -r .url)"
check "PATCH changes the title" "$(patch "$url" '{"title":"bathe the cat"}' | jq -r .title)" "bathe the cat"
reset; url="$(post '{"title":"blah"}' | jq -r .url)"
check "PATCH changes completedness" "$(patch "$url" '{"completed":true}' | jq .completed)" "true"
reset; url="$(post '{"title":"blah"}' | jq -r .url)"
patch "$url" '{"title":"changed title","completed":true}' >/dev/null
check "PATCHed changes persist (by url)" "$(curl -sf "$url" | jq -c '[.title, .completed]')" '["changed title",true]'
check "PATCHed changes persist (in list)" "$(curl -sf "$root" | jq -c '[length, .[0].title, .[0].completed]')" '[1,"changed title",true]'
reset; url="$(post '{"title":"blah"}' | jq -r .url)"
curl -sf -o /dev/null -X DELETE "$url"
check "DELETE on a todo's url removes it" "$(curl -sf "$root" | jq -c .)" "[]"

# tracking todo order
check "a todo is created with an order" "$(post '{"title":"blah","order":523}' | jq .order)" "523"
url="$(post '{"title":"blah","order":10}' | jq -r .url)"
check "PATCH changes the order" "$(patch "$url" '{"order":95}' | jq .order)" "95"
check "a changed order is remembered" "$(curl -sf "$url" | jq .order)" "95"

# CORS preflight, as a browser sends it before a PATCH or DELETE
preflight="$(curl -s -o /dev/null -D - -X OPTIONS "$url" -H 'Origin: http://example.com' \
    -H 'Access-Control-Request-Method: PATCH' -H 'Access-Control-Request-Headers: content-type' | tr -d '\r')"
check "preflight allows any origin" "$(grep -ci '^access-control-allow-origin: \*$' <<<"$preflight")" 1
check "preflight allows PATCH" "$(grep -i '^access-control-allow-methods:' <<<"$preflight" | grep -ci -e patch -e '\*')" 1
check "preflight allows Content-Type" "$(grep -i '^access-control-allow-headers:' <<<"$preflight" | grep -ci -e content-type -e '\*')" 1

exit "$failed"
