#!/usr/bin/env bash
# Database backups for the VM. Run from anywhere:
#   backup.sh run             back up now: a file on the VM and a copy in Azure Storage
#   backup.sh install         run a backup every day (needs BACKUP_STORAGE_ACCOUNT in .env)
#   backup.sh list            show the backups in Azure
#   backup.sh fetch NAME      download one from Azure to ~/backups
#   backup.sh check [FILE]    prove a backup can be restored, using a temporary database
#   backup.sh restore FILE    replace the live data with a backup (asks first)
# Azure access uses the VM's managed identity, so there is no key or password to leak.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."

DIR="${BACKUP_DIR:-$HOME/backups}"
KEEP_LOCAL=14
ACCOUNT="$(sed -n 's/^BACKUP_STORAGE_ACCOUNT=//p' "${ENV_FILE:-.env}" | tail -1 | tr -d '\r')"
BLOB_URL="${BACKUP_BLOB_URL:-https://$ACCOUNT.blob.core.windows.net}/db"
IMDS="${BACKUP_IMDS:-http://169.254.169.254}"
mkdir -p "$DIR"

fail() { echo "$(date -u +%FT%TZ) FAILED: $*" >&2; exit 1; }
need_azure() { [ -n "$ACCOUNT" ] || fail "BACKUP_STORAGE_ACCOUNT is not set in .env"; }

# Runs a command in the db container with the root password already set
in_db() { docker compose exec -T db sh -c "export MYSQL_PWD=\"\$MYSQL_ROOT_PASSWORD\"; $1"; }
sql() { in_db "mysql -uroot -N -B $1"; }

azure() { # azure METHOD PATH [curl options]
  local method="$1" path="$2" token; shift 2
  token="$(curl -fsS -m 20 -H Metadata:true "$IMDS/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fstorage.azure.com%2F" \
    | sed -n 's/.*"access_token" *: *"\([^"]*\)".*/\1/p')"
  [ -n "$token" ] || fail "the VM has no Azure identity"
  # The token goes through stdin so it never shows in the process list
  printf 'header = "Authorization: Bearer %s"\n' "$token" \
    | curl -fsS -m 300 --retry 3 -K - -X "$method" -H 'x-ms-version: 2021-12-02' "$@" "$BLOB_URL$path"
}

valid() { gzip -t "$1" && gzip -dc "$1" | tail -1 | grep -q '^-- Dump completed'; }

dump() { # dump FILE
  in_db 'exec mysqldump -uroot --single-transaction --no-tablespaces --hex-blob --default-character-set=utf8mb4 "$MYSQL_DATABASE"' \
    | gzip > "$1.part" || { rm -f "$1.part"; fail "could not read the database"; }
  valid "$1.part" || { rm -f "$1.part"; fail "the backup file is incomplete"; }
  mv "$1.part" "$1"
}

run() {
  local file md5 stored
  file="$DIR/portfolio-$(date -u +%Y%m%d-%H%M%S).sql.gz"
  dump "$file"
  echo "$(date -u +%FT%TZ) saved on VM: $file ($(wc -c < "$file") bytes)"
  if [ -n "$ACCOUNT" ]; then
    md5="$(openssl dgst -md5 -binary "$file" | base64)"
    # If-None-Match: never overwrite an existing backup
    azure PUT "/$(basename "$file")" -o /dev/null -H 'x-ms-blob-type: BlockBlob' -H 'If-None-Match: *' \
      -H "x-ms-blob-content-md5: $md5" -H "Content-MD5: $md5" --data-binary "@$file" || fail "upload to Azure"
    stored="$(azure GET "/$(basename "$file")" | openssl dgst -md5 -binary | base64)"
    [ "$stored" = "$md5" ] || fail "the copy in Azure does not match"
    echo "$(date -u +%FT%TZ) saved in Azure and checked: $(basename "$file")"
  else
    echo "WARNING: no copy in Azure, because BACKUP_STORAGE_ACCOUNT is not set in .env"
  fi
  # Only the VM's own copies are cleaned up; Azure keeps every backup
  ls -1t "$DIR"/portfolio-*.sql.gz | tail -n "+$((KEEP_LOCAL + 1))" | xargs -r rm --
}

counts() { # counts DATABASE: exact rows per table
  local table
  for table in $(sql "-e 'SHOW TABLES' $1"); do
    echo "$table $(sql "-e 'SELECT COUNT(*) FROM \`$table\`' $1" | tr -d '\r')"
  done
}

check() {
  local file="${1:-$(ls -1t "$DIR"/portfolio-*.sql.gz 2>/dev/null | head -1)}"
  [ -f "$file" ] || fail "no backup file found"
  valid "$file" || fail "$file is damaged"
  sql "-e 'DROP DATABASE IF EXISTS backup_check; CREATE DATABASE backup_check'"
  trap "sql \"-e 'DROP DATABASE IF EXISTS backup_check'\"" EXIT
  gzip -dc "$file" | sql backup_check
  echo "Restored $file into a temporary database. Rows per table:"
  counts backup_check
}

restore() {
  local file="${1:-}" answer
  [ -f "$file" ] || fail "give the backup file, for example ~/backups/portfolio-....sql.gz"
  valid "$file" || fail "$file is damaged"
  echo "This REPLACES everything on the live site with $file"
  read -r -p "Type RESTORE to continue: " answer
  [ "$answer" = RESTORE ] || { echo "Cancelled. Nothing changed."; exit 1; }
  dump "$DIR/before-restore-$(date -u +%Y%m%d-%H%M%S).sql.gz"
  echo "The current data was saved first, as before-restore-*.sql.gz in $DIR"
  docker compose stop backend
  gzip -dc "$file" | in_db 'exec mysql -uroot "$MYSQL_DATABASE"' || { docker compose start backend; fail "restore"; }
  docker compose start backend
  echo "Restored. The site is back in about a minute."
}

install() {
  need_azure
  run
  local line="30 20 * * * bash $PWD/deploy/backup/backup.sh run >> $DIR/backup.log 2>&1"
  { crontab -l 2>/dev/null | grep -v 'deploy/backup/backup.sh' || true; echo "$line"; } | crontab -
  echo "Daily backup installed for 20:30 UTC (02:00 in India). Log: $DIR/backup.log"
}

case "${1:-}" in
  run) run ;;
  install) install ;;
  list) need_azure; azure GET "?restype=container&comp=list" | grep -o '<Name>[^<]*' | sed 's/<Name>//' | sort || true ;;
  fetch) need_azure; [[ "${2:-}" =~ ^portfolio-[0-9-]+\.sql\.gz$ ]] || fail "give a name from: backup.sh list"
    azure GET "/$2" -o "$DIR/$2"; echo "Downloaded $DIR/$2" ;;
  check) check "${2:-}" ;;
  restore) restore "${2:-}" ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
