#!/usr/bin/env bash
# Walks every case of todo-backend's specs.js against $1 (the api root) with curl and jq.
set -u
root="$1"; pass=0; fail=0
check() { if [[ "$2" == "$3" ]]; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2] want [$3]"; fail=$((fail+1)); fi; }
J='-H Content-Type:application/json'
post() { curl -sf $J -X POST -d "$1" "$root"; }
patch() { curl -sf $J -X PATCH -d "$2" "$1"; }

# the pre-requisites
check "root responds to GET" "$(curl -s -o /dev/null -w '%{http_code}' "$root")" 200
check "CORS header on GET" "$(curl -sI "$root" | tr -d '\r' | rg -i '^access-control-allow-origin' | cut -d' ' -f2)" '*'
pre=$(curl -s -o /dev/null -w '%{http_code}' -X OPTIONS -H 'Origin: http://example.com' -H 'Access-Control-Request-Method: PATCH' -H 'Access-Control-Request-Headers: content-type' "$root/1")
check "CORS preflight status 2xx" "${pre:0:1}" 2
check "CORS preflight allows content-type" "$(curl -sI -X OPTIONS -H 'Access-Control-Request-Headers: content-type' "$root" | tr -d '\r' | rg -i '^access-control-allow-headers' | cut -d' ' -f2)" content-type
check "root responds to POST with the todo" "$(post '{"title":"a todo"}' | jq -r .title)" "a todo"
check "root responds successfully to DELETE" "$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$root" | cut -c1)" 2
curl -sf -X DELETE "$root"; check "after DELETE, GET is []" "$(curl -s "$root")" "[]"

# storing new todos by posting to the root url
curl -sf -X DELETE "$root"; post '{"title":"walk the dog"}' >/dev/null
l=$(curl -s "$root"); check "adds a new todo (length 1)" "$(jq length <<<"$l")" 1; check "adds a new todo (title)" "$(jq -r '.[0].title' <<<"$l")" "walk the dog"
curl -sf -X DELETE "$root"; t=$(post '{"title":"blah"}')
check "new todo not completed (POST)" "$(jq .completed <<<"$t")" false
check "new todo not completed (GET)" "$(curl -s "$root" | jq '.[0].completed')" false
check "new todo has url string (POST)" "$(jq -r '.url|type' <<<"$t")" string
check "new todo has url string (GET)" "$(curl -s "$root" | jq -r '.[0].url|type')" string
curl -sf -X DELETE "$root"; u=$(post '{"title":"my todo"}' | jq -r .url)
check "url returns the todo" "$(curl -s "$u" | jq -r .title)" "my todo"

# working with an existing todo
curl -sf -X DELETE "$root"; post '{"title":"todo the first"}' >/dev/null; post '{"title":"todo the second"}' >/dev/null
l=$(curl -s "$root"); check "list has two" "$(jq length <<<"$l")" 2
check "navigate list -> todo via url" "$(curl -s "$(jq -r '.[0].url' <<<"$l")" | jq -r 'has("title")')" true
curl -sf -X DELETE "$root"; u=$(post '{"title":"initial title"}' | jq -r .url)
check "PATCH title" "$(patch "$u" '{"title":"bathe the cat"}' | jq -r .title)" "bathe the cat"
curl -sf -X DELETE "$root"; u=$(post '{"title":"blah"}' | jq -r .url)
check "PATCH completed" "$(patch "$u" '{"completed":true}' | jq .completed)" true
curl -sf -X DELETE "$root"; u=$(post '{"title":"blah"}' | jq -r .url)
p=$(patch "$u" '{"title":"changed title","completed":true}')
r=$(curl -s "$(jq -r .url <<<"$p")"); check "persisted on refetch" "$(jq -c '[.title,.completed]' <<<"$r")" '["changed title",true]'
l=$(curl -s "$root"); check "persisted in list" "$(jq -c '[length,.[0].title,.[0].completed]' <<<"$l")" '[1,"changed title",true]'
curl -sf -X DELETE "$root"; u=$(post '{"title":"blah"}' | jq -r .url)
curl -sf -X DELETE "$u"; check "DELETE todo url empties list" "$(curl -s "$root")" "[]"

# tracking todo order
check "create with order" "$(post '{"title":"blah","order":523}' | jq .order)" 523
u=$(post '{"title":"blah","order":10}' | jq -r .url)
p=$(patch "$u" '{"order":95}'); check "PATCH order" "$(jq .order <<<"$p")" 95
check "remembers order" "$(curl -s "$(jq -r .url <<<"$p")" | jq .order)" 95

echo "passed $pass, failed $fail"
