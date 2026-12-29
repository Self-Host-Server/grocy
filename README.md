# Grocy

A self-hosted [Grocy](https://grocy.info) deployment (groceries and household management) via Docker Compose. All data, including the SQLite database, lives in `./config`.

Login goes through [Authentik](https://goauthentik.io): `oauth2-proxy` is the only published service, and it tells Grocy who is signed in. Grocy's own login is off.

## Set up Authentik

1. Create an **OAuth2/OpenID provider**: confidential client, redirect URI `https://grocy.example.com/oauth2/callback` (strict).
2. Create an **application** with the slug `grocy`, linked to that provider.
3. **Bind a group or user to the application.** Without a binding every Authentik user gets in, and each new user becomes a Grocy admin.

Grocy matches people by Authentik username and creates the account on first login. Users should not be able to change their own Authentik username, because taking someone else's gives them that person's Grocy account.

## Run it

1. Copy the env file: `cp .env.example .env`
2. Fill in `.env`, using the client ID and secret from the Authentik provider
3. Start it: `docker compose up -d --wait`
4. Point your reverse proxy at port `9283`. It must serve Grocy over HTTPS and pass the original `Host` and `X-Forwarded-Proto` headers.
5. Open the HTTPS URL and log in. Plain `http://<ip>:9283` cannot log in, because the login cookie is HTTPS-only.

To log out, open `/oauth2/sign_out`. That ends the Grocy session, not the Authentik one.

## Mobile apps

Apps that use a Grocy API key can't log in through Authentik. To let them in, uncomment `OAUTH2_PROXY_SKIP_AUTH_ROUTES` in `compose.yml` and run `docker compose up -d`. Then create a key in Grocy under **Manage API keys**. Requests to `/api/` need a valid key or a logged-in browser session.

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
