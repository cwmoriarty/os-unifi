#!/bin/sh
# Detect installed UniFi Network Application version

BASEDIR="${UNIFI_BASEDIR:-/usr/local/share/java/unifi}"
ver=""

if [ -f "${BASEDIR}/webapps/ROOT/app-unifi/manifest.json" ]; then
    ver=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' "${BASEDIR}/webapps/ROOT/app-unifi/manifest.json" 2>/dev/null | head -n 1)
fi

if [ -z "$ver" ] && [ -f "${BASEDIR}/webapps/ROOT/app-unifi/package.json" ]; then
    ver=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' "${BASEDIR}/webapps/ROOT/app-unifi/package.json" 2>/dev/null | head -n 1)
fi

if [ -z "$ver" ] && [ "${UNIFI_SKIP_PKG:-0}" != "1" ] && [ -x /usr/local/sbin/pkg ]; then
    ver=$(/usr/local/sbin/pkg query '%v' os-unifi-cwmoriarty 2>/dev/null | head -n 1 | sed -E 's/[_,].*//')
    if [ -z "$ver" ]; then
        ver=$(/usr/local/sbin/pkg query '%v' os-unifi 2>/dev/null | head -n 1 | sed -E 's/[_,].*//')
    fi
    if [ -z "$ver" ]; then
        ver=$(/usr/local/sbin/pkg query '%v' -g 'unifi[0-9]*' 2>/dev/null | head -n 1 | sed -E 's/[_,].*//')
    fi
fi

if [ -z "$ver" ] && [ -x /usr/local/bin/curl ]; then
    ver=$(/usr/local/bin/curl -sk -m 1 https://127.0.0.1:8443/status 2>/dev/null | sed -n 's/.*"server_version":"\([^"]*\)".*/\1/p')
fi

echo "${ver:-unknown}"
