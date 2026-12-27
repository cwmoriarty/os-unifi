{#
 # Copyright (c) 2026 Chris Moriarty
 # Copyright (c) 2021 Michael Muenz <m.muenz@max-it.de>
 # BSD 2-Clause License
 #}

<style>
    .os-unifi-box {
        --mw-accent: #2d6a4f;
        --mw-accent-hover: #23533d;
        --mw-accent-soft: rgba(45, 106, 79, 0.11);
        --mw-on-accent: #ffffff;
        --mw-grid-border: rgba(120, 144, 156, 0.32);
        --mw-surface-subtle: rgba(120, 144, 156, 0.08);
        --mw-err: #dc2626;
        --mw-warn: #b45309;
        --mw-log-head-bg: #f1f5f9;
        color-scheme: light dark;
    }
    @media (prefers-color-scheme: dark) {
        .os-unifi-box.os-unifi-auto-scheme {
            --mw-accent: #74c69d;
            --mw-accent-hover: #8fd4b2;
            --mw-accent-soft: rgba(116, 198, 157, 0.14);
            --mw-on-accent: #0c1f17;
            --mw-grid-border: rgba(148, 163, 184, 0.28);
            --mw-surface-subtle: rgba(148, 163, 184, 0.10);
            --mw-err: #f87171;
            --mw-warn: #fbbf24;
            --mw-log-head-bg: #262626;
        }
    }
    .os-unifi-box.os-unifi-dark {
        --mw-accent: #74c69d;
        --mw-accent-hover: #8fd4b2;
        --mw-accent-soft: rgba(116, 198, 157, 0.14);
        --mw-on-accent: #0c1f17;
        --mw-grid-border: rgba(148, 163, 184, 0.28);
        --mw-surface-subtle: rgba(148, 163, 184, 0.10);
        --mw-err: #f87171;
        --mw-warn: #fbbf24;
        --mw-log-head-bg: #262626;
    }
    .os-unifi-box input,
    .os-unifi-box select,
    .os-unifi-box button {
        accent-color: var(--mw-accent);
    }
    .os-unifi-box input:not([type="range"]):user-invalid {
        border-color: #dc2626;
        outline: 2px solid #dc2626;
    }
    .os-unifi-box :focus-visible {
        outline: 2px solid var(--mw-accent);
        outline-offset: 2px;
    }
    .os-unifi-visually-hidden {
        position: absolute;
        clip-path: inset(50%);
        overflow: hidden;
        width: 1px;
        height: 1px;
        margin: -1px;
        padding: 0;
        border: 0;
        white-space: nowrap;
    }
    .os-unifi-grid-chrome {
        user-select: none;
        -webkit-user-select: none;
    }
    .os-unifi-grid-scroll {
        overflow-x: auto;
        padding-bottom: 4px;
    }
    .os-unifi-grid-row {
        display: grid;
        grid-template-columns: 46px repeat(24, minmax(18px, 1fr));
        gap: 2px;
        align-items: center;
        min-width: 540px;
        margin-bottom: 2px;
    }
    .os-unifi-hour-lbl {
        grid-column: span 2;
        font-family: monospace;
        font-size: 12px;
        opacity: 0.75;
    }
    .os-unifi-day-btn {
        background: transparent;
        border: 1px solid transparent;
        border-radius: 3px;
        font-size: 12px;
        font-weight: 600;
        text-align: left;
        padding: 2px 4px;
        cursor: pointer;
        color: inherit;
    }
    .os-unifi-day-btn:hover {
        background: var(--mw-surface-subtle);
        border-color: var(--mw-grid-border);
    }
    .os-unifi-cell {
        height: 22px;
        width: 100%;
        border-radius: 2px;
        border: 1px solid var(--mw-grid-border);
        background-color: var(--mw-accent-soft);
        padding: 0;
        cursor: pointer;
        transition: background-color 90ms ease;
    }
    .os-unifi-cell[aria-pressed="true"] {
        background-color: var(--mw-accent);
        border-color: var(--mw-accent);
    }
    .os-unifi-cell:hover {
        filter: brightness(1.08);
    }
    .os-unifi-cell.is-now {
        box-shadow: inset 0 0 0 2px #d97706;
    }
    .os-unifi-preset-bar {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
        align-items: center;
        margin-bottom: 8px;
    }
    .os-unifi-day-pills {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
    }
    .os-unifi-day-pill {
        display: inline-flex;
        align-items: center;
        padding: 4px 10px;
        border-radius: 3px;
        border: 1px solid var(--mw-grid-border);
        background: var(--mw-surface-subtle);
        font-size: 12px;
        font-weight: 600;
        cursor: pointer;
        margin: 0;
    }
    .os-unifi-day-pill:has(:checked) {
        background-color: var(--mw-accent);
        border-color: var(--mw-accent);
        color: var(--mw-on-accent);
    }
    .os-unifi-cron-box {
        margin-top: 8px;
        padding: 8px 10px;
        border-radius: 3px;
        border: 1px solid var(--mw-grid-border);
        background: var(--mw-surface-subtle);
        font-family: monospace;
        font-size: 12px;
        white-space: pre;
        overflow-x: auto;
        line-height: 1.45;
    }
    .os-unifi-status-dot {
        display: inline-block;
        width: 9px;
        height: 9px;
        border-radius: 50%;
        background-color: #94a3b8;
        margin-right: 6px;
        vertical-align: middle;
    }
    .os-unifi-status-dot.is-running {
        background-color: var(--mw-accent);
    }
    .os-unifi-status-dot.is-starting {
        background-color: #d97706;
    }
    .os-unifi-status-meta {
        font-size: 12px;
        opacity: 0.72;
    }
    .os-unifi-check-link {
        background: none;
        border: 0;
        padding: 0;
        color: var(--mw-accent);
        font-weight: 600;
        cursor: pointer;
        text-decoration: underline;
    }
    .os-unifi-check-link:hover {
        color: var(--mw-accent-hover);
    }
    .os-unifi-modal-status {
        padding: 10px 12px;
        border-radius: 4px;
        border: 1px solid var(--mw-grid-border);
        background: var(--mw-surface-subtle);
        margin-bottom: 12px;
        font-weight: 600;
    }
    .os-unifi-modal-status.is-ok {
        border-color: var(--mw-accent);
        background: var(--mw-accent-soft);
    }
    #os_unifi_reset_pw_modal .form-control {
        max-width: none;
        width: 100%;
    }
    .os-unifi-user-row {
        display: flex;
        align-items: center;
        gap: 10px;
        margin-bottom: 14px;
    }
    .os-unifi-user-row .os-unifi-user-lbl {
        font-weight: 600;
        opacity: 0.78;
        margin: 0;
    }
    .os-unifi-user-name {
        padding: 3px 8px;
        border-radius: 3px;
        border: 1px solid var(--mw-grid-border);
        background: var(--mw-surface-subtle);
        color: inherit;
        font-size: 13px;
        font-weight: 600;
    }
    .os-unifi-pw-row {
        display: flex;
        gap: 8px;
        align-items: stretch;
    }
    .os-unifi-pw-row input {
        flex: 1 1 auto;
        min-width: 0;
    }
    .os-unifi-pw-err {
        color: var(--mw-err);
        font-size: 12px;
        font-weight: 600;
        margin-bottom: 10px;
    }
    .os-unifi-log-card {
        padding: 14px 16px;
        margin-top: 16px;
    }
    .os-unifi-log-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 10px;
        flex-wrap: wrap;
        margin-bottom: 10px;
    }
    .os-unifi-log-head {
        display: flex;
        align-items: baseline;
        gap: 10px;
        flex-wrap: wrap;
    }
    .os-unifi-log-head h4 {
        margin: 0;
        font-size: 14px;
        font-weight: 700;
    }
    .os-unifi-log-controls {
        display: flex;
        align-items: center;
        gap: 8px;
        flex-wrap: wrap;
    }
    .os-unifi-log-controls .form-control {
        width: auto;
        max-width: none;
        height: 28px;
        padding: 3px 8px;
        font-size: 12px;
    }
    .os-unifi-log-controls select.form-control {
        padding-right: 26px;
    }
    .os-unifi-log-controls input[type="search"] {
        width: 170px;
    }
    .os-unifi-log-wrap {
        overflow: auto;
        max-inline-size: 100%;
        max-block-size: min(380px, 55vh);
        border: 1px solid var(--mw-grid-border);
        border-radius: 3px;
        container-type: inline-size;
    }
    .os-unifi-log-table {
        width: 100%;
        border-collapse: separate;
        border-spacing: 0;
        font-size: 12px;
        --label-1: "Time";
        --label-2: "Level";
        --label-3: "Component";
        --label-4: "Message";
    }
    .os-unifi-log-table thead {
        position: sticky;
        inset-block-start: 0;
        z-index: 1;
        background: var(--mw-log-head-bg);
    }
    .os-unifi-log-table th,
    .os-unifi-log-table td {
        padding: 6px 8px;
        border-bottom: 1px solid var(--mw-grid-border);
        vertical-align: top;
        text-align: left;
    }
    .os-unifi-log-table th {
        font-weight: 600;
        white-space: nowrap;
    }
    .os-unifi-log-ts,
    .os-unifi-log-comp {
        font-family: monospace;
        white-space: nowrap;
    }
    .os-unifi-log-msg {
        word-break: break-word;
    }
    .os-unifi-lvl {
        display: inline-block;
        padding: 1px 6px;
        border-radius: 3px;
        font-family: monospace;
        font-size: 11px;
        font-weight: 700;
        letter-spacing: 0.02em;
        border: 1px solid var(--mw-grid-border);
        background: var(--mw-surface-subtle);
        white-space: nowrap;
    }
    .os-unifi-lvl.is-critical {
        color: #ffffff;
        background: #b91c1c;
        border-color: #b91c1c;
    }
    .os-unifi-lvl.is-error {
        color: var(--mw-err);
        border-color: var(--mw-err);
    }
    .os-unifi-lvl.is-warn {
        color: var(--mw-warn);
        border-color: var(--mw-warn);
    }
    .os-unifi-lvl.is-info {
        color: var(--mw-accent);
        border-color: var(--mw-accent);
    }
    .os-unifi-log-details {
        margin-top: 4px;
    }
    .os-unifi-log-details summary {
        cursor: pointer;
        font-size: 11px;
        color: var(--mw-accent);
        font-weight: 600;
    }
    .os-unifi-log-details pre {
        margin: 4px 0 0;
        padding: 6px 8px;
        border-radius: 3px;
        border: 1px solid var(--mw-grid-border);
        background: var(--mw-surface-subtle);
        color: inherit;
        font-family: monospace;
        font-size: 11px;
        white-space: pre-wrap;
        word-break: break-word;
        max-height: 220px;
        overflow: auto;
    }
    @container (width < 600px) {
        .os-unifi-log-table,
        .os-unifi-log-table thead,
        .os-unifi-log-table tbody,
        .os-unifi-log-table tr,
        .os-unifi-log-table th,
        .os-unifi-log-table td {
            display: block;
        }
        .os-unifi-log-table thead {
            display: none;
        }
        .os-unifi-log-table tr {
            padding: 8px;
            border-bottom: 1px solid var(--mw-grid-border);
        }
        .os-unifi-log-table td {
            padding: 2px 0;
            border-bottom: 0;
        }
        .os-unifi-log-table td:nth-child(1)::before { content: var(--label-1) ": "; font-weight: 600; opacity: 0.72; }
        .os-unifi-log-table td:nth-child(2)::before { content: var(--label-2) ": "; font-weight: 600; opacity: 0.72; }
        .os-unifi-log-table td:nth-child(3)::before { content: var(--label-3) ": "; font-weight: 600; opacity: 0.72; }
        .os-unifi-log-table td:nth-child(4)::before { content: var(--label-4) ": "; font-weight: 600; opacity: 0.72; }
    }
