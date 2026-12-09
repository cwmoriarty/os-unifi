# `os-unifi`: Single-Package UniFi Network 11+ Service for OPNsense

## 1. Intent and Why

Starting with UniFi Network `11.x` (`11.1.61`, released November 30, 2026), Ubiquiti retired the legacy standalone `unifi-controller` Debian package (`dl.ubnt.com/unifi/<version>/unifi_sysvinit_all.deb`), making `10.6.111` the last legacy standalone release. Self-hosted releases now ship through **UniFi OS Server (`uosserver` `6.0.24`+)** and Ubiquiti's UniFi OS Debian 13 package stream (`product=unifi`, `platform=uos-deb13-amd64` / `uos-deb13-arm64`).

On the target firewall (`10.0.0.1`, `OPNsense 27.1.b_228` on `FreeBSD 15.1-RELEASE-p8` `amd64`, 8 GB RAM, ZFS), `unifi10-10.6.111` runs natively on `openjdk25` and `mongodb70`, paired with upstream `os-unifi-maxit-2.0` (which only exposes a single `Enable` checkbox).

`os-unifi` consolidates the runtime and OPNsense integration into a **single project and `.pkg`** (`/Users/cwm/Documents/dev/os-unifi`) whose `Makefile`:
1. Extracts the UniFi Network `11.1.61`+ application payload from Ubiquiti's UOS packages in userspace without executing Linux binaries.
2. Runs UniFi Network `11.1.61`+ as a native FreeBSD JVM `rc.d` service (`openjdk25` + `mongodb70` + `snappyjava`), preserving existing controller data (`/usr/local/share/java/unifi/data`) across upgrades from `unifi10` + `os-unifi-maxit`.
3. Bundles a full OPNsense MVC WebGUI (`Services → UniFi Network`) with an interactive **Weekly Cron Scheduler** to start and stop the controller service across the week.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- **Single repository, `Makefile`, and `.pkg` (`[Builder Call]`):** Maintain `/Users/cwm/Documents/dev/os-unifi` producing `dist/os-unifi-<version>.pkg` (e.g., `os-unifi-11.1.61.pkg`).
- **Dual UOS extraction pipeline in `Makefile`:**
  - **Primary (`uos-deb13` `.deb`, ~159 MB):** Resolve from `https://fw-update.ui.com/api/firmware-latest?filter=eq~~product~~unifi&filter=eq~~channel~~release`, verify `SHA256` against pinned `distinfo.json`, and extract `./usr/lib/unifi` (`lib/ace.jar`, `webapps/`, `dl/`, `conf/`) from `data.tar.xz` without `dpkg`.
  - **Fallback (`uosserver` `6.0.24`+ ELF+ZIP OCI bundle, ~785 MB):** Scrape `https://ui.com/download` (or read a local `UOS_INSTALLER` path) and unpack the appended ZIP -> `image.tar` -> OCI layer blobs with `.wh.*` whiteout handling in userspace (matching the extraction logic in [extractor.py](file:///Users/cwm/Documents/dev/unifi-os-container/src/uos_container/extractor.py)) to pull `usr/lib/unifi/**`.
- **In-place upgrade path from `unifi10` + `os-unifi-maxit`:**
  - Preserve `/usr/local/share/java/unifi/data` (`system.properties`, keystore, backups, WiredTiger `db/`) and the `unifi` user (`uid=975`), declaring conflicts with `unifi9`, `unifi10`, `os-unifi-maxit`, and `os-unifi9-maxit`.
  - Reuse `//OPNsense/unifi/general` in `/conf/config.xml` so existing OPNsense settings carry forward.
- **OPNsense WebGUI + Weekly Cron Scheduler:**
  - Standard OPNsense service control bar (`updateServiceControlUI('unifi')`), editable `Controller URL` + `Open` button, and `UniFi Version` badge + `Release Notes` link (evolving from [general.volt](file:///Users/cwm/Documents/dev/opn-repo/net-mgmt/unifi-maxit/src/opnsense/mvc/app/views/OPNsense/Unifi/general.volt) and [index.html](file:///Users/cwm/Documents/dev/unifi-preview/index.html)).
  - **Weekly Cron Scheduler (`[Builder Call]`):** Support **both** scheduling modes from the mockup — defaulting to the **7×24 Weekly Grid** (`weekly_grid`, drag-to-paint + presets + keyboard navigation) with a toggle to **Daily Window** (`daily_window`, `HH:MM` start/stop + `Mon`–`Sun` pills) — compiling into OPNsense `autocron` jobs.
  - Resource limits & maintenance: `JVM Memory Heap Size` (MB), `MongoDB Quiet Mode`, `Device Inform Port` (`8080`), `HTTPS Management Port` (`8443`), `Truncate Logs`, and `Compact Database` (via `pymongo` / `mongosh` for MongoDB 7.0 compatibility).

### Non-Goals
- Running non-Network UniFi OS applications (`Protect`, `Talk`, `Access`, `InnerSpace`, `Matter`).
- Formatting as an upstream `freebsd/freebsd-ports` split port.

### Anti-Goals
- Loading FreeBSD `linuxulator` (`linux64` / `linux_base-rl9`) on the firewall.
- Binding port `443` or running a second `nginx` reverse proxy on OPNsense.
- Deleting or resetting `/usr/local/share/java/unifi/data` on upgrade, reinstall, or uninstall.

---

## 3. Constraints

- **Target Host:** `10.0.0.1` running `OPNsense 27.1.b_228` (`amd64`) on `FreeBSD 15.1-RELEASE-p8`, 4 cores, 8 GB RAM, 215 GB free ZFS storage.
- **Installed Host Runtime Packages:**
  - `openjdk25` (`25.0.5.1+2.f.1_2`, `/usr/local/openjdk25/bin/java`)
  - `mongodb70` (`7.0.48`, `/usr/local/bin/mongod`)
  - `snappyjava` (`1.1.10.8_2`, `/usr/local/lib/libsnappyjava.so`) and `snappy` (`1.3.1_1`)
  - `python313` + `py313-pymongo` (`4.18.2_1`)
- **Verified `11.1.61` `ace.jar` Properties (from bytecode inspection):**
  - `138 MB` Spring Boot `3.5.12` fat jar (`Build-Jdk-Spec: 25`, `Main-Class: org.springframework.boot.loader.launch.JarLauncher`, `Start-Class: com.ubnt.ace.BootLauncher`, `com.ubnt.ace.Launcher` included).
  - `unifi.active.db.mode` defaults to `"mongo"` (`getProperty("unifi.active.db.mode", "mongo")`) when `-Dunifi.active.db.mode=postgresql` is not passed.
  - Standalone `!unifi-os` Spring profile remains present when `-Dunifi.core.enabled=false` and `-Dspring.profiles.active=unifi-os` is omitted.
  - `BOOT-INF/lib/snappy-java-1.1.10.8.jar` ships `FreeBSD/x86_64/libsnappyjava.so`, and passing `-Dorg.xerial.snappy.lib.path=/usr/local/lib -Dorg.xerial.snappy.lib.name=libsnappyjava.so` binds directly to FreeBSD 15's native `/usr/local/lib/libsnappyjava.so` without repacking `ace.jar`.
- **Styling:** Native OPNsense Bootstrap 3 / Volt form styling (compatible with default and dark themes `cicada` / `rebellion`), using the `milkweed.app` green accent (`#2d6a4f` light / `#74c69d` dark) for active schedule cells, pills, and indicators.

---

## 4. Approaches Considered

1. **Approach 1 — Native FreeBSD JVM Single Package (Selected):**
   - Extract `/usr/lib/unifi` from Ubiquiti's `uos-deb13` `.deb` (or `uosserver 6.0.24`+ OCI layers), run `11.1.61` `ace.jar` natively on FreeBSD `openjdk25` + `mongodb70` + `snappyjava`, and bundle the runtime, `rc.d` service, and OPNsense MVC UI + weekly cron scheduler into one `os-unifi` `.pkg`.
   - *Trade-offs:* ~1 GB RAM, no Linux emulation, no port `443` clash, direct replacement for `unifi10` + `os-unifi-maxit`. Gated by an isolated cloned-data boot & login check (Section 6.2) before touching live `unifi10`.
2. **Approach 2 — Full `uosserver 6.0.24` Stack via FreeBSD `linuxulator` (Rejected):**
   - Unpack `unifi-core` (Linux Node24), `uos-agent`, `ulp-go`, `uid-agent`, and `dbus-daemon` and run them under `linux_base-rl9` + `postgresql14-server` + `mongodb70` + `nginx`.
   - *Why rejected:* Requires `linux64` kernel emulation on the firewall, 8 daemons (~2.5–3 GB RAM), systemd/D-Bus stubs, and port `443` remapping for UOS console features unnecessary for UniFi Network.
3. **Split FreeBSD Port + OPNsense Plugin (Rejected):**
   - *Why rejected:* User chose a single self-contained package (`Option 2`) for direct building and one-command `pkg add` deployment on OPNsense.

---

## 5. Architecture & Detailed Design

```mermaid
flowchart LR
    subgraph Build["Build Pipeline (Makefile)"]
        A["fw-update.ui.com (uos-deb13 .deb)"] --> C["resolve_and_extract.py"]
        B["ui.com/download (uosserver 6.0.24 ELF+ZIP)"] -. "fallback" .-> C
        C --> D["stage/ (/usr/local/share/java/unifi + MVC + rc.d)"]
        D --> E["pkg create -> os-unifi-11.1.61.pkg"]
    end

    subgraph Runtime["OPNsense Host (10.0.0.1)"]
        E --> F["Services -> UniFi Network (general.volt)"]
        F --> G["configd + unifi.inc (autocron)"]
        G --> H["/usr/local/etc/rc.d/unifi"]
        H --> I["openjdk25 (ace.jar) + mongodb70 (:27117)"]
    end
```

### 5.1 Project Layout (`/Users/cwm/Documents/dev/os-unifi`)

```text
/Users/cwm/Documents/dev/os-unifi/
├── Makefile                        # fetch, extract, stage, package, package-remote, verify-remote, deploy, test, clean
├── distinfo.json                   # Pinned version (11.1.61), source, URL, SHA256, file size
├── pkg-descr                       # Package description
├── docs/superpowers/specs/
│   └── 2026-12-09-os-unifi-design.md
├── scripts/
│   ├── resolve_and_extract.py      # Pure-Python resolver + SHA256 verifier + deb / uosserver OCI extractor
│   ├── stage_tree.sh               # Populates stage/ + +MANIFEST + +POST_INSTALL + +PRE_DEINSTALL
│   └── remote_verify.sh            # Runs non-disruptive cloned-DB boot + login test on 10.0.0.1
├── rc.d/
│   └── unifi                       # FreeBSD rc.d script (/usr/local/etc/rc.d/unifi)
├── src/
│   ├── etc/inc/plugins.inc.d/
│   │   └── unifi.inc               # unifi_services() + unifi_cron()
│   └── opnsense/
│       ├── mvc/app/
│       │   ├── controllers/OPNsense/Unifi/
│       │   │   ├── GeneralController.php
│       │   │   ├── Api/GeneralController.php
│       │   │   ├── Api/ServiceController.php
│       │   │   └── forms/general.xml
│       │   ├── models/OPNsense/Unifi/
│       │   │   ├── General.php
│       │   │   ├── General.xml
│       │   │   ├── ACL/ACL.xml
│       │   │   └── Menu/Menu.xml
│       │   └── views/OPNsense/Unifi/
│       │       └── general.volt    # WebGUI + 7x24 Weekly Grid & Daily Window scheduler
│       ├── scripts/OPNsense/Unifi/
│       │   ├── version.sh          # Reads version from pkg / manifest.json / :8443/status
│       │   ├── compact_db.py       # Compacts MongoDB via pymongo (fallback mongosh)
│       │   ├── sync_props.py       # Syncs port_inform / port_gui / mongo_quiet into system.properties
│       │   └── reconcile_schedule.php # Aligns running state on save when scheduler_enabled=1
│       └── service/
│           ├── conf/actions.d/
│           │   └── actions_unifi.conf
│           └── templates/OPNsense/Unifi/
│               ├── +TARGETS
│               └── unifi           # Writes /etc/rc.conf.d/unifi
└── tests/
    ├── test_extractor.py           # Tests deb ar+tar.xz extraction and uosserver ELF+ZIP OCI whiteout extraction
    └── test_cron_compiler.py       # Tests weekly bitmap & daily window cron compilation (PHP CLI / Python parity)
```

### 5.2 `Makefile` & UOS Extraction (`scripts/resolve_and_extract.py`)

- **Pinned Reproducible Builds + Easy Version Bumps:**
  - `distinfo.json` pins `version` (`11.1.61`), `upstream_version` (`v11.1.61-38169-1`), `arch` (`amd64`), `source` (`uos-deb13`), `url`, `sha256`, and `size`.
  - `make update-distinfo` queries `fw-update.ui.com` (or `--source uosserver` against `https://ui.com/download`) to bump `distinfo.json` automatically when Ubiquiti ships a new `11.x` release.
- **Extraction Rules:**
  - **`uos-deb13` mode:** Parses the Unix `ar` archive directly in Python (so it works identically on macOS, FreeBSD, and Linux without GNU `binutils`), streams `data.tar.xz` / `data.tar.zst` / `data.tar.gz`, and extracts `./usr/lib/unifi/**` into `build/unifi/`.
  - **`uosserver` mode:** Opens the ELF+ZIP installer via `zipfile.ZipFile`, streams `image.tar`, reads `manifest.json`, extracts `usr/lib/unifi/**` across ordered OCI layers while applying `.wh..wh..opq` and `.wh.<name>` whiteouts.
  - Strips `lib/native` (Linux `.so` files) and any bundled Linux `bin/mongod`, normalizing permissions (`0755` dirs, `0644` files).
- **Packaging (`make package` / `make package-remote`):**
  - Stages all runtime and OPNsense files into `stage/` with `+MANIFEST`, `+POST_INSTALL`, and `+PRE_DEINSTALL`.
  - On FreeBSD/OPNsense, runs `pkg create -m stage -r stage -o dist` directly; when invoked from macOS via `make package-remote HOST=root@10.0.0.1`, syncs `stage/` to a scratch dir `/var/tmp/os-unifi-build` on `10.0.0.1`, invokes native FreeBSD `pkg create`, pulls `dist/os-unifi-11.1.61.pkg` back locally, and cleans `/var/tmp/os-unifi-build` without altering installed packages.

### 5.3 FreeBSD `rc.d` Service (`/usr/local/etc/rc.d/unifi`)

- Runs under `unifi` (`uid=975`, `gid=975` or existing `unifi` user), `chdir` `/usr/local/share/java/unifi`, `pidfile=/var/run/unifi/unifi.pid`.
- `start_precmd`:
  - Creates `/var/run/unifi` and `/usr/local/share/java/unifi/{data,logs,run,work}` owned by `unifi` if missing.
  - Runs `/usr/local/opnsense/scripts/OPNsense/Unifi/sync_props.py` so configured `port_inform` (`unifi.http.port`) and `port_gui` (`unifi.https.port`) exist in `data/system.properties` as well as JVM `-D` flags.
- JVM launch via `/usr/sbin/daemon -f -p ${pidfile}`:
  - Passes `-Dunifi.core.enabled=false -Dunifi.mongodb.service.enabled=false -Dunifi.rmq.enabled=false -Dunifi.active.db.mode=mongo -Dorg.xerial.snappy.lib.path=/usr/local/lib -Dorg.xerial.snappy.lib.name=libsnappyjava.so`, Java 25 `--add-opens` modules, and `${unifi_javaflags}` (`-Xmx<heap>M`, quiet DB args, ports).
- `stop_precmd` / `stop_postcmd`:
  - Sends clean `SIGTERM` to the JVM and waits for both Java and its child `mongod` process to flush WiredTiger tables and exit cleanly before returning.

### 5.4 Weekly Cron Scheduler & OPNsense MVC UI

- **Model (`General.xml` at `//OPNsense/unifi/general`):**
  - `enabled` (`BooleanField`, default `0`)
  - `scheduler_enabled` (`BooleanField`, default `0`)
  - `schedule_mode` (`OptionField`: `weekly_grid` [default], `daily_window`)
  - `weekly_bitmap` (`TextField`: 7 comma-separated 24-char `0`/`1` strings for `Mon`..`Sun`, default nightly `02:00–04:00`)
  - `schedule_start_hour` (`TextField`, default `02:00`), `schedule_stop_hour` (`TextField`, default `04:00`), `days_mon`..`days_sun` (`BooleanField`, default `1`)
  - `jvm_max_heap` (`IntegerField`/`TextField`, default `1024`), `mongo_quiet` (`BooleanField`, default `1`), `port_inform` (`PortField`/`TextField`, default `8080`), `port_gui` (`PortField`/`TextField`, default `8443`)
- **Cron Compiler (`unifi_cron()` in `unifi.inc`):**
  - Emits `autocron` jobs only when `enabled == 1` and `scheduler_enabled == 1`.
  - **`weekly_grid`:** Evaluates `(day, hour)` transitions against the preceding hour (wrapping `Mon 00:00` against `Sun 23:00`). `0 -> 1` emits `start` at `00 <HH>`; `1 -> 0` emits `stop` at `00 <HH>`. Merges matching `(action, hour)` across days into compact cron day expressions (`*`, `1-5`, `0,6`, or comma lists). Emits zero cron jobs if all 168 hours are `1` or all 168 hours are `0`.
  - **`daily_window`:** Emits minute-accurate `startMin startHour * * <days>` and `stopMin stopHour * * <days>`.
  - **Save Reconciliation:** When saving with `enabled == 1` and `scheduler_enabled == 1`, `ServiceController::reconfigureAction()` restarts `cron` and reconciles the daemon state with the current scheduled slot (while leaving manual Start/Stop toolbar clicks unrestricted between saves).

### 5.5 Package Manifest & Safe Upgrade Lifecycle

- **`+MANIFEST`:**
  - `name: "os-unifi"`, `version: "11.1.61"`, `origin: "opnsense/os-unifi"`, `arch: "freebsd:15:*"` (platform-independent `NO_ARCH` payload).
  - `deps`: `openjdk25`, `mongodb70`, `snappyjava`, `python313`, `py313-pymongo` (resolved dynamically against the target FreeBSD/OPNsense system's installed dependency versions during `pkg create`).
  - `conflicts`: `["unifi9", "unifi10", "os-unifi-maxit", "os-unifi9-maxit"]`.
- **Data Preservation Guarantee:**
  - `data/` is created by `+POST_INSTALL` / `rc.d` only if missing and is **excluded** from `pkg-plist` file hashes so `pkg delete os-unifi` or upgrades never remove `/usr/local/share/java/unifi/data`.

---

## 6. Verification, Contingency Boundary & Cutover Gate

> [!IMPORTANT]
> **Two-Stage Runtime Gate (`[Builder Call]`):** Before building the final package or touching the running `unifi10-10.6.111` service on `10.0.0.1`, we test `11.1.61` in an isolated sandbox (`/var/tmp/unifi11-verify`) on `10.0.0.1` against a **cloned copy** of `data/`.

1. **Local Automated Tests (`make test`):**
   - Unit tests covering `resolve_and_extract.py` (`.deb` `ar`+`tar.xz` extraction, SHA256 mismatch rejection, `uosserver` ELF+ZIP OCI whiteout handling) and `unifi_cron()` schedule compilation (overnight/Sunday-Monday wraparound, day range merging, `0h`/`168h` edge cases).
2. **Non-Disruptive Cloned-DB Sandbox Verification (`make verify-remote HOST=root@10.0.0.1`):**
   - Copies a snapshot of `/usr/local/share/java/unifi/data` into `/var/tmp/unifi11-verify/data`, rewrites `system.properties` inside the clone to bind loopback-only alternate ports (`unifi.http.port=18080`, `unifi.https.port=18443`, `unifi.db.port=27118`, `unifi.stun.port=13478`, `system_ip=127.0.0.1` so live LAN APs/switches never re-adopt to the test instance), and boots `11.1.61` `ace.jar`.
   - Verifies **three** criteria:
     1. Clean `10.6.111 -> 11.1.61` DB schema migration in `server.log` without fatal errors.
     2. `https://127.0.0.1:18443/status` returns `"up":true,"server_version":"11.1.61"`.
     3. Standalone WebGUI & local auth endpoint (`https://127.0.0.1:18443/manage` / `/api/login`) responds directly without redirecting to `unifi-core` SSO.
   - **Contingency Boundary (`[Builder Call]`):** If and only if criterion 1 or 3 fails because `11.1.61` requires PostgreSQL (`:5434`) or a `:11051` `unifi-core` gRPC response, pause before packaging and wire FreeBSD native `postgresql14-server` (port `5434`) and/or a minimal local Python `:11051` gRPC/auth stub into `os-unifi` (asking first if any new package would need to be installed on `10.0.0.1`). Tears down `/var/tmp/unifi11-verify` cleanly afterward.
3. **Manual Approval Gate Before Live Cutover (`[Builder Call]`):**
   - Automated execution stops once `dist/os-unifi-11.1.61.pkg` is built and passes `make test` + `make verify-remote`.
   - A `make deploy HOST=root@10.0.0.1` target handles live cutover **only when explicitly run/approved**:
     1. Uses `pkg create` on `10.0.0.1` to archive the currently installed `unifi10-10.6.111.pkg` and `os-unifi-maxit-2.0.pkg` into `/var/backups/os-unifi-rollback/`.
     2. Stops `unifi` and archives `/usr/local/share/java/unifi/data` to `/var/backups/os-unifi-rollback/unifi-data-pre11.tar.zst`.
     3. Removes `os-unifi-maxit` + `unifi10`, installs `os-unifi-11.1.61.pkg`, starts `unifi`, and verifies `:8443/status` + `/ui/unifi/general` (rolling back automatically if startup fails).

---

## 7. Left to the Builder

- Internal module structure of `scripts/resolve_and_extract.py`, `compact_db.py`, and `sync_props.py`.
- Exact `BootLauncher` CLI invocation (`-jar lib/ace.jar` vs `-jar lib/ace.jar start`), confirmed during the Step 6.2 sandbox boot.
- Responsive table/grid CSS refinements inside `general.volt` across OPNsense light and dark (`cicada` / `rebellion`) themes.
