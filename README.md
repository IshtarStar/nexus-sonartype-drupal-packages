# Packagist und Drupal in Sonatype Nexus trennen

Trage im Projekt zwei Composer-Quellen ein. Die erste ist eine Nexus-Gruppe für eigene Pakete und stabile Drupal-Module. Die zweite ist der Packagist-Proxy für die übrigen Pakete, einschließlich Drupal Core.

## Schema der Paketquellen

```mermaid
flowchart LR
    project["Projekt (composer.json)"]
    subgraph nexus["Sonatype Nexus"]
        groupRepo["composer-drupal-intern (group)"]
        hosted1["composer-hosted-1 (hosted)"]
        hosted2["composer-hosted-2 (hosted)"]
        drupalProxy["composer-drupal (proxy)"]
        packagistProxy["composer-packagist (proxy)"]
        groupRepo --> hosted1
        groupRepo --> hosted2
        groupRepo --> drupalProxy
    end
    project -->|zuerst| groupRepo
    project -->|falls das Paket fehlt| packagistProxy
    drupalProxy --> drupal["Drupal.org"]
    packagistProxy --> packagist["Packagist"]
```

**Warum bleibt Packagist separat?** Mit Packagist als Gruppenmitglied erzeugte Nexus im Test für Drupal Scaffold 11.4.14 einen Archivpfad mit der Version 11.4.9. Der Download endete mit HTTP 404. Der direkte Nexus-Packagist-Proxy lieferte das passende Archiv. [Testergebnisse](NEXUS-ADMIN-DE.md#geltungsbereich)

## In Nexus einrichten

1. Verwende eure vorhandenen Composer-Hosted-Repositories. Lege für Drupal und Packagist jeweils einen `composer (proxy)` an. Setze **Remote storage** für Drupal auf `https://packages.drupal.org/files/packages/8/` und für Packagist auf `https://repo.packagist.org/`.
2. Weise dem Drupal-Proxy die Routing-Regel `composer-drupal-stable` zu. Sie filtert Dev-Branches und lässt Composer `drupal/core` über Packagist beziehen. [Routing-Regel mit den drei Matchern](NEXUS-ADMIN-DE.md#1-routing-regel-für-stabile-drupal-releases-anlegen)
3. Lege `composer-drupal-intern` als `composer (group)` an. Wähle zuerst eure Hosted-Repositories und zuletzt den Drupal-Proxy als Mitglieder.
4. Falls Nexus eine Anmeldung verlangt, gib Entwicklung und CI `browse` und `read` auf die Gruppe und den Packagist-Proxy.

## Im Projekt verwenden

Ersetze die bisherigen Drupal- und Packagist-Einträge in der Projekt-`composer.json` durch diese Konfiguration und passe den Hostnamen an. Composer fragt die Gruppe zuerst ab. Findet es dort keinen Eintrag für den Paketnamen, fragt es den Nexus-Packagist-Proxy. Die letzte Zeile deaktiviert das öffentliche Standard-Repository.

```json
{
  "repositories": [
    { "type": "composer", "url": "https://nexus.example.org/repository/composer-drupal-intern/" },
    { "type": "composer", "url": "https://nexus.example.org/repository/composer-packagist/" },
    { "packagist.org": false }
  ]
}
```

Zum Prüfen in einem frischen Testprojekt mit diesen Einträgen:

```bash
composer --no-cache --no-plugins --no-scripts require --prefer-dist psr/log drupal/nbsp
```

Prüfe in der `composer.lock` das Feld `dist.url`: Für `drupal/nbsp` soll es auf `/repository/composer-drupal-intern/` zeigen, für `psr/log` und `drupal/core` auf `/repository/composer-packagist/`. Dieser Aufbau wurde auf Nexus 3.96.3-01 und 3.98.3-01 mit beiden Hosted-Repositories getestet. [Abnahme der Zwei-URL-Variante](NEXUS-ADMIN-DE.md#einfachere-variante-mit-zwei-nexus-urls)

Falls eure CI zwingend eine einzige Repository-URL benötigt, beschreibt die Admin-Anleitung auch diesen Aufbau. [Anleitung für eine gemeinsame URL](NEXUS-ADMIN-DE.md)
