# Grocy

A self-hosted [Grocy](https://grocy.info) deployment (groceries and household management) via Docker Compose. All data, including the SQLite database, lives in `./config`.

## Run it

1. Copy the env file: `cp .env.example .env`
2. Set the port, timezone and user/group IDs in `.env`
3. Start it: `docker compose up -d --wait`
4. Open `http://localhost:9283` and log in as `admin` / `admin`
5. **Change that password now**, before exposing Grocy through a reverse proxy

The container serves plain HTTP. Terminate TLS at your reverse proxy.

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
