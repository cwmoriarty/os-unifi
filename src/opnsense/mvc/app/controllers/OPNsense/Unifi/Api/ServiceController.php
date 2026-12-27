<?php

namespace OPNsense\Unifi\Api;

use OPNsense\Base\ApiMutableServiceControllerBase;
use OPNsense\Core\Backend;

class ServiceController extends ApiMutableServiceControllerBase
{
    protected static $internalServiceClass = '\OPNsense\Unifi\General';
    protected static $internalServiceTemplate = 'OPNsense/Unifi';
    protected static $internalServiceEnabled = 'enabled';
    protected static $internalServiceName = 'unifi';

    public function statusAction()
    {
        $response = parent::statusAction();
        if ($response['status'] === 'disabled' || $response['status'] === 'unknown') {
            $response['status'] = 'stopped';
        }
        return $response;
    }

    public function reconfigureAction()
    {
        if (!$this->request->isPost()) {
            return array('status' => 'failed');
        }

        $backend = new Backend();
        $rcConfPath = '/etc/rc.conf.d/unifi';
        $beforeHash = is_file($rcConfPath) ? md5_file($rcConfPath) : '';

        $templateResult = trim($backend->configdpRun('template reload', array(static::$internalServiceTemplate)));
        if ($templateResult !== 'OK') {
            return array(
                'status' => 'failed',
                'status_msg' => 'Template generation failed for UniFi.',
            );
        }

        $afterHash = is_file($rcConfPath) ? md5_file($rcConfPath) : '';
        $runtimeChanged = ($beforeHash !== $afterHash);

        $backend->configdRun('cron restart');

        $enabled = $this->serviceEnabled();
        $schedulerEnabled = (string)($this->getModel())->getNodeByReference('scheduler_enabled') === '1';

        if (!$enabled) {
            if ($this->statusAction()['status'] === 'running') {
                $backend->configdRun('unifi stop');
            }
            return array('status' => 'ok');
        }

        if ($schedulerEnabled) {
            // Never start then immediately kill outside scheduled hours
            $backend->configdRun($runtimeChanged ? 'unifi reconcile_restart' : 'unifi reconcile_schedule');
            return array('status' => 'ok');
        }

        $isRunning = ($this->statusAction()['status'] === 'running');
        if ($runtimeChanged) {
            $backend->configdRun('unifi restart');
        } elseif (!$isRunning) {
            $backend->configdRun('unifi start');
        }

        return array('status' => 'ok');
    }

    public function truncateLogAction()
    {
        if ($this->request->isPost()) {
            $backend = new Backend();
            $response = $backend->configdRun('unifi truncate_log');
            return array('status' => 'ok', 'response' => trim($response));
        }
        return array('status' => 'failed');
    }

    public function compactDbAction()
    {
        if ($this->request->isPost()) {
            $backend = new Backend();
            $response = $backend->configdRun('unifi compact_db');
            return array('status' => 'ok', 'response' => trim($response));
        }
        return array('status' => 'failed');
    }

    public function versionAction()
    {
        $backend = new Backend();
        $version = trim($backend->configdRun('unifi version'));
        if (!empty($version) && $version !== 'unknown') {
            $releaseUrl = 'https://community.ui.com/releases?search=UniFi+Network+Application+' . urlencode($version);
        } else {
            $releaseUrl = 'https://community.ui.com/releases';
        }

        return array(
            'status' => (!empty($version) && $version !== 'unknown') ? 'ok' : 'not_found',
            'version' => (!empty($version) && $version !== 'unknown') ? $version : null,
            'release_url' => $releaseUrl,
        );
    }

    public function infoAction()
    {
        $backend = new Backend();
        $raw = trim($backend->configdRun('unifi info'));
        $decoded = json_decode($raw, true);
        if (is_array($decoded)) {
            return $decoded;
        }
        return array(
            'status' => 'stopped',
            'running' => false,
            'ready' => false,
            'pid' => null,
            'version' => null,
            'uptime_seconds' => null,
            'uptime_human' => null,
            'memory_mb' => null,
            'gui_port' => 8443,
            'release_url' => 'https://community.ui.com/releases',
        );
    }

