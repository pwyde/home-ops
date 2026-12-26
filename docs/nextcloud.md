# Nextcloud

[Nextcloud](https://nextcloud.com/) runs in `default` from `kubernetes/apps/default/nextcloud/` with
the official chart:

- Its database is the cluster `nextcloud-postgres` of the `cnpg` component, which
  [cnpg.md](cnpg.md) describes.
- The Dragonfly instance `nextcloud-dragonfly` holds the cache, the file locks and the PHP sessions,
  as [dragonfly.md](dragonfly.md) describes.
- The `kopiur/backup` component backs up the PVC `nextcloud`, whose files belong to UID and GID 33.
- Imaginary renders the previews, and the CronJob `nextcloud-cron` runs the background jobs every
  five minutes.
- Gatus checks `/status.php`, which must report the instance as installed and not in maintenance.

## Database Connection

Nextcloud keeps the database settings of its installation in `config.php` on its volume. The
variables `NC_dbhost`, `NC_dbname`, `NC_dbuser` and `NC_dbpassword` in the HelmRelease override
them with the values of the Secret `nextcloud-postgres-app`, and the cron job receives the same
variables. Nextcloud never writes these variables back to `config.php`, so the file keeps the
settings of the former shared cluster. This command prints the host that Nextcloud uses:

```bash
kubectl -n default exec deploy/nextcloud -c nextcloud -- php occ config:system:get dbhost
```

## Commands

`occ` runs in the `nextcloud` container, either as a single command or in a shell. The commands in
the rest of this document run in such a shell:

```bash
kubectl -n default exec deploy/nextcloud -c nextcloud -- php occ status
kubectl -n default exec -it deploy/nextcloud -c nextcloud -- bash
```

The image upgrades Nextcloud when it starts with a newer version. The administration overview can
then report missing indices, columns or primary keys. A dry run lists what is missing, and the
other commands add it while the instance is in maintenance mode:

```bash
php occ db:add-missing-indices --dry-run
php occ maintenance:mode --on
php occ db:add-missing-indices
php occ db:add-missing-columns
php occ db:add-missing-primary-keys
php occ maintenance:repair --include-expensive
php occ maintenance:mode --off
```

## Apps

Beyond the defaults, the instance enables `admin_audit`, `contacts`, `files_pdfviewer`, `forms`,
`notes`, `quota_warning` and `tables`, and disables `firstrunwizard` and `support`. These commands
set up the same apps on a new instance:

```bash
php occ app:disable firstrunwizard support
php occ app:enable admin_audit files_pdfviewer
for app in contacts forms notes quota_warning tables; do php occ app:install "${app}"; done
```
