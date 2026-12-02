# Packagist und Drupal in Sonatype Nexus trennen

Trage im Projekt zwei Composer-Quellen ein. Die Gruppe `composer-php` bündelt eure eigenen Pakete und Packagist. Der separate Proxy `composer-drupal` liefert stabile Drupal-Module.

## Schema der Paketquellen

Die Drupal-Demo und GitHub Actions verwenden die Basisdatei zusammen mit dem Override für die beiden Composer-Quellen. [docker-compose.yml](docker-compose.yml) · [docker/compose.readme.yml](docker/compose.readme.yml)

```mermaid
flowchart LR
    project["composer-test<br/>Drupal-Demo"]
    bootstrap["bootstrap"]
    subgraph nexus["Sonatype Nexus"]
        groupRepo["composer-php (group)"]
        hosted["composer-hosted (hosted)<br/>noli42/chosen 3.1.4<br/>ckeditor-plugin/link 4.22.1"]
        drupalProxy["composer-drupal (proxy)"]
        packagistProxy["composer-packagist (proxy)"]
        groupRepo -->|eigene ZIPs| hosted
        groupRepo -->|z. B. drupal/core| packagistProxy
    end
    project -->|zuerst| groupRepo
    project -->|bei fehlendem Paket, z. B. drupal/nbsp| drupalProxy
    bootstrap -.->|lädt beide ZIPs hoch| hosted
    drupalProxy --> drupal["Drupal.org"]
    packagistProxy --> adapter["metadata<br/>127.0.0.1:18097"] --> packagist["Packagist"]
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

## Vollständige Drupal-Demo installieren

Die Demo verwendet Drupal 11 mit der Paketstruktur von `drupal/recommended-project`, dem Scaffold-Plugin und dem Modul `drupal/nbsp`. Du brauchst Composer 2 und PHP mit den von Drupal geforderten Erweiterungen sowie `pdo_sqlite`. Der Smoke-Test verwendet `sh` und `curl`. [Demo-Konfiguration](composer-nexus-demo/composer.json)

Lade vor der Installation beide ZIPs unter **Upload → composer-hosted** in euren Nexus. Sie enthalten die kompilierten Bibliotheken und jeweils eine `composer.json` mit Paketname und Version. Die Demo bezieht beide Archive über `composer-php`.

| Hosted-ZIP | Quelle | Installationspfad |
| --- | --- | --- |
| [noli42/chosen 3.1.4](composer-nexus-demo/hosted/noli42-chosen-3.1.4.zip) | [Chosen-Release](https://github.com/noli42/chosen/releases/tag/3.1.4) | `web/libraries/chosen/` |
| [ckeditor-plugin/link 4.22.1](composer-nexus-demo/hosted/ckeditor-plugin-link-4.22.1.zip) | [CKEditor-4-Plugin](https://download.ckeditor.com/link/releases/link_4.22.1.zip) | `web/libraries/link/` |

Das Link-Plugin gehört zu CKEditor 4. Die Drupal-11-Demo prüft seine Bereitstellung als Bibliothek.

Kopiere für eure Instanz die Dateien `composer.json` und `smoke-test.sh` aus `composer-nexus-demo/` in ein leeres Verzeichnis und ersetze in der JSON-Datei `nexus.example.org` in beiden Repository-URLs durch euren Nexus-Host. Führe in diesem Verzeichnis aus:

```bash
composer demo-install
php -S 127.0.0.1:8888 -t web web/.ht.router.php
```

`composer demo-install` lädt die Pakete über Nexus, erzeugt den Webroot `web/` und installiert das Standardprofil mit SQLite. Anschließend startet der Smoke-Test kurz einen lokalen PHP-Webserver und prüft HTTP 200 und den Site-Namen auf der Startseite. Mit `composer demo-smoke-test` kannst du ihn jederzeit wiederholen. Beim ersten Aufruf zeigt der Installer die lokalen Admin-Zugangsdaten an. Öffne anschließend **http://127.0.0.1:8888/**. Das neu erzeugte Lockfile enthält eure Nexus-URLs. Für `drupal/nbsp` führt die Archiv-URL über `composer-drupal`, für Core und Scaffold über `composer-php`.

## Automatisierter Integrationstest

Der GitHub-Actions-Workflow startet für Pushes und Pull Requests eine frische Nexus-Instanz (3.96.3) mit der oben beschriebenen Routing-Regel. Composer erstellt ein frisches `drupal/recommended-project` (Drupal 11) über Nexus. Mit der eingecheckten Demo-Konfiguration installiert er deren Abhängigkeiten inklusive `drupal/nbsp` und die beiden zuvor in `composer-hosted` hochgeladenen ZIP-Pakete. Der Test prüft die installierten Archivquellen, die JavaScript-Dateien beider Bibliotheken und die Versionspfade für Core und Scaffold. Danach installiert er das Drupal-Standardprofil mit SQLite und ruft die Startseite per HTTP ab. Ein fehlgeschlagener Download lässt den Job fehlschlagen. [Workflow](.github/workflows/composer-nexus.yml)

Der Test benötigt die Zustimmung zur [Nexus Community Edition EULA](https://links.sonatype.com/products/nxrm/ce-eula). Setze bei Zustimmung unter **Settings → Secrets and variables → Actions → Variables** die Repository-Variable `NEXUS_ACCEPT_EULA` auf `true`. Lokal kannst du denselben Test mit Docker Compose ab 2.24.4 starten:

```bash
export NEXUS_ACCEPT_EULA=true
export COMPOSE_FILE=docker-compose.yml:docker/compose.readme.yml
export COMPOSE_PROJECT_NAME=nexus-readme-test
docker compose run --rm --build composer-test
docker compose down -v
```

Falls eure CI zwingend eine einzige Repository-URL benötigt, beschreibt die Admin-Anleitung auch diesen Aufbau. [Anleitung für eine gemeinsame URL](NEXUS-ADMIN-DE.md)