    public function checkUpdatesAction()
    {
        $backend = new Backend();
        $raw = trim($backend->configdRun('unifi check_updates'));
        $decoded = json_decode($raw, true);
        if (is_array($decoded)) {
            return $decoded;
        }
        return array(
            'status' => 'error',
            'installed_version' => null,
            'latest_version' => null,
            'update_available' => false,
            'error' => 'Unable to parse version check response.',
            'release_url' => 'https://community.ui.com/releases',
        );
    }

    public function upgradeAction()
    {
        if ($this->request->isPost()) {
            $backend = new Backend();
            $response = trim($backend->configdRun('unifi upgrade'));
            $ok = ($response === 'started' || $response === 'running');
            return array(
                'status' => $ok ? 'ok' : 'failed',
                'state' => $response,
            );
        }
        return array('status' => 'failed');
    }

    public function upgradeStatusAction()
    {
        $backend = new Backend();
        $raw = trim($backend->configdRun('unifi upgrade_status'));
        $decoded = json_decode($raw, true);
        if (is_array($decoded)) {
            return $decoded;
        }
        return array('state' => 'idle', 'log' => '');
    }

    public function adminsAction()
    {
        $decoded = json_decode(trim((new Backend())->configdRun('unifi list_admins')), true);
        return is_array($decoded)
            ? $decoded
            : array('status' => 'error', 'admins' => array(), 'error' => 'Unable to read admins.');
    }

    public function resetPasswordAction()
    {
        if (!$this->request->isPost()) {
            return array('status' => 'error', 'error' => 'POST required.');
        }

        // ApiControllerBase parses JSON bodies into $_POST; fall back to raw JSON if empty
        $username = trim((string)$this->request->getPost('username', null, ''));
        $password = (string)$this->request->getPost('password', null, '');
        if ($username === '' && $password === '') {
            $body = $this->request->getJsonRawBody();
            if (is_array($body)) {
                $username = trim((string)($body['username'] ?? ''));
                $password = (string)($body['password'] ?? '');
            }
        }

        if ($username === '' || strlen($username) > 128 || preg_match('/^[A-Za-z0-9._@+\-]+$/', $username) !== 1) {
            return array('status' => 'error', 'error' => 'Invalid username.');
        }
        if (strlen($password) < 6 || strlen($password) > 256) {
            return array('status' => 'error', 'error' => 'Password must be at least 6 characters.');
        }

        $salt = strtr(base64_encode(random_bytes(12)), '+', '.');
        $hash = crypt($password, '$6$' . $salt . '$');
        if (!is_string($hash) || strpos($hash, '$6$') !== 0 || strlen($hash) < 60) {
            return array('status' => 'error', 'error' => 'Failed to hash password.');
        }

        $payloadFile = '/var/run/unifi-pwreset.json';
        $oldUmask = umask(0077);
        $written = @file_put_contents($payloadFile, json_encode(array('username' => $username, 'x_shadow' => $hash)));
        umask($oldUmask);
        if ($written === false) {
            return array('status' => 'error', 'error' => 'Failed to stage reset.');
        }
        @chmod($payloadFile, 0600);

        try {
            $decoded = json_decode(trim((new Backend())->configdRun('unifi reset_password')), true);
            return is_array($decoded)
                ? $decoded
                : array('status' => 'error', 'error' => 'Password reset failed.');
        } finally {
            @unlink($payloadFile);
        }
    }

    public function logAction()
    {
        $source = (string)$this->request->getQuery('source', null, 'server');
        $level = (string)$this->request->getQuery('level', null, 'all');
        if (!in_array($source, array('server', 'mongod', 'startup'), true)) {
            $source = 'server';
        }
        if (!in_array($level, array('all', 'critical', 'error', 'warn', 'info', 'debug'), true)) {
            $level = 'all';
        }
        $decoded = json_decode(trim((new Backend())->configdpRun('unifi log', array($source, $level))), true);
        return is_array($decoded)
            ? $decoded
            : array('status' => 'error', 'entries' => array(), 'counts' => array(), 'error' => 'Unable to read log.');
    }
}
