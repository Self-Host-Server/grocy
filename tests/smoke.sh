#!/bin/bash
# Starts throwaway copies of this repo and checks logins, permissions and isolation.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
fails=0
check() { if [[ $2 == $3 ]]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fails=$((fails + 1)); fi; }

# One folder per house, both named grocy, like two clones on one server.
house() {
  mkdir -p "$tmp/$1/grocy" && cd "$tmp/$1/grocy" || exit 1
  [ -f compose.yml ] || cp -r "$repo"/{compose.yml,compose.authentik.yml,init} .
}
setup() {
  house "$1"
  sed -e "s/^COMPOSE_PROJECT_NAME=.*/COMPOSE_PROJECT_NAME=smoke-$1/" -e "s/^GROCY_PORT=.*/GROCY_PORT=$2/" \
    -e "s/^PUID=.*/PUID=$(id -u)/" -e "s/^PGID=.*/PGID=$(id -g)/" "$repo/.env.example" >.env
}
authentik() {
  sed -i -e 's/^# COMPOSE_FILE=.*/COMPOSE_FILE=compose.yml:compose.authentik.yml:mock.yml/' -e 's/^AUTHENTIK_HOST=.*/AUTHENTIK_HOST=http:\/\/idp:8080/' \
    -e 's/^AUTHENTIK_CLIENT_ID=.*/AUTHENTIK_CLIENT_ID=grocy/' -e 's/^AUTHENTIK_CLIENT_SECRET=.*/AUTHENTIK_CLIENT_SECRET=s/' \
    -e "s/^OAUTH2_PROXY_COOKIE_SECRET=.*/OAUTH2_PROXY_COOKIE_SECRET=$(openssl rand -hex 16)/" \
    -e 's/^OAUTH2_PROXY_REDIRECT_URL=.*/OAUTH2_PROXY_REDIRECT_URL=http:\/\/oauth2-proxy:4180\/oauth2\/callback/' .env
  cat >mock.yml <<'Y'
services:
  idp:
    image: ghcr.io/navikt/mock-oauth2-server:latest
    environment: { SERVER_PORT: 8080, JSON_CONFIG: '{"interactiveLogin":true}' }
  oauth2-proxy:
    depends_on: { idp: { condition: service_started } }
    environment:
      OAUTH2_PROXY_COOKIE_SECURE: "false"
      OAUTH2_PROXY_OIDC_ISSUER_URL: http://idp:8080/grocy
Y
}
up() { docker compose up -d --wait "$@" >up.log 2>&1 || { echo "FAIL start in $PWD"; tail -5 up.log; fails=$((fails + 1)); }; }
# curl from inside the house's network, where the mock provider resolves
web() { docker compose exec -T grocy curl -s "$@"; }
code() { web -o /dev/null -w '%{http_code}' "$@"; }
B=http://oauth2-proxy:4180
sso() { # username -> cookie jar /tmp/<username>
  local jar=(-c "/tmp/$1" -b "/tmp/$1" -o /dev/null -w '%{redirect_url}') a r
  a=$(web "${jar[@]}" $B/stockoverview)
  r=$(web "${jar[@]}" --data-urlencode "username=hash-of-$1" --data-urlencode "claims={\"preferred_username\":\"$1\",\"email\":\"$1@example.com\"}" "$a")
  web "${jar[@]}" "$r" >/dev/null
  web "${jar[@]}" $B/stockoverview >/dev/null # Grocy creates the user on the first page
}
sql() { docker compose exec -T grocy php -r "foreach((new PDO('sqlite:/config/data/grocy.db'))->query(\"$1\") as \$r) echo \$r[0],' ';"; }
perms() { sql "select h.name from users u join user_permissions p on p.user_id=u.id join permission_hierarchy h on h.id=p.permission_id where u.username='$1' order by 1"; }
login() { curl -s -c jar -o /dev/null -w '%{redirect_url}' -d "username=$1&password=$2" "localhost:$3/login"; }
cleanup() {
  for d in "$tmp"/*/grocy; do (cd "$d" && docker compose down --remove-orphans >/dev/null 2>&1); done
  rm -rf "$tmp"
}
trap cleanup EXIT

setup a 19301
sed 's/^# COMPOSE_FILE/COMPOSE_FILE/' .env >blank.env
check "blank Authentik settings are refused" "$(docker compose --env-file blank.env config 2>&1)" "*set AUTHENTIK_HOST in .env*"
check "works without .env" "$(docker compose --env-file /dev/null config -q 2>&1)" ""
setup b 19302; authentik
(cd "$tmp/a/grocy" && up) & (up) & wait
[ -s "$tmp/a/grocy/config/data/grocy.db" ] && [ -s config/data/grocy.db ] || { echo "FAIL a house did not start"; exit 1; }

house a
check "own login: wrong password" "$(login admin wrong 19301)" "*invalid=true"
check "own login: admin/admin" "$(login admin admin 19301)" "http://localhost:19301/"
check "own login: faked username ignored" "$(curl -s -o /dev/null -w '%{http_code}' -H 'X-Forwarded-Preferred-Username: admin' localhost:19301/api/users)" 401
check "own login: no proxy" "$(docker compose ps --services)" grocy
login admin admin 19301 >/dev/null
check "rename admin" "$(curl -s -b jar -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: application/json' -d '{"username":"owner","first_name":"","last_name":"","password":"changed"}' localhost:19301/api/users/1)" 204
authentik; up
check "Authentik on: Grocy's port is closed" "$(docker compose port grocy 80 2>&1)" ":0"
sso owner; sso mom
check "renamed admin keeps ADMIN" "$(perms owner)" "ADMIN "
check "owner did not get a second account" "$(sql 'select count(*) from users')" "2 "
check "new user permissions" "$(perms mom)" "SHOPPINGLIST STOCK "
check "new user opens the stock page" "$(code -b /tmp/mom $B/stockoverview)" 200
check "new user adds to the shopping list" "$(code -b /tmp/mom -H 'Content-Type: application/json' -d '{"shopping_list_id":1,"note":"milk"}' $B/api/objects/shopping_list)" 200
check "new user cannot add products" "$(code -b /tmp/mom -H 'Content-Type: application/json' -d '{"name":"x","location_id":2,"qu_id_purchase":2,"qu_id_stock":2,"qu_id_consume":2,"qu_id_price":2}' $B/api/objects/products)" 403
check "new user cannot manage users" "$(code -b /tmp/mom -H 'Content-Type: application/json' -d '{"username":"y","password":"y"}' $B/api/users)" 403

for header in 'X-Forwarded-Preferred-Username: owner' 'X_Forwarded_Preferred_Username: owner'; do
  check "API off: faked page" "$(code -H "$header" $B/stockoverview)" 302
  check "API off: faked API" "$(code -H "$header" $B/api/users)" 302
done
web -b /tmp/owner -o /dev/null $B/manageapikeys/new
key=$(sql 'select api_key from api_keys'); key=${key% }
check "API off: key refused" "$(code -H "GROCY-API-KEY: $key" $B/api/users)" 302
sed -i 's/^# OAUTH2_PROXY_SKIP/OAUTH2_PROXY_SKIP/' .env; up
check "API on: key works" "$(code -H "GROCY-API-KEY: $key" $B/api/users)" 200
check "API on: bad key refused" "$(code -H 'GROCY-API-KEY: bad' $B/api/users)" 500
check "API on: browser session works" "$(code -b /tmp/mom $B/api/objects/locations)" 200
for header in 'X-Forwarded-Preferred-Username: owner' 'X_Forwarded_Preferred_Username: owner'; do
  check "API on: faked page" "$(code -H "$header" $B/stockoverview)" 302
  check "API on: faked API" "$(code -H "$header" $B/api/users)" 500
done

cookie=$(web -b /tmp/owner -o /dev/null -c - $B/stockoverview >/dev/null; docker compose exec -T grocy awk '/_oauth2_proxy/{printf "%s%s=%s",s,$6,$7;s="; "}' /tmp/owner)
check "house A cookie works in house A" "$(code -H "Cookie: $cookie" $B/stockoverview)" 200
house b
check "house A cookie refused in house B" "$(code -H "Cookie: $cookie" $B/stockoverview)" 302
check "house B has its own users" "$(sql 'select username from users')" "admin "

house a
docker compose down >/dev/null 2>&1
tar czf backup.tar.gz config && mv config config.old && tar xzf backup.tar.gz
sed -i '/^define(.GROCY_DEFAULT_PERMISSIONS/d' config/data/config.php # like a backup from before init/ existed
up; docker compose restart >/dev/null 2>&1; up
check "permissions line added once" "$(grep -c '^define(.GROCY_DEFAULT_PERMISSIONS' config/data/config.php)" 1
sso sis
check "new user after restore" "$(perms sis)" "SHOPPINGLIST STOCK "

sed -i 's/^COMPOSE_FILE/# COMPOSE_FILE/' .env; up --remove-orphans
check "back to own login" "$(login owner changed 19301)" "http://localhost:19301/"

[ $fails = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
