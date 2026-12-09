# `os-unifi` — UniFi Network Controller >11 Service and Scheduler for OPNsense

Single-package OPNsense service (`os-unifi`) for Ubiquiti UniFi Network Application `11.1.61`+.

Starting with UniFi Network 11, Ubiquiti retired the legacy standalone `unifi_sysvinit_all.deb` package in favor of UniFi OS Server (`uosserver` 6.0+) and UniFi OS Debian 13 packages (`uos-deb13`). `os-unifi` extracts the Java 25 Spring Boot runtime (`ace.jar` + web assets) directly in userspace, runs it natively on FreeBSD's `openjdk25` + `mongodb70` + `snappyjava` (no Linux binary emulation), and bundles an OPNsense WebGUI (`Services → UniFi Network`) with an interactive 7×24 weekly cron scheduler.

## Build & Verification Targets

```sh
# Run local Python unit tests + OPNsense PHP cron/lint tests
make test

# Fetch and SHA256-verify Ubiquiti's 11.1.61 payload and extract build/unifi/
make extract

# Or extract directly from a UniFi OS Server 6.0.24+ Linux ELF+ZIP binary:
make extract UOS_INSTALLER=/path/to/uosserver-linux-x64-6.0.24

# Non-disruptive cloned-DB sandbox check on 10.0.0.1 (ports 18080/18443/27118)
make verify-remote HOST=root@10.0.0.1

# Build dist/os-unifi-11.1.61.pkg (natively on FreeBSD, or remotely via OPNsense)
make package-remote HOST=root@10.0.0.1

# Cut over live on OPNsense (backs up old packages + data/ and auto-rolls back on error)
make deploy HOST=root@10.0.0.1

# Bump distinfo.json when Ubiquiti publishes a newer 11.x release
make update-distinfo
```

## Features

- **UOS Payload Extraction:** Pure-Python `ar` + `tar.xz` `.deb` unpacker (`fw-update.ui.com` `product=unifi`, `uos-deb13-amd64`) plus `uosserver` ELF+ZIP `image.tar` OCI layer unpacker with `.wh.*` whiteout handling.
- **Native FreeBSD Service:** `/usr/local/etc/rc.d/unifi` launches `ace.jar` in standalone (`!unifi-os`, `mongo`) mode on `openjdk25` with FreeBSD's native `libsnappyjava.so` and `mongodb70`.
- **Safe Data Preservation:** Preserves `/usr/local/share/java/unifi/data` and `//OPNsense/unifi/general` across upgrades from `unifi10` + `os-unifi-maxit`, and excludes `data/` from `plist` so package removal never deletes controller data.
- **Weekly Cron Scheduler:** Interactive 7×24 drag-to-paint weekly grid (plus a minute-accurate Daily Window mode) that compiles active slots into OPNsense `autocron` jobs.
