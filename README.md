# Drupal 11 mit Composer und Sonatype Nexus

Dieses Repository enthält eine vollständige Drupal-11-Demo. Composer bezieht alle Paketarchive über zwei Nexus-URLs. Die Gruppe `composer-php` liefert Pakete von Packagist und intern bereitgestellte ZIPs. Der Proxy `composer-drupal` liefert Drupal-Module wie `drupal/nbsp`. Entwicklung und CI verwenden dieselbe Paketkonfiguration. [Demo-Projekt](composer-nexus-demo/composer.json)

**Warum braucht die Demo diesen „Umweg“?** Die zwei URLs trennen die Paketquellen. Der zusätzliche Adapter ist wegen eines Fehlers in der getesteten Nexus-Version nötig. Packagist lässt in seinen Versionslisten Felder weg, deren Wert sich seit der vorherigen Version nicht geändert hat. Mit Packagist als direktem Gruppenmitglied wählte Composer für Drupal Scaffold `11.4.14`, doch Nexus lieferte einen Downloadpfad für `11.4.9`. Die Installation brach mit HTTP 404 ab. Der Adapter vervollständigt die Metadaten jeder Version, bevor Nexus daraus die Archiv-URLs bildet. So können interne ZIPs und Packagist-Pakete über dieselbe Gruppe laufen. [Fehlgeschlagener Lauf](https://github.com/IshtarStar/nexus-sonartype-drupal-packages/actions/runs/46857647399/job/143380397043) · [Erfolgreicher Lauf mit Adapter](https://github.com/IshtarStar/nexus-sonartype-drupal-packages/actions/runs/46858856802/job/143382465008)

## Schema der Paketquellen

Die durchgezogenen Pfeile zeigen, wo Composer und Nexus nach Paketen suchen. Der gestrichelte Pfeil zeigt den Upload zu Beginn des Integrationstests. Der Dienst `bootstrap` legt die beiden ZIPs im Hosted-Repository ab, bevor `composer-test` die Drupal-Installation startet.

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

## Paketauflösung in Composer

Die Reihenfolge in der `composer.json` bestimmt, welches Repository Composer für einen Paketnamen verwendet. Composer fragt zuerst `composer-php` ab. Innerhalb dieser Gruppe hat `composer-hosted` Vorrang vor dem Packagist-Proxy. Fehlt der Paketname in der Gruppe, fragt Composer den separaten Drupal-Proxy ab. Der Eintrag `packagist.org: false` deaktiviert den direkten Zugriff auf das öffentliche Standard-Repository. `nexus.example.org` steht im Beispiel für den Host der jeweiligen Nexus-Instanz.

```json
{
  "repositories": [
    { "type": "composer", "url": "https://nexus.example.org/repository/composer-php/" },
    { "type": "composer", "url": "https://nexus.example.org/repository/composer-drupal/" },
    { "packagist.org": false }
  ]
}
```

Im Lockfile macht das Feld `dist.url` die Zuordnung sichtbar. Für `drupal/core` und `drupal/core-composer-scaffold` beginnt der Archivpfad mit `/repository/composer-php/`. Für das Zusatzmodul `drupal/nbsp` beginnt er mit `/repository/composer-drupal/`. [Demo-Lockfile](composer-nexus-demo/composer.lock)

### Konfiguration der Proxys

Der Drupal-Proxy verwendet `https://packages.drupal.org/files/packages/8/` als Remote-URL. Dort liegen die Paketmetadaten, die Nexus unter `p2/` abruft. Die Routing-Regel `composer-drupal-stable` sperrt auf diesem Proxy die Metadaten der Dev-Branches sowie die Metadaten und Archive von `drupal/core`. Die Demo bezieht Core über Packagist. [Routing-Regel und Pfade](NEXUS-ADMIN-DE.md#1-routing-regel-für-stabile-drupal-releases-anlegen)

Im Compose-Aufbau teilen sich Nexus und der Adapter einen Netzwerk-Namespace. Nexus erreicht den Adapter deshalb unter `http://127.0.0.1:18097/`. Der SSRF-Schutz erlaubt diese interne Adresse. Bei aktiviertem Zugriffsschutz benötigen die Konten für Entwicklung und CI die Rechte `browse` und `read` auf `composer-php` und `composer-drupal`. [Nexus-Konfiguration](docker/configure_nexus.py) · [Alternative mit einer gemeinsamen URL](NEXUS-ADMIN-DE.md)

## Bibliotheken im Hosted-Repository

Beide ZIPs enthalten die Bibliotheksdateien und eine `composer.json` mit Paketname, Version und Typ `drupal-library`. In einer bestehenden Instanz stehen die Pakete nach dem Upload unter **Upload → composer-hosted** über die Gruppen-URL zur Verfügung. Composer installiert sie in die folgenden Verzeichnisse.

| Hosted-ZIP | Quelle | Installationspfad |
| --- | --- | --- |
| [noli42/chosen 3.1.4](composer-nexus-demo/hosted/noli42-chosen-3.1.4.zip) | [Chosen-Release](https://github.com/noli42/chosen/releases/tag/3.1.4) | `web/libraries/chosen/` |
| [ckeditor-plugin/link 4.22.1](composer-nexus-demo/hosted/ckeditor-plugin-link-4.22.1.zip) | [CKEditor-4-Plugin](https://download.ckeditor.com/link/releases/link_4.22.1.zip) | `web/libraries/link/` |

Das Link-Plugin gehört zu CKEditor 4. Die Demo prüft, dass die Plugin-Dateien im Drupal-Projekt verfügbar sind. Eine Integration in den Editor von Drupal 11 ist kein Bestandteil des Tests.

## Lokale Drupal-Demo

Die Demo basiert auf `drupal/recommended-project`. Sie benötigt Composer 2, PHP mit den von Drupal geforderten Erweiterungen und `pdo_sqlite`. Der Smoke-Test verwendet `sh` und `curl`. Für eine frische Installation auf einer eigenen Nexus-Instanz genügen die Demo-Dateien `composer.json` und `smoke-test.sh` in einem leeren Projektverzeichnis. Beide Repository-URLs enthalten dabei den eigenen Nexus-Host. So entsteht bei der ersten Installation ein Lockfile mit den Archiv-URLs dieser Instanz.

| Befehl im Projektverzeichnis | Ergebnis |
| --- | --- |
| `composer demo-install` | Composer lädt die Pakete, das Scaffold-Plugin erzeugt den Webroot `web/` und der Drupal-Installer richtet das Standardprofil mit SQLite ein. Bei der ersten Installation gibt er die lokalen Admin-Zugangsdaten aus. Anschließend läuft der Smoke-Test. |
| `composer demo-smoke-test` | Der Test startet kurz einen lokalen PHP-Webserver. Er ist erfolgreich, wenn die Startseite HTTP 200 liefert und den Site-Namen `Nexus-Drupal-Demo` enthält. |
| `php -S 127.0.0.1:8888 -t web web/.ht.router.php` | Die installierte Demo ist unter `http://127.0.0.1:8888/` im Browser erreichbar, solange der Server läuft. |

## Integrationstest in GitHub Actions

Bei Pushes und Pull Requests startet der Workflow eine frische Nexus-Instanz der Version 3.96.3. Er kombiniert die Compose-Basisdatei mit der Konfiguration für die zwei Repository-URLs. Composer lädt die Drupal-Projektvorlage über Nexus und installiert die Pakete mit der eingecheckten Demo-Konfiguration. Der Test prüft die Archivquellen, die Versionspfade von Core und Scaffold sowie die Prüfsummen und installierten JavaScript-Dateien der beiden Hosted-Pakete. Abschließend installiert er Drupal mit SQLite und führt denselben Smoke-Test aus wie die lokale Demo. [Workflow](.github/workflows/composer-nexus.yml) · [Compose-Basisdatei](docker-compose.yml) · [Demo-Konfiguration für Compose](docker/compose.readme.yml)

Die Testinstanz setzt die Zustimmung zur Nexus Community Edition EULA voraus. In GitHub Actions liest der Workflow dazu die Repository-Variable `NEXUS_ACCEPT_EULA` unter **Settings → Secrets and variables → Actions → Variables**. Nach Zustimmung hat sie den Wert `true`. Das lokale Gegenstück verwendet Docker Compose ab 2.24.4. Der letzte Befehl entfernt die Testinstanz einschließlich ihres Datenvolumens. [Nexus Community Edition EULA](https://links.sonatype.com/products/nxrm/ce-eula)

```bash
export NEXUS_ACCEPT_EULA=true
export COMPOSE_FILE=docker-compose.yml:docker/compose.readme.yml
export COMPOSE_PROJECT_NAME=nexus-readme-test
docker compose run --rm --build composer-test
docker compose down -v
```
