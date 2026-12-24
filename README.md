# Homelab Monitoring

A Docker Compose homelab running on a laptop: Nginx, n8n, PostgreSQL, backups, Prometheus, Grafana, Discord alerts, and a MikroTik router monitored over SNMP.

Plan and progress: [project board](https://github.com/users/darisees/projects/2)

## What is running

| Service | Purpose | Access |
|---|---|---|
| Nginx | Reverse proxy, the only entry point | `https://*.localhost` |
| n8n | Workflow automation | https://n8n.localhost |
| n8n runner | Runs Code node scripts separately from n8n | Internal |
| PostgreSQL | Database for n8n | Internal |
| Backup | Saves the n8n database and files every 24 hours | Internal |
| Grafana | Dashboard | https://grafana.localhost |
| Prometheus | Collects metrics and keeps them for 15 days | Internal |
| node-exporter, cAdvisor, postgres-exporter | Metrics for the laptop, containers, and PostgreSQL | Internal |
| snmp-exporter | Reads the MikroTik router over SNMP | Internal |
| Alertmanager | Sends alerts to Discord | Internal |

## Architecture

```mermaid
flowchart TB
    browser([Browser]) -->|HTTPS| nginx[Nginx]
    nginx --> n8n[n8n]
    nginx --> grafana[Grafana]

    runner[n8n runner] --> n8n
    n8n --> postgres[(PostgreSQL)]
    backup[Backup] --> postgres

    grafana --> prometheus[(Prometheus)]
    n8n -->|metrics| prometheus
    prometheus --> exporters[Exporters]
    prometheus --> snmp[snmp-exporter]
    snmp -->|SNMP| router([MikroTik router])
    exporters --> postgres
    prometheus -->|alerts| alertmanager[Alertmanager]

    alertmanager --> discord([Discord])
    n8n -->|summary| discord
```

Each arrow points from the side that opens the connection. The exporters are node-exporter, cAdvisor, and postgres-exporter.

| Network | Members | Internet access |
|---|---|---|
| `proxy` | Nginx, n8n, Grafana | Yes |
| `database` | PostgreSQL, n8n, Backup, postgres-exporter | No |
| `runners` | n8n, n8n runner | No |
| `monitoring` | Prometheus, Alertmanager, Grafana, n8n, exporters, snmp-exporter | No |
| `alerting` | Alertmanager | Yes, to reach Discord |
| `router` | snmp-exporter | Yes, to reach the router |

- Ports 80 and 443 are only open on `127.0.0.1`, so other devices cannot reach them.
- PostgreSQL is on an internal network. n8n uses an account that is not a superuser, and postgres-exporter uses an account that can only read statistics.
- Prometheus has no login, so it is only reachable from the monitoring network. n8n is on that network too, so workflows can read metrics from `http://prometheus:9090`.
- Secrets live in `.env`, which is never committed.

## Getting started

You need Docker Engine and Docker Compose. On Windows, run everything inside WSL 2.

```bash
bash scripts/setup.sh
docker compose up -d --wait
```

`setup.sh` creates `.env` with random secrets (or adds any variables that are missing) and a local HTTPS certificate. Your browser will warn about the certificate because it is self-signed.

Keep a copy of `N8N_ENCRYPTION_KEY` from `.env` somewhere safe. Without that key, credentials stored in n8n cannot be decrypted.

## Running on Windows

WSL shuts down when it is idle, which also stops the containers. These settings in `%USERPROFILE%\.wslconfig` keep it running and limit its memory. Run `wsl --shutdown` once to apply them.

```ini
[general]
instanceIdleTimeout=-1

[wsl2]
memory=4GB
vmIdleTimeout=-1
```

Two optional Task Scheduler tasks, both run in PowerShell from the project folder. The first starts WSL when you sign in, and Docker then starts the containers:

```powershell
$login = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0
$start = New-ScheduledTaskAction -Execute conhost.exe -Argument '--headless wsl.exe -d Ubuntu --exec /bin/true'
Register-ScheduledTask 'Homelab - start WSL' -Action $start -Trigger $login -Settings $settings
```

The second pauses the homelab while a game is running and resumes it 5 minutes after the game is closed. Change the folders to match your games:

```powershell
$script = "$PWD\windows\pause-for-games.ps1"
$watch = New-ScheduledTaskAction -Execute conhost.exe -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" -GameFolders `"D:\SteamLibrary\steamapps\common;D:\Games`""
Register-ScheduledTask 'Homelab - pause for games' -Action $watch -Trigger $login -Settings $settings
```

Pausing shuts down all of WSL, so anything else open in Ubuntu is closed too.

## Monitoring

Open https://grafana.localhost and sign in as `admin` with the `GRAFANA_ADMIN_PASSWORD` from `.env`. The Homelab dashboard opens right away. It is loaded from `grafana/dashboards/homelab.json`, so change that file instead of editing the dashboard in Grafana.

<img src="docs/images/grafana-dashboard.jpg" alt="Grafana dashboard with panels for the laptop, containers, PostgreSQL, and the MikroTik router" width="700">

`GRAFANA_ADMIN_PASSWORD` is only read the first time Grafana starts. After that, change the password at https://grafana.localhost/profile/password.

CPU and RAM figures come from Linux inside WSL, not from Windows as a whole. Disk usage also covers the Windows C: and D: drives.

If the database already existed before monitoring was added, create the statistics account once:

```bash
bash scripts/setup.sh
docker compose up -d --wait
docker compose exec postgres sh /docker-entrypoint-initdb.d/20-monitoring.sh
```

## MikroTik router

Built with an RB951Ui-2nD (hAP) on RouterOS 6.49.24. RouterOS 7 was skipped because the router only has 16 MB of storage. The laptop is connected to port 2 with a LAN cable and uses the router's default address, `192.168.88.1`.

`setup.sh` creates `SNMP_COMMUNITY` in `.env`. Set the same value on the router, using the WinBox terminal, and replace `192.168.88.254` with the laptop's address:

```routeros
/interface wireless disable wlan1
/ip dhcp-server lease make-static [find address=192.168.88.254]
/snmp community set [find default=yes] name=VALUE_FROM_ENV addresses=192.168.88.254/32 read-access=yes write-access=no
/snmp set enabled=yes
/ip service disable telnet,ftp,api,api-ssl
```

- Only the laptop can read the metrics, and nobody can change settings over SNMP.
- SNMP v2c is not encrypted. That is acceptable here because the traffic only passes through the cable between the laptop and the router.
- Wi-Fi on the router is off because it is not used, and the factory default has no password.

On Windows, the cable can take over the internet connection from Wi-Fi even though the router has no internet. This keeps Wi-Fi first (PowerShell as administrator):

```powershell
Set-NetIPInterface -InterfaceAlias "Ethernet" -InterfaceMetric 500
```

To run the homelab without a router, remove `snmp-exporter` from `docker-compose.yml`, the `mikrotik` and `snmp-exporter` jobs from `prometheus/prometheus.yml`, and `snmp-exporter` from the ContainerDown rule.

## Discord alerts

Set `DISCORD_WEBHOOK_URL` in `.env` to the webhook of a Discord channel, then run `docker compose up -d --wait`.

| Alert | Fires when |
|---|---|
| ContainerDown | A container has been gone for more than 1 minute |
| ContainerUnhealthy | A health check has failed for more than 3 minutes, including when the last backup is too old |
| MetricsSourceDown | Prometheus has not been able to collect metrics for more than 2 minutes |
| HighMemoryUsage | WSL memory has been above 90% for 5 minutes |
| DiskAlmostFull | A disk has been above 90% for 10 minutes |
| RouterDown | The MikroTik router has not answered for more than 2 minutes |

A real alert and its recovery message, sent when the n8n runner was stopped and started again:

<img src="docs/images/discord-alert.jpg" alt="Discord card: container n8n-runner is down" width="440">
<img src="docs/images/discord-recovery.jpg" alt="Discord card: container n8n-runner is back up" width="350">

The rules are in `prometheus/rules/homelab.yml` and the message layout is in `alertmanager/discord.tmpl`. To try it out, stop a service, wait about 2 minutes, then start it again:

```bash
docker compose stop n8n-runner
docker compose start n8n-runner
```

Alerts are sent from this same laptop. If the laptop, Prometheus, or Alertmanager is down, no message goes out.

## Daily summary

An n8n workflow reads the metrics from Prometheus and sends one summary card to Discord per day. It checks for a run regularly instead of at one fixed time, because the laptop is not always on. A Remove Duplicates node keeps it to one card per day. The workflow lives in the n8n database, so it is included in the backups but not in this repository.

![n8n workflow: Schedule Trigger, Remove Duplicates, HTTP Request, Discord](docs/images/n8n-workflow.jpg)

<img src="docs/images/discord-summary.jpg" alt="Discord card: daily homelab summary" width="440">

## Backup and restore

The `backup` container checks every hour and makes a new backup if the last one is more than 24 hours old. A laptop is not always on, so a fixed schedule could be missed. Backups are stored in `backups/`, and the 7 most recent are kept.

```bash
docker compose exec backup backup.sh once   # back up now
./scripts/restore-test.sh                   # test a backup in a separate copy
./scripts/restore.sh                        # restore the latest backup, replacing current data
```

`restore-test.sh` makes a new backup, restores it into a separate copy, starts n8n from the result, and compares the row counts with the original. The original data is not touched.

The n8n encryption key is left out of the backups on purpose. Restoring on another computer needs the same `N8N_ENCRYPTION_KEY` in `.env`.

Backups are stored on the same laptop, so they do not protect against disk failure yet.

## What was tested

All of this was run on the laptop this project was built on.

| Test | Result |
|---|---|
| Restore a backup into a separate copy and compare row counts | Passed, took 29 seconds |
| Stop a container and wait for the Discord alert | Alert in under 2 minutes, recovery message about 1 minute after it was back |
| The C: drive went above 90% during normal use | Alert after 10 minutes, recovery message once it dropped |
| Start WSL from fully off with the scheduled task | n8n answered after 19 seconds |
| Open a real game, then close it | Homelab paused, then resumed on its own |
| Unplug the router's LAN cable, then plug it back in | Alert after 2 minutes, cleared on its own once the cable was back |
| Read the router with the community `public` or a wrong one | No answer |
| Open Grafana without signing in | Rejected |
| Reach the internet from Prometheus | Blocked |
| Read the n8n database with the statistics account | Denied |

Not tested yet: the memory alert has only been checked with sample data.
