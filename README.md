# Recipes

Self-hosted recipe website to help you organize your recipes.

## Local development in Docker

Inside the `docker` directory run the Docker containers:

```
docker compose up -d
```

Install dependencies using Composer:

```
docker exec -it recipes_php composer install
```

Optionally execute migrations to initialize the database:

```
docker exec -it recipes_php php /var/www/recipes/bin/console doctrine:migrations:migrate --no-interaction
```

Initialize image directories and set permissions

```
docker exec -it recipes_php /bin/bash -c 'mkdir -p /var/www/recipes/public/images/original/ /var/www/recipes/public/images/small/ && chmod -R a+w /var/www/recipes/public/images/'
```

### Application

Recipes application runs at http://localhost:8080.

First registered user is a super admin with maximum privileges. All other users are registered as standard users 
and only super admin can change their privileges.

### Adminer

Adminer runs at http://localhost:9090.

- System: MySQL
- Server: database:3306
- Username: root
- Password: password
- Database: recipes

## Production deployment

Production runs on a DigitalOcean droplet provisioned by the
[server-infra](https://github.com/importbpy/server-infra) repository, behind its Caddy reverse proxy.

Every push to `main` runs [.github/workflows/deploy.yml](.github/workflows/deploy.yml), which:

1. runs the tests (`tests.yml`),
2. builds the production image from the root [Dockerfile](Dockerfile) (FrankenPHP serving HTTP on port 80)
   and pushes it to `ghcr.io/importbpy/recipes` tagged `latest` and with the commit SHA,
3. syncs [deploy/docker-compose.yml](deploy/docker-compose.yml) and `deploy/backup/` to `/opt/recipes/`
   on the droplet, pulls the image and restarts the stack.

The app container starts as `recipes` on the shared `proxy-net` network, so Caddy proxies to it with
`reverse_proxy recipes:80`. Database migrations run automatically when the container starts.

Required repository secrets: `SERVER_IP` and `SSH_PRIVATE_KEY` (see the server-infra README).

### Files on the droplet (`/opt/recipes`)

| Path | Content |
| --- | --- |
| `.env` | Secrets, created manually from [deploy/.env.example](deploy/.env.example) (`chmod 600`) |
| `data/mysql/` | MySQL data directory |
| `data/images/` | Uploaded recipe images (mounted to `public/images`) |
| `backups/db/`, `backups/images/` | Daily database and image backups |
| `rclone/rclone.conf` | Dropbox credentials for the off-site backup upload |

### Off-site backups (Dropbox)

`db-backup` and `images-backup` write daily backups to `/opt/recipes/backups/` at 02:00 UTC and keep 7 days.
At 03:00 UTC `backup-upload` copies them with rclone to Dropbox (`dropbox:recipes`) and deletes uploads
older than 30 days (`BACKUP_REMOTE_RETENTION_DAYS`).

One-time setup:

1. Create a Dropbox app at https://www.dropbox.com/developers/apps with **Scoped access** and **App folder**
   access, so the server can only touch its own folder (`Apps/<app name>/`).
   - Permissions tab: enable `files.metadata.write`, `files.content.write` and `files.content.read`, then submit.
   - Settings tab: add the redirect URI `http://localhost:53682/` and note the app key and secret.
2. On your local machine (needs a browser) authorize rclone and copy the printed token JSON:
   ```
   rclone authorize "dropbox" "<app key>" "<app secret>"
   ```
3. On the droplet create `/opt/recipes/rclone/rclone.conf` (`chmod 600`):
   ```
   [dropbox]
   type = dropbox
   client_id = <app key>
   client_secret = <app secret>
   token = <token JSON from step 2>
   ```
4. Restart the service and run a first upload:
   ```
   cd /opt/recipes
   docker compose restart backup-upload
   docker compose exec backup-upload sh /upload-backups.sh
   ```

### Migrating from the old server

1. Create the app directory as root (the `deploy` user cannot create directories in `/opt`):
   ```
   ssh root@<SERVER_IP> 'install -d -m 0755 -o deploy -g deploy /opt/recipes'
   ```
   Then create `/opt/recipes/.env` from [deploy/.env.example](deploy/.env.example).
   Reuse `APP_SECRET` from the old server.
2. Add the `SERVER_IP` and `SSH_PRIVATE_KEY` repository secrets and run the `deploy` workflow
   (push to `main` or trigger it manually). The stack starts with an empty, migrated database.
3. Dump the database on the old server and copy it over:
   ```
   mysqldump --single-transaction -u root -p recipes | gzip > recipes.sql.gz
   scp recipes.sql.gz deploy@<SERVER_IP>:/opt/recipes/
   ```
4. Copy uploaded images from the old server's `public/images/` directory:
   ```
   rsync -avz <old-server>:<path-to-recipes>/public/images/ deploy@<SERVER_IP>:/opt/recipes/data/images/
   ```
5. Import the dump on the new droplet with the app stopped:
   ```
   cd /opt/recipes
   docker compose stop recipes
   gunzip -c recipes.sql.gz | docker compose exec -T database sh -c 'mysql -u root -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE"'
   docker compose start recipes
   ```
   The container fixes ownership of the copied images on start and runs any pending migrations.
6. Enable the site block in the server-infra `Caddyfile` and point the domain's DNS to the new droplet.
