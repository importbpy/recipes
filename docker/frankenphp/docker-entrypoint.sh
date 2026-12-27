#!/bin/sh
set -e

if [ "$1" = "frankenphp" ]; then
    # Uploaded images live on a bind-mounted host directory; make sure www-data can write them
    mkdir -p /app/public/images/original /app/public/images/small
    find /app/public/images ! -user www-data -exec chown www-data:www-data {} +

    echo "[INFO] Running database migrations..."
    setpriv --reuid=www-data --regid=www-data --init-groups \
        php /app/bin/console doctrine:migrations:migrate --no-interaction --allow-no-migration
fi

exec setpriv --reuid=www-data --regid=www-data --init-groups docker-php-entrypoint "$@"
