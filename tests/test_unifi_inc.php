<?php

declare(strict_types=1);

if (!function_exists('gettext')) {
    function gettext(string $s): string { return $s; }
}

$incPath = getenv('UNIFI_INC_PATH') ?: (__DIR__ . '/../src/etc/inc/plugins.inc.d/unifi.inc');
if (!file_exists($incPath)) {
    fwrite(STDERR, "FAIL: missing $incPath\n");
    exit(1);
}
require_once $incPath;

function assert_eq(mixed $actual, mixed $expected, string $msg): void
{
    if ($actual !== $expected) {
        fwrite(
            STDERR,
            "FAIL [$msg]:\n  actual:   " . json_encode($actual) . "\n  expected: " . json_encode($expected) . "\n"
        );
        exit(1);
    }
}

// 1. Disabled service produces no service / cron entries
$config = ['OPNsense' => ['unifi' => ['general' => ['enabled' => '0', 'scheduler_enabled' => '1']]]];
assert_eq(unifi_services(), [], 'disabled unifi_services');
assert_eq(unifi_cron(), [], 'disabled unifi_cron');

// 2. Weekly grid: nightly 02:00-04:00 all 7 days -> * for start and stop
$nightlyRow = '001100000000000000000000';
$nightlyBitmap = implode(',', array_fill(0, 7, $nightlyRow));
$config = [
    'OPNsense' => [
        'unifi' => [
            'general' => [
                'enabled' => '1',
                'scheduler_enabled' => '1',
                'schedule_mode' => 'weekly_grid',
                'weekly_bitmap' => $nightlyBitmap,
            ]
        ]
    ]
];
assert_eq(count(unifi_services()), 1, 'enabled unifi_services count');
assert_eq(
    unifi_cron(),
    [
        ['autocron' => ['/usr/local/etc/rc.d/unifi start', '00', '02', '*', '*', '*']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi stop', '00', '04', '*', '*', '*']],
    ],
    'weekly_grid nightly 02-04 all days'
);

// 3. Weekly grid: Mon-Fri 08:00-18:00 (1-5) + Sat-Sun 10:00-16:00 (0,6)
$wkday = str_repeat('0', 8) . str_repeat('1', 10) . str_repeat('0', 6);
$wkend = str_repeat('0', 10) . str_repeat('1', 6) . str_repeat('0', 8);
$mixedBitmap = implode(',', [$wkday, $wkday, $wkday, $wkday, $wkday, $wkend, $wkend]);
$config['OPNsense']['unifi']['general']['weekly_bitmap'] = $mixedBitmap;
assert_eq(
    unifi_cron(),
    [
        ['autocron' => ['/usr/local/etc/rc.d/unifi start', '00', '08', '*', '*', '1-5']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi start', '00', '10', '*', '*', '0,6']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi stop', '00', '16', '*', '*', '0,6']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi stop', '00', '18', '*', '*', '1-5']],
    ],
    'weekly_grid weekday + weekend grouping'
);

// 4. Weekly grid: Sunday 22:00 -> Monday 03:00 wraparound (NO Mon 00:00 glitch)
$empty = str_repeat('0', 24);
$monWrap = '111' . str_repeat('0', 21); // 00:00-03:00
$sunWrap = str_repeat('0', 22) . '11';  // 22:00-24:00
$wrapBitmap = implode(',', [$monWrap, $empty, $empty, $empty, $empty, $empty, $sunWrap]);
$config['OPNsense']['unifi']['general']['weekly_bitmap'] = $wrapBitmap;
assert_eq(
    unifi_cron(),
    [
        ['autocron' => ['/usr/local/etc/rc.d/unifi start', '00', '22', '*', '*', '0']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi stop', '00', '03', '*', '*', '1']],
    ],
    'weekly_grid Sunday->Monday midnight wraparound'
);

// 5. All 168h active or all 168h off -> empty cron jobs; malformed bitmap -> safe nightly fallback
$config['OPNsense']['unifi']['general']['weekly_bitmap'] = implode(',', array_fill(0, 7, str_repeat('1', 24)));
assert_eq(unifi_cron(), [], 'weekly_grid all 168h active');
$config['OPNsense']['unifi']['general']['weekly_bitmap'] = implode(',', array_fill(0, 7, str_repeat('0', 24)));
assert_eq(unifi_cron(), [], 'weekly_grid all 168h off');
$config['OPNsense']['unifi']['general']['weekly_bitmap'] = 'corrupt-value';
assert_eq(
    unifi_cron(),
    [
        ['autocron' => ['/usr/local/etc/rc.d/unifi start', '00', '02', '*', '*', '*']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi stop', '00', '04', '*', '*', '*']],
    ],
    'weekly_grid malformed bitmap fallback'
);

// 6. Daily window mode: overnight Friday 23:30 -> Saturday 05:15 shifts stop day to Saturday (6)
$config['OPNsense']['unifi']['general'] = [
    'enabled' => '1',
    'scheduler_enabled' => '1',
    'schedule_mode' => 'daily_window',
    'schedule_start_hour' => '23:30',
    'schedule_stop_hour' => '05:15',
    'days_mon' => '0',
    'days_tue' => '0',
    'days_wed' => '0',
    'days_thu' => '0',
    'days_fri' => '1',
    'days_sat' => '0',
    'days_sun' => '0',
];
assert_eq(
    unifi_cron(),
    [
        ['autocron' => ['/usr/local/etc/rc.d/unifi start', '30', '23', '*', '*', '5']],
        ['autocron' => ['/usr/local/etc/rc.d/unifi stop', '15', '05', '*', '*', '6']],
    ],
    'daily_window overnight day-shift Fri 23:30 -> Sat 05:15'
);

// Verify unifi_is_scheduled_active_at() across overnight Friday->Saturday window
// weekdayMon0: Mon=0 .. Fri=4, Sat=5, Sun=6
$gen = $config['OPNsense']['unifi']['general'];
assert_eq(unifi_is_scheduled_active_at($gen, 4, 23, 45), true, 'Fri 23:45 active');
assert_eq(unifi_is_scheduled_active_at($gen, 5, 2, 0), true, 'Sat 02:00 active from Fri overnight');
assert_eq(unifi_is_scheduled_active_at($gen, 5, 5, 15), false, 'Sat 05:15 stopped');
assert_eq(unifi_is_scheduled_active_at($gen, 5, 23, 45), false, 'Sat 23:45 inactive');

// 7. Bootup hook and XMLRPC HA sync registration
assert_eq(unifi_configure(), ['bootup' => ['unifi_configure_do']], 'bootup hook registered');
$sync = unifi_xmlrpc_sync();
assert_eq(count($sync), 1, 'xmlrpc sync registered');
assert_eq($sync[0]['section'], 'OPNsense.unifi', 'xmlrpc sync section');

echo "ALL PHP CRON TESTS PASSED\n";
