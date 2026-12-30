# Grocy for any house: design and plan

**Goal:** one copy of this repo runs Grocy for one house, and a different house only needs a different `.env`.

## Decisions

1. **One clone per house.** Each has its own `.env`, `config/`, port, address and stock.
2. **Grocy's own login is the default.** `compose.yml` runs with no `.env` at all.
3. **Authentik is a second Compose file**, turned on by one `COMPOSE_FILE` line in `.env`. The same file unpublishes Grocy's port, so trusting the username header and exposing the port can never be on together.
4. **New users get `STOCK,SHOPPINGLIST`, not admin.** Grocy needs a list and environment variables are text, so `init/new-user-permissions` converts it at start. If that script is skipped, new users get no permissions.
5. **API access through Authentik is off** until `OAUTH2_PROXY_SKIP_AUTH_ROUTES` is set. It still needs a Grocy API key.
6. **Admin first.** Rename the built-in `admin` to your Authentik username before turning Authentik on.

## Tasks

- [x] `compose.yml`: own login, published port, permissions setting
- [x] `init/new-user-permissions`: turn the setting into a list, safe to rerun
- [x] `compose.authentik.yml`: `oauth2-proxy`, no published Grocy port, slug setting
- [x] `.env.example` and `README.md`: setup for one house, Authentik, another house
- [x] `tests/smoke.sh`: both logins, permissions, faked usernames, API access, two houses, restore

## Not in this plan

Mealie, the Mealie-Grocy bridge, and how groceries get logged. Each gets its own plan.
