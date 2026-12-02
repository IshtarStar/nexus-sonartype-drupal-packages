# Packagist und Drupal in Sonatype Nexus trennen

Trage im Projekt zwei Composer-Quellen ein. Die Gruppe `composer-php` bündelt eure eigenen Pakete und Packagist. Der separate Proxy `composer-drupal` liefert stabile Drupal-Module.

## Schema der Paketquellen

```mermaid
flowchart LR
    project["Projekt (composer.json)"]
    subgraph nexus["Sonatype Nexus"]
        groupRepo["composer-php (group)"]
        hosted["composer-hosted (hosted)"]
        drupalProxy["composer-drupal (proxy)"]
        packagistProxy["composer-packagist (proxy)"]
        groupRepo --> hosted
        groupRepo --> packagistProxy
    end
    project -->|zuerst| groupRepo
    project -->|falls das Paket fehlt| drupalProxy
    drupalProxy --> drupal["Drupal.org"]
    packagistProxy --> adapter["Metadatenadapter"] --> packagist["Packagist"]
```

Der Adapter ergänzt die pro Version verkürzt gelieferten Packagist-Metadaten. Ohne ihn erzeugte die Nexus-Gruppe für Drupal Scaffold 11.4.14 einen Archivpfad mit der Version 11.4.9. Composer erhielt beim Download HTTP 404. [Testergebnisse](NEXUS-ADMIN-DE.md#geltungsbereich)

## In Nexus einrichten

1. Verwende euer vorhandenes Hosted-Repository für eigene Composer-Pakete. Im Schema heißt es `composer-hosted`. Lege für Drupal und Packagist jeweils einen `composer (proxy)` an. Setze **Remote storage** für Drupal auf `https://packages.drupal.org/files/packages/8/`. Für Packagist trägst du die Adresse des Metadatenadapters aus Sicht von Nexus ein. Im Compose-Test läuft er im selben Netzwerk-Namespace unter `http://127.0.0.1:18097/`. Bei einer bestehenden Instanz starte zuerst den Adapter und erlaube seine Adresse im Nexus-SSRF-Schutz. [Adapter einrichten](NEXUS-COMPOSER.md)
2. Weise dem Drupal-Proxy die Routing-Regel `composer-drupal-stable` zu. Sie filtert Dev-Branches und lässt Composer `drupal/core` über Packagist beziehen. [Routing-Regel mit den drei Matchern](NEXUS-ADMIN-DE.md#1-routing-regel-für-stabile-drupal-releases-anlegen)
3. Lege `composer-php` als `composer (group)` an. Wähle zuerst euer Hosted-Repository und dann den Packagist-Proxy als Mitglieder.
4. Falls Nexus eine Anmeldung verlangt, gib Entwicklung und CI `browse` und `read` auf die Gruppe und den Drupal-Proxy.

## Im Projekt verwenden

Ersetze die bisherigen Drupal- und Packagist-Einträge in der Projekt-`composer.json` durch diese Konfiguration und passe den Hostnamen an. Composer fragt die Gruppe zuerst ab. Findet es dort keinen Eintrag für den Paketnamen, fragt es den Drupal-Proxy. Die letzte Zeile deaktiviert das öffentliche Standard-Repository.

```json
{
  "repositories": [
    { "type": "composer", "url": "https://nexus.example.org/repository/composer-php/" },
    { "type": "composer", "url": "https://nexus.example.org/repository/composer-drupal/" },
    { "packagist.org": false }
  ]
}
```

Zum Prüfen in einem frischen Testprojekt mit diesen Einträgen:

```bash
composer --no-cache --no-plugins --no-scripts require --prefer-dist psr/log drupal/nbsp
```

Prüfe in der `composer.lock` das Feld `dist.url`: Für `drupal/nbsp` erwartest du `/repository/composer-drupal/`, für `psr/log` und `drupal/core` den Gruppenpfad `/repository/composer-php/`.

## Automatisierter Integrationstest

Der GitHub-Actions-Workflow startet für Pushes und Pull Requests eine frische Nexus-Instanz (3.96.3) mit der oben beschriebenen Routing-Regel. Composer erstellt ein frisches `drupal/recommended-project` (Drupal 11) über Nexus und installiert die Abhängigkeiten, `drupal/nbsp` und ein Paket aus `composer-hosted`. Der Test prüft die installierten Archive und die Versionspfade für Core und Scaffold. Danach installiert er das Drupal-Standardprofil mit SQLite und ruft die Startseite per HTTP ab. Ein fehlgeschlagener Download lässt den Job fehlschlagen. [Workflow](.github/workflows/composer-nexus.yml)

Der Test benötigt die Zustimmung zur [Nexus Community Edition EULA](https://links.sonatype.com/products/nxrm/ce-eula). Setze bei Zustimmung unter **Settings → Secrets and variables → Actions → Variables** die Repository-Variable `NEXUS_ACCEPT_EULA` auf `true`. Lokal kannst du denselben Test mit Docker Compose ab 2.24.4 starten:

```bash
export NEXUS_ACCEPT_EULA=true
export COMPOSE_FILE=docker-compose.yml:docker/compose.readme.yml
export COMPOSE_PROJECT_NAME=nexus-readme-test
docker compose run --rm --build composer-test
docker compose down -v
```

Falls eure CI zwingend eine einzige Repository-URL benötigt, beschreibt die Admin-Anleitung auch diesen Aufbau. [Anleitung für eine gemeinsame URL](NEXUS-ADMIN-DE.md)
