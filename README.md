# Grocy

A self-hosted [Grocy](https://grocy.info) deployment (groceries and household management) via Docker Compose. All data, including the SQLite database, lives in `./config`.

One copy of this repo runs one house. Everything that differs between houses is in `.env`.

## Run it

Needs Docker Engine 25 or newer, with a current Docker Compose plugin. Tested with Engine 29.9 and Compose 5.6.

1. Copy the env file: `cp .env.example .env`
2. Set the port, timezone and user/group IDs in `.env`
3. Start it: `docker compose up -d --wait`
4. Open `http://localhost:9283` and log in as `admin` / `admin`
5. **Change that password now**, before exposing Grocy through a reverse proxy

The container serves plain HTTP. Terminate TLS at your reverse proxy.

New users can use the stock and the shopping list, nothing else. Change `NEW_USER_PERMISSIONS` in `.env` for future users, or edit one person under **Manage users**. Adding new products needs `MASTER_DATA_EDIT`.

## Log in with Authentik (optional)

`oauth2-proxy` handles the login and tells Grocy who is signed in. Grocy's own login is off while this is on.

1. Do every step in **Run it** first.
2. In Grocy, open **Manage users** and **rename `admin` to your exact Authentik username.** Otherwise your first Authentik login creates a new account without admin rights.
3. In Authentik, create an **OAuth2/OpenID provider**: confidential client, redirect URI `https://grocy.example.com/oauth2/callback` (strict).
4. Create an **application** linked to it. Put its slug in `AUTHENTIK_SLUG`.
5. **Bind a group or user to the application.** Without a binding every Authentik user gets in.
6. In `.env`, uncomment `COMPOSE_FILE` and fill in the Authentik settings.
7. Run `docker compose up -d --wait`.
8. Point your reverse proxy at port `9283`. It must serve Grocy over HTTPS and pass the original `Host` and `X-Forwarded-Proto` headers.
9. Open the HTTPS URL and log in. Plain `http://<ip>:9283` cannot log in, because the login cookie is HTTPS-only.

Grocy matches people by Authentik username and creates the account on first login. Users should not be able to change their own Authentik username, because taking someone else's gives them that person's Grocy account.

To log out, open `/oauth2/sign_out`. That ends the Grocy session, not the Authentik one.

Phone apps and other tools that use a Grocy API key can't log in through Authentik. To let them in, uncomment `OAUTH2_PROXY_SKIP_AUTH_ROUTES` in `.env` and run `docker compose up -d`. Then create a key in Grocy under **Manage API keys**.

To go back to Grocy's own login, comment `COMPOSE_FILE` out again and run `docker compose up -d --wait --remove-orphans`. Accounts created by Authentik have no password until an admin sets one.

## Add another house

1. Clone this repo into a new folder. Don't copy an existing house's folder, because that copies its data and secrets.
2. Follow **Run it** with a different `COMPOSE_PROJECT_NAME` and `GROCY_PORT`.
3. With Authentik, give the house its own address, provider, application, group and `OAUTH2_PROXY_COOKIE_SECRET`. Someone in both groups can open both houses.

## Back up

Stop Grocy first so the database is not copied mid-write:

```bash
docker compose stop
tar czf "grocy-$(date +%F).tar.gz" config
docker compose start
```

Move the archive off this host. It contains your data and password hashes, so don't commit it.

To restore, run these with your archive's name. The current data is kept in `config.old`:

```bash
docker compose down
mv config config.old
tar xzf grocy-YYYY-MM-DD.tar.gz
docker compose up -d --wait
```

Delete `config.old` once the restore looks right, or the next restore will fail to set the current data aside.

## Update

The image version is pinned, so `docker compose pull` alone does not upgrade Grocy.

1. Back up (above)
2. Change the image tag in `compose.yml` to a newer [release](https://github.com/linuxserver/docker-grocy/releases)
3. Run `docker compose pull && docker compose up -d --wait`

Database migrations run when the start page loads, which the healthcheck does for you.

## Development

With `.env` in place (step 1 above), run `make conda` once to create the conda environment, then see [CONTRIBUTING.md](CONTRIBUTING.md) for the checks and commit convention.

After changing the Compose files or `init/`, run `tests/smoke.sh`. It starts throwaway copies with a mock login provider and removes them again.