</style>

<div id="os_unifi_root" class="os-unifi-box os-unifi-auto-scheme">
    <div class="content-box clearfix" style="padding-bottom: 1.5em;">
        {{ partial("layout_partials/base_form", ['fields': generalForm, 'id': 'frm_general_settings']) }}
        <div class="col-md-12">
            <hr />
            <button class="btn btn-primary" id="saveAct" type="button">
                <b>{{ lang._('Save') }}</b> <i id="saveAct_progress"></i>
            </button>
            <span id="os_unifi_save_status" role="status" aria-live="polite" style="margin-left: 10px; font-weight: 600;"></span>
        </div>
    </div>

    <section class="content-box os-unifi-log-card" aria-labelledby="os_unifi_log_title">
        <div class="os-unifi-log-bar">
            <div class="os-unifi-log-head">
                <h4 id="os_unifi_log_title">{{ lang._('Logs') }}</h4>
                <span id="os_unifi_log_meta" class="os-unifi-status-meta" role="status" aria-live="polite"></span>
            </div>
            <div class="os-unifi-log-controls">
                <select id="os_unifi_log_source" class="form-control input-sm" aria-label="{{ lang._('Log source') }}">
                    <option value="server">{{ lang._('Controller') }}</option>
                    <option value="mongod">{{ lang._('MongoDB') }}</option>
                    <option value="startup">{{ lang._('Startup') }}</option>
                </select>
                <select id="os_unifi_log_level" class="form-control input-sm" aria-label="{{ lang._('Severity') }}">
                    <option value="all">{{ lang._('All levels') }}</option>
                    <option value="critical">{{ lang._('Critical') }}</option>
                    <option value="error">{{ lang._('Error+') }}</option>
                    <option value="warn">{{ lang._('Warning+') }}</option>
                    <option value="info">{{ lang._('Info+') }}</option>
                    <option value="debug">{{ lang._('Debug') }}</option>
                </select>
                <search>
                    <input type="search" id="os_unifi_log_search" class="form-control input-sm" aria-label="{{ lang._('Filter logs') }}" placeholder="{{ lang._('Filter') }}" autocorrect="off" autocapitalize="none" spellcheck="false">
                </search>
                <button type="button" class="btn btn-default btn-xs" id="os_unifi_log_refresh" aria-label="{{ lang._('Refresh logs') }}" title="{{ lang._('Refresh') }}">
                    <i class="fa fa-refresh" id="os_unifi_log_spinner"></i>
                </button>
            </div>
        </div>
        <div id="os_unifi_log_wrap" class="os-unifi-log-wrap" tabindex="0" role="region" aria-labelledby="os_unifi_log_title" style="display: none;">
            <table class="os-unifi-log-table">
                <thead>
                    <tr>
                        <th>{{ lang._('Time') }}</th>
                        <th>{{ lang._('Level') }}</th>
                        <th>{{ lang._('Component') }}</th>
                        <th>{{ lang._('Message') }}</th>
                    </tr>
                </thead>
                <tbody id="os_unifi_log_body"></tbody>
            </table>
        </div>
    </section>

    <div class="modal fade" id="os_unifi_version_modal" tabindex="-1" role="dialog" aria-labelledby="os_unifi_version_modal_title">
        <div class="modal-dialog" role="document">
            <div class="modal-content">
                <div class="modal-header">
                    <button type="button" class="close" data-dismiss="modal" aria-label="{{ lang._('Close') }}">
                        <span aria-hidden="true">&times;</span>
                    </button>
                    <h4 class="modal-title" id="os_unifi_version_modal_title">{{ lang._('UniFi Network Version Check') }}</h4>
                </div>
                <div class="modal-body">
                    <div id="os_unifi_modal_loading" style="display: none; padding: 12px 0;">
                        <i class="fa fa-spinner fa-pulse"></i> {{ lang._('Checking Ubiquiti release feed...') }}
                    </div>
                    <div id="os_unifi_modal_result" style="display: none;">
                        <div id="os_unifi_modal_banner" class="os-unifi-modal-status" role="status" aria-live="polite"></div>
                        <table class="table table-condensed" style="margin-bottom: 0;">
                            <tbody>
                                <tr>
                                    <th style="width: 38%;">{{ lang._('Installed') }}</th>
                                    <td id="os_unifi_modal_installed">--</td>
                                </tr>
                                <tr>
                                    <th>{{ lang._('Latest Available') }}</th>
                                    <td id="os_unifi_modal_latest">--</td>
                                </tr>
                                <tr>
                                    <th>{{ lang._('Channel / Platform') }}</th>
                                    <td id="os_unifi_modal_channel">--</td>
                                </tr>
                                <tr>
                                    <th>{{ lang._('Released') }}</th>
                                    <td id="os_unifi_modal_updated">--</td>
                                </tr>
                                <tr>
                                    <th>{{ lang._('Release Notes') }}</th>
                                    <td>
                                        <a id="os_unifi_modal_relnotes" href="https://community.ui.com/releases" target="_blank" rel="noopener noreferrer">
                                            {{ lang._('View on community.ui.com') }} <i class="fa fa-external-link"></i>
                                        </a>
                                    </td>
                                </tr>
                            </tbody>
                        </table>
                        <pre id="os_unifi_upgrade_log" class="os-unifi-cron-box" style="display: none; max-height: 180px; overflow-y: auto;"></pre>
                    </div>
                </div>
                <div class="modal-footer">
                    <button type="button" class="btn btn-success" id="os_unifi_modal_upgrade" style="display: none;">
                        <i class="fa fa-arrow-circle-up"></i> {{ lang._('Upgrade Now') }} <i id="os_unifi_upgrade_progress"></i>
                    </button>
                    <button type="button" class="btn btn-default" id="os_unifi_modal_recheck">
                        <i class="fa fa-refresh"></i> {{ lang._('Check Again') }}
                    </button>
                    <button type="button" class="btn btn-primary" data-dismiss="modal">{{ lang._('Close') }}</button>
                </div>
            </div>
        </div>
    </div>

    <div class="modal fade" id="os_unifi_reset_pw_modal" tabindex="-1" role="dialog" aria-labelledby="os_unifi_reset_pw_title">
        <div class="modal-dialog modal-sm" role="document" style="width: 380px; max-width: calc(100vw - 30px);">
            <div class="modal-content">
                <form id="os_unifi_reset_pw_form" method="post" aria-labelledby="os_unifi_reset_pw_title">
                    <div class="modal-header">
                        <button type="button" class="close" data-dismiss="modal" aria-label="{{ lang._('Close') }}">
                            <span aria-hidden="true">&times;</span>
                        </button>
                        <h4 class="modal-title" id="os_unifi_reset_pw_title">{{ lang._('Reset Admin Password') }}</h4>
                    </div>
                    <div class="modal-body">
                        <div id="os_unifi_pw_err" class="os-unifi-pw-err" role="status" aria-live="polite" style="display: none;"></div>
                        <div id="os_unifi_pw_fields" style="display: none;">
                            <div class="os-unifi-user-row">
                                <span class="os-unifi-user-lbl">{{ lang._('Username') }}</span>
                                <code id="os_unifi_admin_name" class="os-unifi-user-name"></code>
                                <select id="os_unifi_admin_select" name="username" aria-label="{{ lang._('Username') }}" class="form-control input-sm" autocomplete="username" style="display: none; flex: 1;" disabled></select>
                                <input type="text" id="os_unifi_admin_hidden" name="username" autocomplete="username" tabindex="-1" aria-hidden="true" class="os-unifi-visually-hidden">
                            </div>
                            <div class="form-group" style="margin-bottom: 0;">
                                <label for="os_unifi_new_password">{{ lang._('New Password') }}</label>
                                <div class="os-unifi-pw-row">
                                    <input type="password" id="os_unifi_new_password" name="new-password" class="form-control" autocomplete="new-password" enterkeyhint="done" minlength="6" maxlength="256" required>
                                    <button type="button" class="btn btn-default" id="os_unifi_toggle_new_pw" aria-pressed="false">{{ lang._('Show') }}</button>
                                </div>
                            </div>
                        </div>
                    </div>
                    <div class="modal-footer">
                        <button type="button" class="btn btn-default" data-dismiss="modal">{{ lang._('Cancel') }}</button>
                        <button type="submit" class="btn btn-primary" id="os_unifi_pw_submit" disabled>
                            {{ lang._('Reset Password') }} <i id="os_unifi_pw_progress"></i>
                        </button>
                    </div>
                </form>
            </div>
        </div>
    </div>
