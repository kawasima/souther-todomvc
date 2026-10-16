#!/usr/bin/env bash
# Runs every case of todo-backend's js/specs.js with curl against a running server, plus CORS
# preflight and the 400/404 answers. Usage: bin/check.sh [root], root defaulting to
# http://localhost:8080/todos. Needs curl and jq.
set -euo pipefail

root="${1:-http://localhost:8080/todos}"
failed=0
check() { # name, jq expression that must be true, json
    if jq -e "$2" <<< "$3" > /dev/null; then echo "ok   $1"; else echo "FAIL $1: $3"; failed=1; fi
}
json() { curl -sf -H 'Content-Type: application/json' "$@"; }

status=$(curl -s -o /dev/null -w '%{http_code}' -X OPTIONS -H 'Origin: http://example.com' \
    -H 'Access-Control-Request-Method: PATCH' -H 'Access-Control-Request-Headers: Content-Type' "$root")
headers=$(curl -s -D - -o /dev/null -X OPTIONS "$root" | tr -d '\r')
check "CORS preflight answers 2xx with allow-origin and allow-headers" \
    '.s < 300 and (.h | test("(?i)access-control-allow-origin: \\*")) and (.h | test("(?i)access-control-allow-headers:.*content-type"))' \
    "$(jq -n --arg h "$headers" --argjson s "$status" '{s:$s,h:$h}')"
headers=$(curl -s -D - -o /dev/null "$root" | tr -d '\r')
check "the api root responds to a GET with CORS headers" '.h | test("(?i)access-control-allow-origin: \\*")' "$(jq -n --arg h "$headers" '{h:$h}')"

check "the api root responds to a POST with the todo which was posted to it" \
    '.title == "a todo"' "$(json -X POST -d '{"title":"a todo"}' "$root")"
curl -sf -X DELETE "$root" > /dev/null && echo "ok   the api root responds successfully to a DELETE"
check "after a DELETE the api root responds to a GET with an empty array" '. == []' "$(json "$root")"

json -X DELETE "$root" > /dev/null
json -X POST -d '{"title":"walk the dog"}' "$root" > /dev/null
check "adds a new todo to the list of todos at the root url" \
    'length == 1 and .[0].title == "walk the dog"' "$(json "$root")"

json -X DELETE "$root" > /dev/null
created=$(json -X POST -d '{"title":"blah"}' "$root")
check "sets up a new todo as initially not completed (POST answer)" '.completed == false' "$created"
check "sets up a new todo as initially not completed (GET list)" '.[0].completed == false' "$(json "$root")"
check "each new todo has a url (POST answer)" '.url | type == "string"' "$created"
check "each new todo has a url (GET list)" '.[0].url | type == "string"' "$(json "$root")"
url=$(json -X POST -d '{"title":"my todo"}' "$root" | jq -r .url)
check "each new todo has a url, which returns a todo" '.title == "my todo"' "$(json "$url")"

json -X DELETE "$root" > /dev/null
json -X POST -d '{"title":"todo the first"}' "$root" > /dev/null
json -X POST -d '{"title":"todo the second"}' "$root" > /dev/null
list=$(json "$root")
check "two todos are listed" 'length == 2' "$list"
check "can navigate from a list of todos to an individual todo via urls" \
    'has("title")' "$(json "$(jq -r '.[0].url' <<< "$list")")"

json -X DELETE "$root" > /dev/null
url=$(json -X POST -d '{"title":"initial title"}' "$root" | jq -r .url)
check "can change the todo's title by PATCHing to the todo's url" \
    '.title == "bathe the cat"' "$(json -X PATCH -d '{"title":"bathe the cat"}' "$url")"
url=$(json -X POST -d '{"title":"blah"}' "$root" | jq -r .url)
check "can change the todo's completedness by PATCHing to the todo's url" \
    '.completed == true' "$(json -X PATCH -d '{"completed":true}' "$url")"

json -X DELETE "$root" > /dev/null
url=$(json -X POST -d '{"title":"blah"}' "$root" | jq -r .url)
patched=$(json -X PATCH -d '{"title":"changed title","completed":true}' "$url")
check "changes to a todo are persisted (re-fetching the todo)" \
    '.completed == true and .title == "changed title"' "$(json "$(jq -r .url <<< "$patched")")"
check "changes to a todo are persisted (re-fetching the list)" \
    'length == 1 and .[0].completed == true and .[0].title == "changed title"' "$(json "$root")"

json -X DELETE "$root" > /dev/null
url=$(json -X POST -d '{"title":"blah"}' "$root" | jq -r .url)
curl -sf -X DELETE "$url" > /dev/null
check "can delete a todo making a DELETE request to the todo's url" '. == []' "$(json "$root")"

check "can create a todo with an order field" \
    '.order == 523' "$(json -X POST -d '{"title":"blah","order":523}' "$root")"
url=$(json -X POST -d '{"title":"blah","order":10}' "$root" | jq -r .url)
patched=$(json -X PATCH -d '{"order":95}' "$url")
check "can PATCH a todo to change its order" '.order == 95' "$patched"
check "remembers changes to a todo's order" '.order == 95' "$(json "$(jq -r .url <<< "$patched")")"

# Outside specs.js: what the model refuses, and what is not there.
code() { curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' "$@"; }
check "an empty title is a 400" '. == 400' "$(code -X POST -d '{"title":""}' "$root")"
check "a 256-character title is a 400" '. == 400' \
    "$(code -X POST -d "{\"title\":\"$(printf 'x%.0s' {1..256})\"}" "$root")"
check "a missing title is a 400" '. == 400' "$(code -X POST -d '{"order":1}' "$root")"
check "PATCH with an empty title is a 400" '. == 400' "$(code -X PATCH -d '{"title":""}' "$url")"
check "an unknown todo is a 404" '. == 404' "$(code "$root/999999")"
check "id 0 is a 404 (TodoId >= 1)" '. == 404' "$(code "$root/0")"

json -X DELETE "$root" > /dev/null
json -X POST -d '{"title":"a"}' "$root" > /dev/null
id=$(json -X POST -d '{"title":"b"}' "$root" | jq -r .url)
json -X PATCH -d '{"completed":true}' "$id" > /dev/null
check "?filter=Active goes through visibleTodos" 'length == 1 and .[0].title == "a"' "$(json "$root?filter=Active")"
check "?filter=Completed goes through visibleTodos" 'length == 1 and .[0].title == "b"' "$(json "$root?filter=Completed")"
check "an unknown filter is a 400" '. == 400' "$(code "$root?filter=done")"
remaining=$(curl -s -D - -o /dev/null "$root" | tr -d '\r' | sed -n 's/^X-Remaining-Count: //Ip')
check "X-Remaining-Count comes from remainingCount" '. == 1' "$remaining"

exit $failed
