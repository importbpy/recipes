#!/bin/sh
set -eu

BACKUP_DIR="${BACKUP_DIR:-/backups}"
BACKUP_REMOTE="${BACKUP_REMOTE:-dropbox:recipes}"
BACKUP_REMOTE_RETENTION_DAYS="${BACKUP_REMOTE_RETENTION_DAYS:-30}"

# images_latest.tar.gz is a copy of the newest archive, no need to upload it twice
rclone copy "$BACKUP_DIR" "$BACKUP_REMOTE" --exclude images_latest.tar.gz
rclone delete "$BACKUP_REMOTE" --min-age "${BACKUP_REMOTE_RETENTION_DAYS}d"

echo "[$(date -Iseconds)] Uploaded backups to $BACKUP_REMOTE"
