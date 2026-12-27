#!/usr/local/bin/php
<?php

/*
 * Aligns the running state of UniFi Network with the active schedule window on reconfigure.
 */

$configPath = getenv('OPNSENSE_CONFIG_XML') ?: '/conf/config.xml';
$incPath = getenv('UNIFI_INC_PATH') ?: '/usr/local/etc/inc/plugins.inc.d/unifi.inc';
$rcScript = getenv('UNIFI_RC_SCRIPT') ?: '/usr/local/etc/rc.d/unifi';
$restartIfRunning = in_array('--restart-if-running', $argv ?? array(), true);

if (!file_exists($configPath) || !file_exists($incPath)) {
    exit(0);
}

require_once $incPath;

$xml = @simplexml_load_file($configPath);
if ($xml === false || !isset($xml->OPNsense->unifi->general)) {
    exit(0);
}

$general = json_decode(json_encode($xml->OPNsense->unifi->general), true);
if (!is_array($general)) {
    exit(0);
}

if (($general['enabled'] ?? '0') !== '1' || ($general['scheduler_enabled'] ?? '0') !== '1') {
    exit(0);
}

// PHP date('N') returns 1 (Mon) through 7 (Sun)
$weekdayMon0 = intval(date('N')) - 1;
$hour = intval(date('G'));
$minute = intval(date('i'));

$shouldRun = unifi_is_scheduled_active_at($general, $weekdayMon0, $hour, $minute);

if (!is_executable($rcScript)) {
    exit(0);
}

exec(escapeshellarg($rcScript) . ' onestatus >/dev/null 2>&1', $out, $rc);
$isRunning = ($rc === 0);

if ($shouldRun && !$isRunning) {
    exec(escapeshellarg($rcScript) . ' onestart >/dev/null 2>&1');
} elseif ($shouldRun && $isRunning && $restartIfRunning) {
    exec(escapeshellarg($rcScript) . ' onerestart >/dev/null 2>&1');
} elseif (!$shouldRun && $isRunning) {
    exec(escapeshellarg($rcScript) . ' onestop >/dev/null 2>&1');
}
