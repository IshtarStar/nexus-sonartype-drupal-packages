#!/bin/sh
set -eu

workdir=$(mktemp -d)
php -S 127.0.0.1:0 -t web web/.ht.router.php >"$workdir/server.log" 2>&1 &
server_pid=$!
cleanup() {
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
    rm -rf "$workdir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Port 0 lässt das Betriebssystem einen freien Port wählen.
for attempt in 1 2 3 4 5; do
    url=$(sed -n 's/.*Development Server (\(http:\/\/127\.0\.0\.1:[0-9]*\)) started.*/\1/p' "$workdir/server.log")
    [ -n "$url" ] && break
    kill -0 "$server_pid" 2>/dev/null || break
    sleep 1
done
if [ -z "$url" ]; then
    echo "Smoke-Test fehlgeschlagen: PHP-Webserver nicht gestartet." >&2
    cat "$workdir/server.log" >&2
    exit 1
fi

status=$(curl --silent --show-error --max-time 20 -o "$workdir/home.html" -w '%{http_code}' "$url/")
if [ "$status" != 200 ] || ! grep -Fq 'Nexus-Drupal-Demo' "$workdir/home.html"; then
    echo "Smoke-Test fehlgeschlagen: Erwartet wurde die Drupal-Startseite mit HTTP 200 und dem Site-Namen Nexus-Drupal-Demo (HTTP $status)." >&2
    exit 1
fi
echo "Smoke-Test bestanden: Drupal liefert die Startseite Nexus-Drupal-Demo mit HTTP 200."
