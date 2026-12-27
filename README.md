# os-unifi-cwmoriarty

Self-contained OPNsense community package hosting Ubiquiti UniFi Network Application `11.1.61+` natively on FreeBSD (`openjdk25`/`21`/`17` + `mongodb70`/`80` + `snappyjava`, no Linuxulator, no PostgreSQL, no `unifi-core` / port `443`). Works on OPNsense 24/25/26/27 (`amd64` and `arm64`).

## Quick Install (on OPNsense as root)

```sh
fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh
```

Pin a specific release tag:

```sh
OS_UNIFI_REF=v11.1.61 fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/v11.1.61/install.sh | sh
```

Upgrade in place to the latest Ubiquiti release (with automatic `data/` backup, health check, and rollback):

```sh
fetch -o - https://raw.githubusercontent.com/cwmoriarty/os-unifi/main/install.sh | sh -s -- --upgrade
```

> **Stock OPNsense dependencies:** Official OPNsense repos do not ship `openjdk25`, `mongodb70`, or `snappyjava`. When those packages are not present in enabled repos, `install.sh` automatically configures the OPNsense community `mimugmail` repo at `priority: 5` (below OPNsense's `11`, so core OPNsense packages are never overridden). Set `OS_UNIFI_NO_REPO=1` to skip repo configuration and install dependencies yourself.

## Features

- **UniFi Network 11+ Native FreeBSD Runtime:** Multi-threaded extraction of Ubiquiti's `uos-deb13-amd64` / `uos-deb13-arm64` `.deb` (with `uosserver` OCI whiteout fallback), Linux binary stripping, and `ZIP_STORED` fat-to-thin `ace.jar` conversion (`Main-Class: com.ubnt.ace.Launcher` + `lib/local/*.jar`).
- **Fast Startup & Packaging:**
  - OpenJDK 25 **AOT Cache** (JEP 514/515 `-XX:AOTCacheOutput` / `-XX:AOTCache`, with AppCDS fallback on JDK 17/21) accelerates scheduled controller restarts.
  - On-device local package builds use `pkg create -f tar` (< 1s instead of re-compressing 275 MB of JARs).
- **OPNsense MVC WebGUI (`Services -> Unifi`):**
  - **Controller Status:** Live running/starting/stopped state, detected version, uptime, RAM footprint, and a **(Check for new versions)** modal querying Ubiquiti's architecture-matched release feed.
  - **Self-Contained WebGUI Upgrades:** **Upgrade Now** runs asynchronously with live log streaming using locally installed scripts in `/usr/local/share/os-unifi-cwmoriarty/` — never executing remote shell scripts from GitHub — fetching only Ubiquiti's official SHA256-verified `.deb` with automatic `data/` backup and rollback.
  - **Weekly Cron Scheduler:** Interactive 7x24 drag-to-paint weekly grid (with current-hour marker and next-transition indicator) and Daily Window (`HH:MM` + active days) modes compiled to OPNsense `autocron` jobs, plus bootup schedule alignment and HA XMLRPC sync.
  - **Maintenance:** Log truncation and MongoDB collection compaction.

## Development & Fast Remote Deploy

```sh
make test
make deploy-fast HOST=root@10.0.0.1
```

## Licensing & Redistribution

This repository contains only BSD-2-Clause build scripts, FreeBSD `rc.d` configuration, and OPNsense MVC plugin code. Ubiquiti's proprietary UniFi binaries are never redistributed here; `install.sh` and the local WebGUI upgrader fetch them directly from Ubiquiti's official release servers on the user's firewall.