</div>

<script>
    $(function () {
        var DAYS = [
            { key: 'mon', label: '{{ lang._("Mon") }}', cron: 1 },
            { key: 'tue', label: '{{ lang._("Tue") }}', cron: 2 },
            { key: 'wed', label: '{{ lang._("Wed") }}', cron: 3 },
            { key: 'thu', label: '{{ lang._("Thu") }}', cron: 4 },
            { key: 'fri', label: '{{ lang._("Fri") }}', cron: 5 },
            { key: 'sat', label: '{{ lang._("Sat") }}', cron: 6 },
            { key: 'sun', label: '{{ lang._("Sun") }}', cron: 0 }
        ];

        // Detect OPNsense light vs dark theme (cicada, rebellion, opnsense-dark)
        (function detectTheme() {
            var root = document.getElementById('os_unifi_root');
            if (!root) return;
            var bg = window.getComputedStyle(document.body).backgroundColor || '';
            var m = bg.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/);
            if (m) {
                var lum = (0.2126 * Number(m[1]) + 0.7152 * Number(m[2]) + 0.0722 * Number(m[3])) / 255;
                root.classList.remove('os-unifi-auto-scheme');
                if (lum < 0.42) {
                    root.classList.add('os-unifi-dark');
                }
            }
        })();

        // Hide raw weekly_bitmap text row while keeping input#general.weekly_bitmap in DOM for getFormData
        $('#row_general\\.weekly_bitmap').addClass('os-unifi-visually-hidden');

        // 1. Controller URL + Open button row (no id on helper input so getFormData ignores it)
        var controllerRow = $(
            '<tr id="row_unifi_controller_url">' +
                '<td><div class="control-label"><b>{{ lang._("Controller URL") }}</b></div></td>' +
                '<td>' +
                    '<div class="input-group" style="max-width: 440px;">' +
                        '<input type="url" class="form-control" data-role="unifi-controller-url" aria-label="{{ lang._("Controller URL") }}" spellcheck="false" autocapitalize="none" autocorrect="off">' +
                        '<span class="input-group-btn">' +
                            '<a href="#" data-role="unifi-open-link" target="_blank" rel="noopener noreferrer" class="btn btn-default" style="font-weight: 600;">' +
                                '<i class="fa fa-external-link"></i> {{ lang._("Open") }}' +
                            '</a>' +
                        '</span>' +
                    '</div>' +
                '</td>' +
                '<td></td>' +
            '</tr>'
        );
        $('#row_general\\.enabled').after(controllerRow);

        var urlInput = controllerRow.find('[data-role="unifi-controller-url"]');
        var openLink = controllerRow.find('[data-role="unifi-open-link"]');

        function syncControllerUrl(portOverride) {
            var port = portOverride || $('#general\\.port_gui').val() || '8443';
            var def = 'https://' + window.location.hostname + ':' + port;
            if (!urlInput.data('user-edited')) {
                urlInput.val(def);
                openLink.attr('href', def);
            }
        }

        urlInput.on('input change', function () {
            urlInput.data('user-edited', true);
            var val = (urlInput.val() || '').trim();
            if (val && !/^https?:\/\//i.test(val)) {
                val = 'https://' + val;
            }
            openLink.attr('href', val || '#');
        });

        $('#general\\.port_gui').on('input change', function () {
            syncControllerUrl($(this).val());
        });
        syncControllerUrl('8443');

        // 2. Controller Status + Check for new versions modal trigger
        var statusRow = $(
            '<tr id="row_unifi_controller_status">' +
                '<td><div class="control-label"><b>{{ lang._("Controller Status") }}</b></div></td>' +
                '<td>' +
                    '<div style="display: flex; align-items: center; gap: 6px; flex-wrap: wrap;">' +
                        '<span data-role="unifi-status-dot" class="os-unifi-status-dot" aria-hidden="true"></span>' +
                        '<span data-role="unifi-status-text">{{ lang._("Checking status...") }}</span>' +
                        '<button type="button" data-role="unifi-check-versions" class="os-unifi-check-link">({{ lang._("Check for new versions") }})</button>' +
                        '<span data-role="unifi-status-meta" class="os-unifi-status-meta"></span>' +
                    '</div>' +
                '</td>' +
                '<td></td>' +
            '</tr>'
        );
        controllerRow.after(statusRow);

        var statusPollTimer = null;
        function clearStatusPoll() {
            if (statusPollTimer) {
                clearTimeout(statusPollTimer);
                statusPollTimer = null;
            }
        }

        function formatMemory(mb) {
            if (!mb || mb <= 0) return '';
            if (mb >= 1024) return (mb / 1024).toFixed(1) + ' GB RAM';
            return mb + ' MB RAM';
        }

        function refreshControllerStatus() {
            clearStatusPoll();
            ajaxGet('/api/unifi/service/info', {}, function (data, status) {
                var dot = statusRow.find('[data-role="unifi-status-dot"]');
                var textEl = statusRow.find('[data-role="unifi-status-text"]');
                var metaEl = statusRow.find('[data-role="unifi-status-meta"]');
                dot.removeClass('is-running is-starting');
                metaEl.text('');

                if (status !== 'success' || !data) {
                    textEl.text('{{ lang._("Status unavailable.") }}');
                    return;
                }
                var verPart = data.version ? ' (' + data.version + ')' : '';
                var memText = formatMemory(data.memory_mb);

                if (data.status === 'running') {
                    dot.addClass('is-running');
                    if (data.uptime_human) {
                        textEl.text('{{ lang._("Running") }}' + verPart + ' {{ lang._("for") }} ' + data.uptime_human + '.');
                    } else {
                        textEl.text('{{ lang._("Running") }}' + verPart + '.');
                    }
                    if (memText) metaEl.text('· ' + memText);
                } else if (data.status === 'starting') {
                    dot.addClass('is-starting');
                    if (data.uptime_human) {
                        textEl.text('{{ lang._("Starting") }}' + verPart + ' (' + data.uptime_human + ')...');
                    } else {
                        textEl.text('{{ lang._("Starting") }}' + verPart + '...');
                    }
                    if (memText) metaEl.text('· ' + memText);
                    statusPollTimer = setTimeout(refreshControllerStatus, 3000);
                } else {
                    textEl.text('{{ lang._("Stopped") }}' + verPart + '.');
                }
            });
        }

        function runVersionCheck() {
            $('#os_unifi_modal_loading').show();
            $('#os_unifi_modal_result').hide();
            $('#os_unifi_modal_recheck').prop('disabled', true);

            ajaxGet('/api/unifi/service/checkUpdates', {}, function (data, status) {
                $('#os_unifi_modal_loading').hide();
                $('#os_unifi_modal_result').show();
                $('#os_unifi_modal_recheck').prop('disabled', false);

                var banner = $('#os_unifi_modal_banner');
                banner.removeClass('is-ok');

                if (status !== 'success' || !data || data.status === 'error') {
                    var errMsg = (data && data.error) ? data.error : '{{ lang._("Unable to reach Ubiquiti release feed.") }}';
                    banner.text('{{ lang._("Version check failed:") }} ' + errMsg);
                    $('#os_unifi_modal_installed').text((data && data.installed_version) || '--');
                    $('#os_unifi_modal_latest').text('--');
                    $('#os_unifi_modal_channel').text('--');
                    $('#os_unifi_modal_updated').text('--');
                    $('#os_unifi_modal_relnotes').attr('href', (data && data.release_url) || 'https://community.ui.com/releases');
                    return;
                }

                $('#os_unifi_modal_installed').text(data.installed_version || '{{ lang._("Not detected") }}');
                var latestTxt = data.latest_version || '--';
                if (data.size_mb) latestTxt += ' (' + data.size_mb + ' MB)';
                $('#os_unifi_modal_latest').text(latestTxt);
                var chanTxt = (data.channel || 'release') + (data.platform ? ' · ' + data.platform : '');
                $('#os_unifi_modal_channel').text(chanTxt);
                $('#os_unifi_modal_updated').text(data.updated_at ? String(data.updated_at).slice(0, 10) : '--');
                $('#os_unifi_modal_relnotes').attr('href', data.release_url || 'https://community.ui.com/releases');

                if (data.update_available) {
                    banner.text('{{ lang._("Newer version available:") }} ' + data.latest_version);
                    $('#os_unifi_modal_upgrade').show();
                } else {
                    banner.addClass('is-ok');
                    banner.text('{{ lang._("Up to date.") }}');
                    $('#os_unifi_modal_upgrade').hide();
                }
            });
        }

        var upgradePollTimer = null;
        function stopUpgradePolling() {
            if (upgradePollTimer) {
                clearInterval(upgradePollTimer);
                upgradePollTimer = null;
            }
        }
        function pollUpgradeStatus() {
            ajaxGet('/api/unifi/service/upgradeStatus', {}, function (data, status) {
                if (status !== 'success' || !data) return;
                var logEl = $('#os_unifi_upgrade_log');
                if (data.log) {
                    logEl.text(data.log).show();
                    logEl.scrollTop(logEl[0].scrollHeight);
                }
                if (data.state === 'done') {
                    stopUpgradePolling();
                    $('#os_unifi_upgrade_progress').removeClass('fa fa-spinner fa-pulse');
                    $('#os_unifi_modal_upgrade').prop('disabled', false).hide();
                    $('#os_unifi_modal_recheck').prop('disabled', false);
                    $('#os_unifi_modal_banner').addClass('is-ok').text('{{ lang._("Upgrade complete.") }}');
                    refreshControllerStatus();
                } else if (data.state === 'failed') {
                    stopUpgradePolling();
                    $('#os_unifi_upgrade_progress').removeClass('fa fa-spinner fa-pulse');
                    $('#os_unifi_modal_upgrade').prop('disabled', false);
                    $('#os_unifi_modal_recheck').prop('disabled', false);
                    $('#os_unifi_modal_banner').removeClass('is-ok').text('{{ lang._("Upgrade failed. Previous version restored if backup existed.") }}');
                }
            });
        }

        statusRow.find('[data-role="unifi-check-versions"]').on('click', function () {
            stopUpgradePolling();
            $('#os_unifi_modal_upgrade').hide();
            $('#os_unifi_upgrade_log').hide().text('');
            $('#os_unifi_version_modal').modal('show');
            runVersionCheck();
        });
        $('#os_unifi_version_modal').on('hidden.bs.modal', stopUpgradePolling);
        $('#os_unifi_modal_recheck').on('click', runVersionCheck);
        $('#os_unifi_modal_upgrade').on('click', function () {
            var btn = $(this);
            btn.prop('disabled', true);
            $('#os_unifi_modal_recheck').prop('disabled', true);
            $('#os_unifi_upgrade_progress').addClass('fa fa-spinner fa-pulse');
            $('#os_unifi_modal_banner').removeClass('is-ok').text('{{ lang._("Upgrading UniFi Network Application...") }}');
            $('#os_unifi_upgrade_log').text('Starting upgrade...').show();
            ajaxCall('/api/unifi/service/upgrade', {}, function (data, status) {
                if (status === 'success' && data && data.status === 'ok') {
                    stopUpgradePolling();
                    upgradePollTimer = setInterval(pollUpgradeStatus, 2000);
                    pollUpgradeStatus();
                } else {
                    $('#os_unifi_upgrade_progress').removeClass('fa fa-spinner fa-pulse');
                    btn.prop('disabled', false);
                    $('#os_unifi_modal_recheck').prop('disabled', false);
                    $('#os_unifi_modal_banner').text('{{ lang._("Unable to start upgrade.") }}');
                }
            });
        });

        refreshControllerStatus();

        // 3. Interactive 7x24 Weekly Grid Row + Daily Window Days Row + Live Cron Preview Row
        var gridState = Array.from({ length: 7 }, function () {
            return Array.from({ length: 24 }, function (_, h) { return h >= 2 && h < 4; });
        });
        var isPainting = false;
        var paintValue = true;
        var activeCellEl = null;

        var gridRow = $(
            '<tr id="row_unifi_weekly_grid">' +
                '<td><div class="control-label"><b>{{ lang._("Weekly Schedule") }}</b></div></td>' +
                '<td>' +
                    '<fieldset style="border: 0; padding: 0; margin: 0; min-width: 0;">' +
                        '<legend class="os-unifi-visually-hidden">{{ lang._("Weekly 7x24 controller active hours") }}</legend>' +
                        '<div class="os-unifi-preset-bar">' +
                            '<span style="font-size: 12px; opacity: 0.8;">{{ lang._("Presets:") }}</span>' +
                            '<button type="button" class="btn btn-default btn-xs" data-preset="nightly">{{ lang._("Nightly 02–04") }}</button>' +
                            '<button type="button" class="btn btn-default btn-xs" data-preset="wknd">{{ lang._("Nightly + Weekend Day") }}</button>' +
                            '<button type="button" class="btn btn-default btn-xs" data-preset="workweek">{{ lang._("Mon–Fri 08–18") }}</button>' +
                            '<button type="button" class="btn btn-default btn-xs" data-preset="clear">{{ lang._("Clear") }}</button>' +
                        '</div>' +
                        '<div class="os-unifi-grid-scroll">' +
                            '<div class="os-unifi-grid-chrome">' +
                                '<div class="os-unifi-grid-row" aria-hidden="true">' +
                                    '<span></span>' +
                                    '<span class="os-unifi-hour-lbl">00</span><span class="os-unifi-hour-lbl">02</span>' +
                                    '<span class="os-unifi-hour-lbl">04</span><span class="os-unifi-hour-lbl">06</span>' +
                                    '<span class="os-unifi-hour-lbl">08</span><span class="os-unifi-hour-lbl">10</span>' +
                                    '<span class="os-unifi-hour-lbl">12</span><span class="os-unifi-hour-lbl">14</span>' +
                                    '<span class="os-unifi-hour-lbl">16</span><span class="os-unifi-hour-lbl">18</span>' +
                                    '<span class="os-unifi-hour-lbl">20</span><span class="os-unifi-hour-lbl">22</span>' +
                                '</div>' +
                                '<div data-role="unifi-week-grid" role="grid" aria-label="{{ lang._("Weekly controller active hours") }}"></div>' +
                            '</div>' +
                        '</div>' +
                        '<div style="font-size: 12px; opacity: 0.78; margin-top: 4px;">{{ lang._("Click or drag hours. Click a day to toggle.") }}</div>' +
                    '</fieldset>' +
                '</td>' +
                '<td></td>' +
            '</tr>'
        );
        $('#row_general\\.schedule_mode').after(gridRow);

        var dailyDaysRow = $(
            '<tr id="row_unifi_daily_days">' +
                '<td><div class="control-label"><b>{{ lang._("Active Days") }}</b></div></td>' +
                '<td><div class="os-unifi-day-pills" data-role="unifi-day-pills"></div></td>' +
                '<td></td>' +
            '</tr>'
        );
        $('#row_general\\.schedule_stop_hour').after(dailyDaysRow);

        var cronPreviewRow = $(
            '<tr id="row_unifi_cron_preview">' +
                '<td><div class="control-label"><b>{{ lang._("Active Cron Rules") }}</b></div></td>' +
                '<td>' +
                    '<div style="font-size: 12px; font-weight: 600;" data-role="unifi-hours-summary"></div>' +
                    '<pre class="os-unifi-cron-box" data-role="unifi-cron-preview"></pre>' +
                '</td>' +
                '<td></td>' +
            '</tr>'
        );
        dailyDaysRow.after(cronPreviewRow);

        var weekGridContainer = gridRow.find('[data-role="unifi-week-grid"]')[0];
        var cellMatrix = [];

        function setRovingFocus(targetEl, moveFocus) {
            if (activeCellEl) activeCellEl.tabIndex = -1;
            activeCellEl = targetEl;
            targetEl.tabIndex = 0;
            if (moveFocus) {
                targetEl.focus();
                targetEl.scrollIntoView({ block: 'nearest', inline: 'nearest' });
            }
        }

        var nowDate = new Date();
        var nowMon0 = (nowDate.getDay() + 6) % 7;
        var nowHour = nowDate.getHours();

        DAYS.forEach(function (day, dIdx) {
            var rowEl = document.createElement('div');
            rowEl.setAttribute('role', 'row');
            rowEl.className = 'os-unifi-grid-row';

            var dayBtn = document.createElement('button');
            dayBtn.type = 'button';
            dayBtn.className = 'os-unifi-day-btn';
            dayBtn.textContent = day.label;
            dayBtn.addEventListener('click', function () {
                var anyOff = gridState[dIdx].some(function (v) { return !v; });
                for (var h = 0; h < 24; h++) gridState[dIdx][h] = anyOff;
                syncScheduleUI();
            });
            rowEl.appendChild(dayBtn);

            cellMatrix[dIdx] = [];
            for (var h = 0; h < 24; h++) {
                (function (hourIdx) {
                    var cell = document.createElement('button');
                    cell.type = 'button';
                    cell.setAttribute('role', 'gridcell');
                    cell.className = 'os-unifi-cell' + (dIdx === nowMon0 && hourIdx === nowHour ? ' is-now' : '');
                    var hLabel = (hourIdx < 10 ? '0' + hourIdx : String(hourIdx)) + ':00';
                    cell.setAttribute('aria-label', day.label + ' ' + hLabel);
                    if (dIdx === nowMon0 && hourIdx === nowHour) {
                        cell.setAttribute('title', '{{ lang._("Current hour") }} (' + day.label + ' ' + hLabel + ')');
                    }
                    cell.setAttribute('aria-pressed', String(gridState[dIdx][hourIdx]));
                    cell.tabIndex = (dIdx === 0 && hourIdx === 2) ? 0 : -1;
                    if (dIdx === 0 && hourIdx === 2) activeCellEl = cell;

                    cell.addEventListener('pointerdown', function (ev) {
                        ev.preventDefault();
                        isPainting = true;
                        paintValue = !gridState[dIdx][hourIdx];
                        gridState[dIdx][hourIdx] = paintValue;
                        setRovingFocus(cell, false);
                        syncScheduleUI();
                    });
                    cell.addEventListener('pointerenter', function () {
                        if (!isPainting) return;
                        if (gridState[dIdx][hourIdx] !== paintValue) {
                            gridState[dIdx][hourIdx] = paintValue;
                            syncScheduleUI();
                        }
                    });
                    cell.addEventListener('keydown', function (ev) {
                        if (ev.key === ' ' || ev.key === 'Enter') {
                            ev.preventDefault();
                            gridState[dIdx][hourIdx] = !gridState[dIdx][hourIdx];
                            syncScheduleUI();
                        }
                    });

                    cellMatrix[dIdx][hourIdx] = cell;
                    rowEl.appendChild(cell);
                })(h);
            }
            weekGridContainer.appendChild(rowEl);
        });

        window.addEventListener('pointerup', function () { isPainting = false; });
        window.addEventListener('pointercancel', function () { isPainting = false; });

        // Edge-based directional spatial navigation on weekGridContainer
        weekGridContainer.addEventListener('keydown', function (ev) {
            if (ev.defaultPrevented || ev.altKey || ev.ctrlKey || ev.metaKey || ev.shiftKey) return;
            var dirMap = { ArrowRight: 'right', ArrowLeft: 'left', ArrowDown: 'down', ArrowUp: 'up' };
            var dir = dirMap[ev.key];
            if (!dir) return;

            var origin = ev.composedPath ? ev.composedPath()[0] : ev.target;
            if (!origin || origin.getAttribute('role') !== 'gridcell') return;
            if (origin.matches && origin.matches(':read-write, select, input[type="range"], [role="slider"]')) return;

            var candidates = Array.prototype.slice.call(
                weekGridContainer.querySelectorAll('[role="gridcell"]')
            ).filter(function (el) {
                return el !== origin && (typeof el.checkVisibility !== 'function' || el.checkVisibility());
            });

            var cur = origin.getBoundingClientRect();
            var tol = 2;
            var aligned = [];
            var fallback = [];

            candidates.forEach(function (el) {
                var r = el.getBoundingClientRect();
                var gap = -1;
                var overlaps = false;
                var perp = 0;

                if (dir === 'right' && r.left >= cur.right - tol) {
                    gap = Math.max(0, r.left - cur.right);
                    overlaps = Math.min(r.bottom, cur.bottom) > Math.max(r.top, cur.top);
                    perp = Math.abs((r.top + r.bottom) / 2 - (cur.top + cur.bottom) / 2);
                } else if (dir === 'left' && r.right <= cur.left + tol) {
                    gap = Math.max(0, cur.left - r.right);
                    overlaps = Math.min(r.bottom, cur.bottom) > Math.max(r.top, cur.top);
                    perp = Math.abs((r.top + r.bottom) / 2 - (cur.top + cur.bottom) / 2);
                } else if (dir === 'down' && r.top >= cur.bottom - tol) {
                    gap = Math.max(0, r.top - cur.bottom);
                    overlaps = Math.min(r.right, cur.right) > Math.max(r.left, cur.left);
                    perp = Math.abs((r.left + r.right) / 2 - (cur.left + cur.right) / 2);
                } else if (dir === 'up' && r.bottom <= cur.top + tol) {
                    gap = Math.max(0, cur.top - r.bottom);
                    overlaps = Math.min(r.right, cur.right) > Math.max(r.left, cur.left);
                    perp = Math.abs((r.left + r.right) / 2 - (cur.left + cur.right) / 2);
                }

                if (gap >= 0) {
                    if (overlaps) aligned.push({ el: el, gap: gap, perp: perp });
                    else fallback.push({ el: el, score: gap + 2.5 * perp });
                }
            });

            var best = null;
            if (aligned.length) {
                aligned.sort(function (a, b) { return (a.gap - b.gap) || (a.perp - b.perp); });
                best = aligned[0].el;
            } else if (fallback.length) {
                fallback.sort(function (a, b) { return a.score - b.score; });
                best = fallback[0].el;
            }

            if (!best) return; // preserve native viewport scrolling at grid boundaries
            ev.preventDefault();
            setRovingFocus(best, true);
        });

        // Build Daily Window day checkboxes with id="general.days_<key>" for OPNsense getFormData
        var pillsWrap = dailyDaysRow.find('[data-role="unifi-day-pills"]')[0];
        DAYS.forEach(function (day) {
            var lbl = document.createElement('label');
            lbl.setAttribute('for', 'general.days_' + day.key);
            lbl.className = 'os-unifi-day-pill';

            var chk = document.createElement('input');
            chk.type = 'checkbox';
            chk.id = 'general.days_' + day.key;
            chk.className = 'os-unifi-visually-hidden';
            chk.checked = true;
            chk.addEventListener('change', syncScheduleUI);

            var span = document.createElement('span');
            span.textContent = day.label;

            lbl.appendChild(chk);
            lbl.appendChild(span);
            pillsWrap.appendChild(lbl);
        });

        // Presets
        gridRow.find('[data-preset]').on('click', function () {
            var preset = $(this).data('preset');
            for (var d = 0; d < 7; d++) {
                for (var h = 0; h < 24; h++) {
                    if (preset === 'nightly') gridState[d][h] = (h >= 2 && h < 4);
                    else if (preset === 'wknd') gridState[d][h] = (h >= 2 && h < 4) || (d >= 5 && h >= 9 && h < 21);
                    else if (preset === 'workweek') gridState[d][h] = (d < 5 && h >= 8 && h < 18);
                    else gridState[d][h] = false;
                }
            }
            syncScheduleUI();
        });

        function parseBitmapIntoGrid(raw) {
            if (!raw || typeof raw !== 'string') return;
            var parts = raw.trim().split(',');
            if (parts.length !== 7) return;
            for (var d = 0; d < 7; d++) {
                if (!/^[01]{24}$/.test(parts[d])) return;
            }
            for (var r = 0; r < 7; r++) {
                for (var c = 0; c < 24; c++) {
                    gridState[r][c] = (parts[r].charAt(c) === '1');
                }
            }
        }

        function formatCronDays(dayList) {
            var uniq = Array.from(new Set(dayList)).sort(function (a, b) { return a - b; });
            if (uniq.length === 7) return '*';
            if (uniq.join(',') === '1,2,3,4,5') return '1-5';
            if (uniq.join(',') === '0,6') return '0,6';
            return uniq.join(',');
        }

        function syncScheduleUI() {
            for (var d = 0; d < 7; d++) {
                for (var h = 0; h < 24; h++) {
                    cellMatrix[d][h].setAttribute('aria-pressed', String(gridState[d][h]));
                }
            }
            var bitmap = gridState.map(function (row) {
                return row.map(function (v) { return v ? '1' : '0'; }).join('');
            }).join(',');
            $('#general\\.weekly_bitmap').val(bitmap);

            var schedOn = $('#general\\.scheduler_enabled').is(':checked');
            var mode = $('#general\\.schedule_mode').val() || 'weekly_grid';
            var isGrid = (mode === 'weekly_grid');

            var dailyRows = $('#row_general\\.schedule_start_hour, #row_general\\.schedule_stop_hour, #row_unifi_daily_days');
            gridRow.prop('hidden', !isGrid).prop('inert', !isGrid);
            if (isGrid) gridRow.show(); else gridRow.hide();

            dailyRows.each(function () {
                this.hidden = isGrid;
                this.inert = isGrid;
            });
            if (isGrid) dailyRows.hide(); else dailyRows.show();

            var summaryEl = cronPreviewRow.find('[data-role="unifi-hours-summary"]');
            var preEl = cronPreviewRow.find('[data-role="unifi-cron-preview"]');

            if (!schedOn) {
                summaryEl.text('{{ lang._("Scheduler disabled — service runs continuously while enabled") }}');
                preEl.text('# {{ lang._("Enable Scheduler above to activate weekly start/stop jobs") }}');
                return;
            }

            if (isGrid) {
                var active = 0;
                var events = {};
                for (var r = 0; r < 7; r++) {
                    var prevDay = (r + 6) % 7;
                    for (var c = 0; c < 24; c++) {
                        var cur = gridState[r][c];
                        if (cur) active++;
                        var prev = (c === 0) ? gridState[prevDay][23] : gridState[r][c - 1];
                        if (cur && !prev) {
                            var ks = 'start|' + c;
                            (events[ks] = events[ks] || []).push(DAYS[r].cron);
                        } else if (!cur && prev) {
                            var ke = 'stop|' + c;
                            (events[ke] = events[ke] || []).push(DAYS[r].cron);
                        }
                    }
                }
                var nextTxt = '';
                if (active > 0 && active < 168) {
                    var nd = new Date();
                    var curSlot = ((nd.getDay() + 6) % 7) * 24 + nd.getHours();
                    var curActive = gridState[Math.floor(curSlot / 24)][curSlot % 24];
                    for (var step = 1; step <= 168; step++) {
                        var sl = (curSlot + step) % 168;
                        var dd = Math.floor(sl / 24);
                        var hh = sl % 24;
                        if (gridState[dd][hh] !== curActive) {
                            var hhP = hh < 10 ? '0' + hh : String(hh);
                            nextTxt = ' · {{ lang._("Next") }} ' + (gridState[dd][hh] ? '{{ lang._("start") }}' : '{{ lang._("stop") }}') + ': ' + DAYS[dd].label + ' ' + hhP + ':00';
                            break;
                        }
                    }
                }
                summaryEl.text(active + 'h / 168h {{ lang._("active per week") }}' + nextTxt);
                if (active === 168) {
                    preEl.text('# {{ lang._("All 168 hours active — controller stays running") }}');
                } else if (active === 0) {
                    preEl.text('# {{ lang._("0 active hours selected") }}');
                } else {
                    var list = Object.keys(events).map(function (k) {
                        var sp = k.split('|');
                        var act = sp[0];
                        var hh = Number(sp[1]);
                        var hhStr = hh < 10 ? '0' + hh : String(hh);
                        var dStr = formatCronDays(events[k]);
                        return {
                            ord: (act === 'start' ? 0 : 100) + hh,
                            txt: '00 ' + hhStr + ' * * ' + (dStr + '     ').slice(0, 5) + ' /usr/local/etc/rc.d/unifi ' + act
                        };
                    }).sort(function (a, b) { return a.ord - b.ord; });
                    preEl.text(list.map(function (x) { return x.txt; }).join('\n'));
                }
            } else {
                var selStart = [];
                var selStop = [];
                var startVal = ($('#general\\.schedule_start_hour').val() || '02:00').trim();
                var stopVal = ($('#general\\.schedule_stop_hour').val() || '04:00').trim();
                var m1 = startVal.match(/^([01]?\d|2[0-3]):([0-5]\d)$/) || ['02:00', '02', '00'];
                var m2 = stopVal.match(/^([01]?\d|2[0-3]):([0-5]\d)$/) || ['04:00', '04', '00'];
                var sh = ('0' + m1[1]).slice(-2), sm = m1[2];
                var eh = ('0' + m2[1]).slice(-2), em = m2[2];
                var sMins = Number(sh) * 60 + Number(sm);
                var eMins = Number(eh) * 60 + Number(em);
                var shift = (eMins < sMins) ? 1 : 0;

                DAYS.forEach(function (day, idx) {
                    var el = document.getElementById('general.days_' + day.key);
                    if (el && el.checked) {
                        selStart.push(day.cron);
                        selStop.push(DAYS[(idx + shift) % 7].cron);
                    }
                });

                if (!selStart.length || sMins === eMins) {
                    summaryEl.text('0h / 168h {{ lang._("active per week") }}');
                    preEl.text('# {{ lang._("Select at least one active day and distinct start/stop times") }}');
                } else {
                    var dur = (eMins - sMins) / 60;
                    if (dur <= 0) dur += 24;
                    var total = Math.round(dur * selStart.length * 10) / 10;
                    summaryEl.text(total + 'h / 168h {{ lang._("active per week") }}');
                    preEl.text(
                        sm + ' ' + sh + ' * * ' + (formatCronDays(selStart) + '     ').slice(0, 5) + ' /usr/local/etc/rc.d/unifi start\n' +
                        em + ' ' + eh + ' * * ' + (formatCronDays(selStop) + '     ').slice(0, 5) + ' /usr/local/etc/rc.d/unifi stop'
                    );
                }
            }
        }

        $('#general\\.scheduler_enabled, #general\\.schedule_mode').on('change', syncScheduleUI);
        $('#general\\.schedule_start_hour, #general\\.schedule_stop_hour').on('input change', function () {
            this.setCustomValidity('');
            syncScheduleUI();
        }).on('blur', function () {
            var v = ($(this).val() || '').trim();
            if (v && !/^([01]?\d|2[0-3]):([0-5]\d)$/.test(v)) {
                this.setCustomValidity('{{ lang._("Use 24-hour HH:MM format, for example 02:00.") }}');
            }
        });

        // 4. Maintenance Row (Truncate Logs + Compact Database + Reset Admin Password)
        var maintRow = $(
            '<tr id="row_unifi_maintenance">' +
                '<td><div class="control-label"><b>{{ lang._("Maintenance") }}</b></div></td>' +
                '<td>' +
                    '<button class="btn btn-default btn-xs" type="button" id="btn_truncate_log">' +
                        '<i class="fa fa-trash-o"></i> {{ lang._("Truncate Logs") }} <i id="truncate_progress"></i>' +
                    '</button>' +
                    '&nbsp;' +
                    '<button class="btn btn-default btn-xs" type="button" id="btn_compact_db">' +
                        '<i class="fa fa-database"></i> {{ lang._("Compact Database") }} <i id="compact_progress"></i>' +
                    '</button>' +
                    '&nbsp;' +
                    '<button class="btn btn-default btn-xs" type="button" id="btn_reset_admin_pw">' +
                        '<i class="fa fa-key"></i> {{ lang._("Reset Admin Password") }}' +
                    '</button>' +
                    '<span id="maint_status" role="status" aria-live="polite" style="margin-left: 10px; font-size: 12px;"></span>' +
                '</td>' +
                '<td></td>' +
            '</tr>'
        );
        $('#row_general\\.port_gui').after(maintRow);

        function resetPwModalFields() {
            $('#os_unifi_new_password').val('').attr('type', 'password').removeAttr('aria-invalid');
            $('#os_unifi_toggle_new_pw').text('{{ lang._("Show") }}').attr('aria-pressed', 'false');
            $('#os_unifi_pw_err').hide().text('');
        }

        $('#os_unifi_new_password').on('input', function () {
            $(this).removeAttr('aria-invalid');
            $('#os_unifi_pw_err').hide();
        });

        $('#btn_reset_admin_pw').on('click', function () {
            resetPwModalFields();
            $('#os_unifi_pw_fields').hide();
            $('#os_unifi_pw_submit').prop('disabled', true);
            $('#os_unifi_reset_pw_modal').modal('show');

            ajaxGet('/api/unifi/service/admins', {}, function (data, status) {
                var admins = (status === 'success' && data && data.status === 'ok' && Array.isArray(data.admins)) ? data.admins : [];
                if (!admins.length) {
                    $('#os_unifi_pw_err').text((data && data.error) || '{{ lang._("Start UniFi first.") }}').show();
                    return;
                }
                var sel = $('#os_unifi_admin_select').empty();
                var hidden = $('#os_unifi_admin_hidden');
                if (admins.length === 1) {
                    sel.prop('disabled', true).hide();
                    hidden.prop('disabled', false).val(admins[0].name);
                    $('#os_unifi_admin_name').text(admins[0].name).show();
                } else {
                    admins.forEach(function (a) { sel.append($('<option>').val(a.name).text(a.name)); });
                    $('#os_unifi_admin_name').hide();
                    hidden.prop('disabled', true).val('');
                    sel.prop('disabled', false).show();
                }
                $('#os_unifi_pw_fields').show();
                $('#os_unifi_pw_submit').prop('disabled', false);
            });
        });

        $('#os_unifi_toggle_new_pw').on('click', function () {
            var inp = $('#os_unifi_new_password');
            var showing = inp.attr('type') === 'text';
            inp.attr('type', showing ? 'password' : 'text');
            $(this).text(showing ? '{{ lang._("Show") }}' : '{{ lang._("Hide") }}').attr('aria-pressed', String(!showing));
        });

        $('#os_unifi_reset_pw_modal').on('hidden.bs.modal', resetPwModalFields);

        $('#os_unifi_reset_pw_form').on('submit', function (ev) {
            ev.preventDefault();
            var sel = $('#os_unifi_admin_select');
            var username = (sel.prop('disabled') ? $('#os_unifi_admin_hidden').val() : sel.val() || '').trim();
            var pwInput = $('#os_unifi_new_password');
            var password = pwInput.val() || '';
            if (!username || password.length < 6) {
                pwInput.attr('aria-invalid', 'true').focus();
                $('#os_unifi_pw_err').text('{{ lang._("Password must be at least 6 characters.") }}').show();
                return;
            }
            $('#os_unifi_pw_submit').prop('disabled', true);
            $('#os_unifi_pw_progress').addClass('fa fa-spinner fa-pulse');
            $('#os_unifi_pw_err').hide();

            ajaxCall('/api/unifi/service/resetPassword', { username: username, password: password }, function (data, status) {
                $('#os_unifi_pw_progress').removeClass('fa fa-spinner fa-pulse');
                $('#os_unifi_pw_submit').prop('disabled', false);
                if (status === 'success' && data && data.status === 'ok') {
                    $('#os_unifi_reset_pw_modal').modal('hide');
                    $('#maint_status').text('{{ lang._("Password updated for") }} ' + username + '.');
                } else {
                    $('#os_unifi_pw_err').text((data && data.error) || '{{ lang._("Password reset failed.") }}').show();
                }
            });
        });

        // 5. Controller Logs viewer
        var logEntries = [];
        var logCounts = {};
        var LEVEL_LABELS = { critical: 'CRIT', error: 'ERROR', warn: 'WARN', info: 'INFO', debug: 'DEBUG' };

        function renderControllerLog() {
            var q = ($('#os_unifi_log_search').val() || '').trim().toLowerCase();
            var filtered = q ? logEntries.filter(function (e) {
                return (e.message || '').toLowerCase().indexOf(q) !== -1 ||
                    (e.component || '').toLowerCase().indexOf(q) !== -1 ||
                    (e.details || '').toLowerCase().indexOf(q) !== -1;
            }) : logEntries;

            var parts = [filtered.length + (filtered.length === 1 ? ' {{ lang._("entry") }}' : ' {{ lang._("entries") }}')];
            if (logCounts.critical) parts.push(logCounts.critical + ' {{ lang._("critical") }}');
            if (logCounts.error) parts.push(logCounts.error + ' {{ lang._("error") }}');
            if (logCounts.warn) parts.push(logCounts.warn + ' {{ lang._("warn") }}');
            $('#os_unifi_log_meta').text(parts.join(' · '));

            var tbody = document.getElementById('os_unifi_log_body');
            var wrap = document.getElementById('os_unifi_log_wrap');
            if (!tbody || !wrap) return;
            tbody.textContent = '';

            if (!filtered.length) {
                wrap.style.display = 'none';
                return;
            }

            var frag = document.createDocumentFragment();
            filtered.forEach(function (entry) {
                var tr = document.createElement('tr');

                var tdTime = document.createElement('td');
                tdTime.className = 'os-unifi-log-ts';
                tdTime.textContent = entry.time || '';
                if (entry.ts) tdTime.title = entry.ts;

                var tdLvl = document.createElement('td');
                var badge = document.createElement('span');
                var lvl = entry.level || 'info';
                badge.className = 'os-unifi-lvl is-' + lvl;
                badge.textContent = LEVEL_LABELS[lvl] || lvl.toUpperCase();
                tdLvl.appendChild(badge);

                var tdComp = document.createElement('td');
                tdComp.className = 'os-unifi-log-comp';
                tdComp.textContent = entry.component || '';

                var tdMsg = document.createElement('td');
                tdMsg.className = 'os-unifi-log-msg';
                var msgSpan = document.createElement('span');
                msgSpan.textContent = entry.message || '';
                tdMsg.appendChild(msgSpan);

                if (entry.details) {
                    var det = document.createElement('details');
                    det.className = 'os-unifi-log-details';
                    var sum = document.createElement('summary');
                    var lines = entry.details.split('\n').length;
                    sum.textContent = lines > 1 ? ('{{ lang._("Trace") }} (' + lines + ' {{ lang._("lines") }})') : '{{ lang._("Details") }}';
                    var pre = document.createElement('pre');
                    pre.textContent = entry.details;
                    det.appendChild(sum);
                    det.appendChild(pre);
                    tdMsg.appendChild(det);
                }

                tr.appendChild(tdTime);
                tr.appendChild(tdLvl);
                tr.appendChild(tdComp);
                tr.appendChild(tdMsg);
                frag.appendChild(tr);
            });
            tbody.appendChild(frag);
            wrap.style.display = 'block';
        }

        function refreshControllerLog() {
            var source = $('#os_unifi_log_source').val() || 'server';
            var level = $('#os_unifi_log_level').val() || 'all';
            $('#os_unifi_log_spinner').addClass('fa-spin');
            ajaxGet('/api/unifi/service/log', { source: source, level: level }, function (data, status) {
                $('#os_unifi_log_spinner').removeClass('fa-spin');
                if (status === 'success' && data && data.status === 'ok') {
                    logEntries = Array.isArray(data.entries) ? data.entries : [];
                    logCounts = data.counts || {};
                    renderControllerLog();
                } else {
                    logEntries = [];
                    logCounts = {};
                    $('#os_unifi_log_wrap').hide();
                    $('#os_unifi_log_meta').text((data && data.error) || '{{ lang._("Log unavailable") }}');
                }
            });
        }

        $('#os_unifi_log_source, #os_unifi_log_level').on('change', refreshControllerLog);
        $('#os_unifi_log_search').on('input', renderControllerLog);
        $('#os_unifi_log_refresh').on('click', refreshControllerLog);
        refreshControllerLog();

        $('#btn_truncate_log').on('click', function () {
            $('#truncate_progress').addClass('fa fa-spinner fa-pulse');
            ajaxCall('/api/unifi/service/truncateLog', {}, function (data) {
                $('#truncate_progress').removeClass('fa fa-spinner fa-pulse');
                $('#maint_status').text((data && data.response) ? data.response : '{{ lang._("Logs truncated") }}');
                refreshControllerLog();
            });
        });

        $('#btn_compact_db').on('click', function () {
            $('#compact_progress').addClass('fa fa-spinner fa-pulse');
            ajaxCall('/api/unifi/service/compactDb', {}, function (data) {
                $('#compact_progress').removeClass('fa fa-spinner fa-pulse');
                $('#maint_status').text((data && data.response) ? data.response : '{{ lang._("Compaction complete") }}');
            });
        });

        // Load saved configuration
        var data_get_map = { 'frm_general_settings': '/api/unifi/general/get' };
        mapDataToFormUI(data_get_map).done(function (data) {
            formatTokenizersUI();
            $('.selectpicker').selectpicker('refresh');
            var gen = (data && data.frm_general_settings && data.frm_general_settings.general) || {};
            if (gen.weekly_bitmap) {
                parseBitmapIntoGrid(gen.weekly_bitmap);
            }
            syncControllerUrl(gen.port_gui);
            syncScheduleUI();
        });

        updateServiceControlUI('unifi');

        $(document).on('click', '#service_status_container button, #service_status_container a', function () {
            setTimeout(refreshControllerStatus, 1800);
        });

        $('#saveAct').on('click', function () {
            syncScheduleUI();
            saveFormToEndpoint('/api/unifi/general/set', 'frm_general_settings', function () {
                $('#saveAct_progress').addClass('fa fa-spinner fa-pulse');
                $('#os_unifi_save_status').text('');
                ajaxCall('/api/unifi/service/reconfigure', {}, function () {
                    updateServiceControlUI('unifi');
                    refreshControllerStatus();
                    $('#saveAct_progress').removeClass('fa fa-spinner fa-pulse');
                    $('#os_unifi_save_status').text('{{ lang._("Saved") }}');
                    setTimeout(function () { $('#os_unifi_save_status').text(''); }, 2500);
                });
            });
        });
    });
</script>
