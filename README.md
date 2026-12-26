# os-unifi-cwmoriarty

Self-contained OPNsense community package hosting Ubiquiti UniFi Network Application `11.1.61+` natively on FreeBSD (`openjdk25` + `mongodb70` + `snappyjava`, no Linuxulator, no PostgreSQL, no `unifi-core` / port `443`).

## Quick Install (on OPNsense as root)

```sh
fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh
```

To pin a specific release tag:

```sh
OS_UNIFI_REF=v11.1.61 fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/v11.1.61/install.sh | sh
```

To upgrade in place to the latest Ubiquiti release (with automatic `data/` backup and rollback on health-check failure):

```sh
fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh -s -- --upgrade
```

## Features

- **UniFi Network 11+ Native FreeBSD Runtime:** Extracts Ubiquiti's `uos-deb13-amd64` `.deb` (with `uosserver` OCI whiteout fallback), strips Linux binaries, converts the Spring Boot fat `ace.jar` to a thin standalone layout (`Main-Class: com.ubnt.ace.Launcher` + `lib/local/*.jar`), and runs natively on FreeBSD.
- **Fast Startup (JVM AppCDS):** Automatically creates a JVM Class Data Sharing archive (`work/unifi-appcds.jsa`) on first clean stop to speed up subsequent starts.
- **OPNsense MVC WebGUI (`Services -> Unifi`):**
  - **Controller Status:** Live running/stopped state, detected version, uptime, and a **(Check for new versions)** modal querying Ubiquiti's release feed with an async **Upgrade Now** button and live log output.
  - **Weekly Cron Scheduler:** Interactive 7x24 drag-to-paint weekly grid and Daily Window (`HH:MM` + active days) modes compiled to OPNsense `autocron` start/stop jobs.
  - **Maintenance:** Log truncation and MongoDB collection compaction.

## Development & Fast Remote Deploy

```sh
make test
make deploy-fast HOST=root@10.0.0.1
```

## Licensing & Redistribution

This repository contains only BSD-2-Clause build scripts, FreeBSD `rc.d` configuration, and OPNsense MVC plugin code. Ubiquiti's proprietary UniFi binaries are never redistributed here; `install.sh` fetches them directly from Ubiquiti's official release servers on the user's firewall.
