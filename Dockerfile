# Production image: FrankenPHP serving the Symfony app over plain HTTP on port 80.
# TLS is terminated by the Caddy reverse proxy from server-infra (proxy-net network).
FROM dunglas/frankenphp:1-php8.5-bookworm

WORKDIR /app

RUN apt-get update \
    && apt-get install -y --no-install-recommends libcap2-bin \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && install-php-extensions pdo_mysql gd zip opcache \
    && setcap CAP_NET_BIND_SERVICE=+eip /usr/local/bin/frankenphp \
    && chown -R www-data:www-data /data/caddy /config/caddy

COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer

RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"
COPY docker/php/php.ini $PHP_INI_DIR/conf.d/custom.ini
COPY docker/frankenphp/prod.ini $PHP_INI_DIR/conf.d/zz-prod.ini

ENV APP_ENV=prod \
    SERVER_NAME=:80 \
    COMPOSER_ALLOW_SUPERUSER=1

COPY composer.json composer.lock symfony.lock ./
RUN composer install --no-dev --prefer-dist --no-autoloader --no-scripts --no-progress --no-interaction

COPY . .
RUN composer dump-autoload --no-dev --classmap-authoritative \
    && composer dump-env prod \
    && composer run-script --no-dev post-install-cmd \
    && mkdir -p public/images var \
    && chown -R www-data:www-data var

COPY docker/frankenphp/docker-entrypoint.sh /usr/local/bin/app-entrypoint
RUN chmod +x /usr/local/bin/app-entrypoint

ENTRYPOINT ["app-entrypoint"]
CMD ["frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile"]
