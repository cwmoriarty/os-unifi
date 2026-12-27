<?php

/*
 * Copyright (C) 2026 Chris Moriarty
 * Copyright (C) 2021 Michael Muenz <michael.muenz@max-it.de>
 * BSD 2-Clause License
 */

function unifi_services()
{
    global $config;

    $services = array();

    if (isset($config['OPNsense']['unifi']['general']['enabled']) &&
        (string)$config['OPNsense']['unifi']['general']['enabled'] === '1') {
        $services[] = array(
            'description' => gettext('UniFi Network'),
            'configd' => array(
                'restart' => array('unifi restart'),
                'start' => array('unifi start'),
                'stop' => array('unifi stop'),
            ),
            'name' => 'unifi',
            'pidfile' => '/var/run/unifi/unifi.pid',
        );
    }

    return $services;
}

function unifi_configure()
{
    return array(
        'bootup' => array('unifi_configure_do'),
    );
}

function unifi_configure_do($verbose = false)
{
    global $config;

    $general = $config['OPNsense']['unifi']['general'] ?? array();
    if (!is_array($general) || (string)($general['enabled'] ?? '0') !== '1') {
        return;
    }

    if ($verbose) {
        echo 'Starting UniFi Network...';
        flush();
    }

    $rcScript = '/usr/local/etc/rc.d/unifi';
    if (!is_executable($rcScript)) {
        if ($verbose) {
            echo "skipped.\n";
        }
        return;
    }

    if ((string)($general['scheduler_enabled'] ?? '0') === '1') {
        $weekdayMon0 = intval(date('N')) - 1;
        $hour = intval(date('G'));
        $minute = intval(date('i'));
        if (unifi_is_scheduled_active_at($general, $weekdayMon0, $hour, $minute)) {
            exec(escapeshellarg($rcScript) . ' onestart >/dev/null 2>&1');
        }
    } else {
        exec(escapeshellarg($rcScript) . ' onestart >/dev/null 2>&1');
    }

    if ($verbose) {
        echo "done.\n";
    }
}

function unifi_xmlrpc_sync()
{
    $result = array();
    $result[] = array(
        'description' => gettext('UniFi Network'),
        'section' => 'OPNsense.unifi',
        'id' => 'unifi',
        'services' => array('unifi'),
    );
    return $result;
}

function unifi_normalize_weekly_bitmap($bitmap)
{
    $defaultRow = '001100000000000000000000'; // 02:00-04:00
    if (!is_string($bitmap) || trim($bitmap) === '') {
        return array_fill(0, 7, $defaultRow);
    }
    $parts = explode(',', trim($bitmap));
    if (count($parts) !== 7) {
        return array_fill(0, 7, $defaultRow);
    }
    $rows = array();
    foreach ($parts as $part) {
        $p = trim($part);
        if (strlen($p) !== 24 || preg_match('/^[01]{24}$/', $p) !== 1) {
            return array_fill(0, 7, $defaultRow);
        }
        $rows[] = $p;
    }
    return $rows;
}

function unifi_format_cron_days(array $cronDays)
{
    $unique = array_values(array_unique(array_map('intval', $cronDays)));
    sort($unique, SORT_NUMERIC);
    if (count($unique) === 7) {
        return '*';
    }
    $joined = implode(',', $unique);
    if ($joined === '1,2,3,4,5') {
        return '1-5';
    }
    if ($joined === '0,6') {
        return '0,6';
    }
    return $joined;
}

function unifi_compile_weekly_bitmap($bitmap)
{
    $rows = unifi_normalize_weekly_bitmap($bitmap);
    $cronDayByRow = array(1, 2, 3, 4, 5, 6, 0); // Mon=1 .. Sat=6, Sun=0

    $activeHours = 0;
    for ($d = 0; $d < 7; $d++) {
        for ($h = 0; $h < 24; $h++) {
            if ($rows[$d][$h] === '1') {
                $activeHours++;
            }
        }
    }

    if ($activeHours === 0 || $activeHours === 168) {
        return array();
    }

    $events = array(); // "action|hh" => [cronDay, ...]
    for ($d = 0; $d < 7; $d++) {
        $prevDay = ($d + 6) % 7;
        for ($h = 0; $h < 24; $h++) {
            $cur = ($rows[$d][$h] === '1');
            $prev = ($h === 0) ? ($rows[$prevDay][23] === '1') : ($rows[$d][$h - 1] === '1');
            if ($cur && !$prev) {
                $key = sprintf('start|%02d', $h);
                $events[$key][] = $cronDayByRow[$d];
            } elseif (!$cur && $prev) {
                $key = sprintf('stop|%02d', $h);
                $events[$key][] = $cronDayByRow[$d];
            }
        }
    }

    $sortable = array();
    foreach ($events as $key => $days) {
        list($action, $hh) = explode('|', $key);
        $sortable[] = array(
            'order' => (($action === 'start') ? 0 : 100) + intval($hh),
            'job' => array(
                'autocron' => array(
                    '/usr/local/etc/rc.d/unifi ' . $action,
                    '00',
                    $hh,
                    '*',
                    '*',
                    unifi_format_cron_days($days),
                ),
            ),
        );
    }

    usort($sortable, function ($a, $b) {
        return $a['order'] <=> $b['order'];
    });

    $jobs = array();
    foreach ($sortable as $entry) {
        $jobs[] = $entry['job'];
    }
    return $jobs;
}

