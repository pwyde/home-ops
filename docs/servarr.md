# Servarr

Sonarr, Radarr, Lidarr, Prowlarr and Bazarr keep their databases in SQLite on their
`kopiur/backup` volume at `/config`. Kopiur snapshots the volume, and [`kopiur.md`](kopiur.md)
describes the restores.

## Log Database

Sonarr, Radarr, Lidarr and Prowlarr write no log database, because `<APP>__LOG__DBENABLED` is
`False` in their HelmReleases. They write their logs to `/config/logs` and to the container output.

## Built-In Backups

The built-in backups of the apps include the database, because the apps run on SQLite. Such a
backup returns a single app to an earlier state without a Kopiur restore of its volume.
