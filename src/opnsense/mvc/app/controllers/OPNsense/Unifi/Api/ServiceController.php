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
        $status = parent::reconfigureAction();
        $backend = new Backend();
        $backend->configdRun('cron restart');
        $backend->configdRun('unifi reconcile_schedule');
        return $status;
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
            'pid' => null,
            'version' => null,
            'uptime_seconds' => null,
            'uptime_human' => null,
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
}