function unifi_parse_hhmm($raw, $fallbackHour, $fallbackMin)
{
    $s = is_string($raw) ? trim($raw) : '';
    if (preg_match('/^([01]?\d|2[0-3]):([0-5]\d)$/', $s, $m) === 1) {
        return array(sprintf('%02d', intval($m[1])), sprintf('%02d', intval($m[2])));
    }
    return array($fallbackHour, $fallbackMin);
}

function unifi_selected_weekdays_mon0(array $general)
{
    $fields = array('days_mon', 'days_tue', 'days_wed', 'days_thu', 'days_fri', 'days_sat', 'days_sun');
    $selected = array();
    foreach ($fields as $idx => $field) {
        if (!empty($general[$field]) && (string)$general[$field] === '1') {
            $selected[] = $idx;
        }
    }
    return $selected;
}

function unifi_is_scheduled_active_at(array $general, $weekdayMon0, $hour, $minute)
{
    $d = ((intval($weekdayMon0) % 7) + 7) % 7;
    $h = max(0, min(23, intval($hour)));
    $m = max(0, min(59, intval($minute)));
    $mode = !empty($general['schedule_mode']) ? (string)$general['schedule_mode'] : 'weekly_grid';

    if ($mode === 'daily_window') {
        $selectedMon0 = unifi_selected_weekdays_mon0($general);
        if (empty($selectedMon0)) {
            return false;
        }
        list($sh, $sm) = unifi_parse_hhmm($general['schedule_start_hour'] ?? '', '02', '00');
        list($eh, $em) = unifi_parse_hhmm($general['schedule_stop_hour'] ?? '', '04', '00');
        $startMins = intval($sh) * 60 + intval($sm);
        $stopMins = intval($eh) * 60 + intval($em);
        $nowMins = $h * 60 + $m;

        if ($startMins === $stopMins) {
            return in_array($d, $selectedMon0, true);
        }
        if ($stopMins > $startMins) {
            return in_array($d, $selectedMon0, true) && ($nowMins >= $startMins && $nowMins < $stopMins);
        }
        // Overnight window (e.g. 23:30 -> 05:15): active on start day >= startMins OR next day < stopMins
        if ($nowMins >= $startMins && in_array($d, $selectedMon0, true)) {
            return true;
        }
        $prevDay = ($d + 6) % 7;
        if ($nowMins < $stopMins && in_array($prevDay, $selectedMon0, true)) {
            return true;
        }
        return false;
    }

    $rows = unifi_normalize_weekly_bitmap($general['weekly_bitmap'] ?? '');
    return $rows[$d][$h] === '1';
}

function unifi_cron()
{
    global $config;

    $jobs = array();

    if (!isset($config['OPNsense']['unifi']['general']['enabled']) ||
        (string)$config['OPNsense']['unifi']['general']['enabled'] !== '1' ||
        !isset($config['OPNsense']['unifi']['general']['scheduler_enabled']) ||
        (string)$config['OPNsense']['unifi']['general']['scheduler_enabled'] !== '1') {
        return $jobs;
    }

    $general = $config['OPNsense']['unifi']['general'];
    $mode = !empty($general['schedule_mode']) ? (string)$general['schedule_mode'] : 'weekly_grid';

    if ($mode === 'daily_window') {
        $selectedMon0 = unifi_selected_weekdays_mon0($general);
        if (empty($selectedMon0)) {
            return array();
        }
        $cronDayByRow = array(1, 2, 3, 4, 5, 6, 0);
        list($startHour, $startMin) = unifi_parse_hhmm($general['schedule_start_hour'] ?? '', '02', '00');
        list($stopHour, $stopMin) = unifi_parse_hhmm($general['schedule_stop_hour'] ?? '', '04', '00');

        $startMins = intval($startHour) * 60 + intval($startMin);
        $stopMins = intval($stopHour) * 60 + intval($stopMin);
        if ($startMins === $stopMins) {
            return array();
        }

        $startCronDays = array();
        $stopCronDays = array();
        $overnightShift = ($stopMins < $startMins) ? 1 : 0;

        foreach ($selectedMon0 as $mon0) {
            $startCronDays[] = $cronDayByRow[$mon0];
            $stopCronDays[] = $cronDayByRow[($mon0 + $overnightShift) % 7];
        }

        $jobs[]['autocron'] = array(
            '/usr/local/etc/rc.d/unifi start',
            $startMin,
            $startHour,
            '*',
            '*',
            unifi_format_cron_days($startCronDays),
        );
        $jobs[]['autocron'] = array(
            '/usr/local/etc/rc.d/unifi stop',
            $stopMin,
            $stopHour,
            '*',
            '*',
            unifi_format_cron_days($stopCronDays),
        );
        return $jobs;
    }

    return unifi_compile_weekly_bitmap($general['weekly_bitmap'] ?? '');
}
