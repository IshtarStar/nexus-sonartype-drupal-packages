#!/bin/sh
set -eu

: "${NEXUS_GROUP_URL:?URL der Gruppe composer-php fehlt}"
: "${NEXUS_DRUPAL_URL:?URL des Drupal-Proxys fehlt}"
export NEXUS_GROUP_URL="${NEXUS_GROUP_URL%/}/" NEXUS_DRUPAL_URL="${NEXUS_DRUPAL_URL%/}/"
demo_manifest=${DEMO_MANIFEST:-"$(cd "$(dirname "$0")/../composer-nexus-demo" && pwd)/composer.json"}
workdir=$(mktemp -d)
cleanup() {
    if [ -n "${web_pid:-}" ]; then kill "$web_pid" 2>/dev/null || true; fi
    chmod -R u+w "$workdir"
    rm -rf "$workdir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cd "$workdir"
export COMPOSER_HOME="$workdir/composer-home" COMPOSER_ALLOW_SUPERUSER=1
mkdir "$COMPOSER_HOME"

php > "$COMPOSER_HOME/config.json" <<'PHP'
<?php
$group = getenv('NEXUS_GROUP_URL');
$drupal = getenv('NEXUS_DRUPAL_URL');
echo json_encode([
    'config' => [
        'secure-http' => !str_starts_with($group, 'http://') && !str_starts_with($drupal, 'http://'),
        'source-fallback' => false,
    ],
    'repositories' => [
        ['type' => 'composer', 'url' => $group],
        ['type' => 'composer', 'url' => $drupal],
        ['packagist.org' => false],
    ],
], JSON_THROW_ON_ERROR);
PHP

composer --no-cache --no-interaction create-project --prefer-dist --no-install \
    --repository="$NEXUS_GROUP_URL" drupal/recommended-project site '^11'
cd site
# Die Demo liefert Projektlayout, Abhängigkeiten und Installationsskript.
cp "$demo_manifest" composer.json
php <<'PHP'
<?php
$project = json_decode(file_get_contents('composer.json'), false, 512, JSON_THROW_ON_ERROR);
$config = json_decode(file_get_contents(getenv('COMPOSER_HOME') . '/config.json'), false, 512, JSON_THROW_ON_ERROR);
$project->repositories = $config->repositories;
$project->require->{'example-lab/fixture-1'} = '1.0.0';
file_put_contents('composer.json', json_encode($project, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
PHP
rm -f composer.lock
composer --no-cache --no-interaction update --prefer-dist --no-progress --no-dev
php <<'PHP'
<?php
$group = getenv('NEXUS_GROUP_URL');
$drupal = getenv('NEXUS_DRUPAL_URL');
$lock = json_decode(file_get_contents('composer.lock'), true, 512, JSON_THROW_ON_ERROR);
$manifest = json_decode(file_get_contents('vendor/composer/installed.json'), true, 512, JSON_THROW_ON_ERROR);
$installed = array_column($manifest['packages'], null, 'name');
$required = ['psr/log', 'drupal/core', 'drupal/core-composer-scaffold', 'drupal/nbsp', 'example-lab/fixture-1'];
foreach ($required as $name) {
    if (!isset($installed[$name])) {
        throw new RuntimeException("Paket fehlt: $name");
    }
}
foreach ($lock['packages'] as $package) {
    if ($package['type'] === 'metapackage') {
        continue;
    }
    $name = $package['name'];
    $url = $package['dist']['url'] ?? '';
    $expected = $name === 'drupal/nbsp' ? $drupal : $group;
    if (!str_starts_with($url, $expected) || ($installed[$name]['installation-source'] ?? null) !== 'dist') {
        throw new RuntimeException("Unerwartete Archivquelle für $name: $url");
    }
    if (in_array($name, ['drupal/core', 'drupal/core-composer-scaffold'], true)
        && !str_starts_with($url, "$group$name/" . $package['version'] . '/')) {
        throw new RuntimeException("Archivversion stimmt nicht für $name: $url");
    }
}
PHP

test -f web/index.php
composer --no-interaction demo-site-install -- --quiet
php -S 127.0.0.1:18765 -t web > "$workdir/php-server.log" 2>&1 &
web_pid=$!
status=$(curl --fail --silent --show-error --retry 8 --retry-connrefused --max-time 20 \
    http://127.0.0.1:18765/ -o "$workdir/home.html" --write-out "%{http_code}")
[ "$status" = 200 ]
grep -q 'Nexus-Drupal-Demo' "$workdir/home.html"
echo "Drupal mit SQLite installiert. Die Startseite enthält den konfigurierten Site-Namen."
