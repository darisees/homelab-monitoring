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
| Grafana | Dashboard | https://grafana.localhost, and from a phone through Tailscale |
| Prometheus | Collects metrics and keeps them for 15 days | Internal |
| node-exporter, cAdvisor, postgres-exporter | Metrics for the laptop, containers, and PostgreSQL | Internal |
| snmp-exporter | Reads the MikroTik router over SNMP | Internal |
| Alertmanager | Sends alerts to Discord, and a heartbeat to Healthchecks.io | Internal |

## Architecture

![Architecture: the browser reaches n8n and Grafana through Nginx, a phone reaches Grafana through Tailscale, Prometheus collects metrics from the exporters, alerts and the daily summary go to Discord, and a heartbeat goes to Healthchecks.io](docs/images/architecture.svg)

Each arrow points from the side that opens the connection. postgres-exporter also connects to PostgreSQL, which is left out to keep the diagram readable.

| Network | Members | Internet access |
|---|---|---|
| `proxy` | Nginx, n8n, Grafana | Yes |
| `database` | PostgreSQL, n8n, Backup, postgres-exporter | No |
| `runners` | n8n, n8n runner | No |
| `monitoring` | Prometheus, Alertmanager, Grafana, n8n, exporters, snmp-exporter | No |
| `alerting` | Alertmanager | Yes, to reach Discord and Healthchecks.io |
| `router` | snmp-exporter | Yes, to reach the router |

- Ports 80, 443, and 8080 are only open on `127.0.0.1`, so other devices cannot reach them directly. Port 8080 leads to Grafana only and is used by [Tailscale](#remote-access-with-tailscale).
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

### On a new machine, with Ansible

The playbook in `ansible/` does all of this on an Ubuntu machine that has nothing installed yet: it installs Docker, gets the repository, runs `setup.sh`, starts the containers, and checks that n8n and Grafana answer.

```bash
sudo apt update && sudo apt install -y ansible git
git clone https://github.com/darisees/homelab-monitoring.git
cd homelab-monitoring
ansible-playbook -K -i ansible/inventory.ini ansible/install.yml
```

`-K` asks for your sudo password. Afterwards, fill in `DISCORD_WEBHOOK_URL`, `HEALTHCHECKS_PING_URL`, and `MIKROTIK_ADDRESS` in `.env` and run the playbook again. It only changes what is missing, so running it more than once is safe. To install on another machine over SSH, change `ansible/inventory.ini`.

The playbook does not copy existing data. To move that too, see [Backup and restore](#backup-and-restore).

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

<img src="docs/images/grafana-dashboard.png" alt="Grafana dashboard with panels for the laptop, containers, PostgreSQL, and the MikroTik router" width="800">

`GRAFANA_ADMIN_PASSWORD` is only read the first time Grafana starts. After that, change the password at https://grafana.localhost/profile/password.

CPU and RAM figures come from Linux inside WSL, not from Windows as a whole. Disk usage also covers the Windows C: and D: drives.

If the database already existed before monitoring was added, create the statistics account once:

```bash
bash scripts/setup.sh
docker compose up -d --wait
docker compose exec postgres sh /docker-entrypoint-initdb.d/20-monitoring.sh
```

## Remote access with Tailscale

[Tailscale](https://tailscale.com) connects the laptop and the phone in a private, encrypted network (a tailnet), so Grafana can be opened away from home without opening a port on the router.

```
Phone > Tailscale > laptop > Nginx (port 8080) > Grafana
```

1. Install Tailscale on both devices and sign in with the same account.
2. On the laptop, give the device a neutral name, then share port 8080 inside the tailnet:

```powershell
tailscale up --hostname=homelab
tailscale serve --bg --https=443 http://127.0.0.1:8080
```

The first `serve` command prints a link to turn on HTTPS certificates. After that, `tailscale serve status` shows the address. Serve starts again by itself after a restart. To stop sharing, run `tailscale serve --https=443 off`.

- Only devices signed in to the tailnet can open the address, and Grafana still asks for its own login.
- n8n is not shared, because it holds credentials.
- Funnel, which would make the address public, is not used.
- The device name ends up in a [public certificate log](https://tailscale.com/kb/1153/enabling-https), so do not use a name that says something about you.
- The laptop has to be on and awake.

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

![Discord cards side by side: container n8n-runner is down, then back up](docs/images/discord-alerts.png)

The rules are in `prometheus/rules/homelab.yml` and the message layout is in `alertmanager/discord.tmpl`. To try it out, stop a service, wait about 2 minutes, then start it again:

```bash
docker compose stop n8n-runner
docker compose start n8n-runner
```

A problem that is not solved is repeated every 12 hours, except RouterDown, which is repeated every 4 days because the router is not always connected.

## When the laptop itself is down

Alerts are sent from this same laptop, so they stop when the laptop, its internet, Prometheus, or Alertmanager is down. [Healthchecks.io](https://healthchecks.io) covers that from the outside:

1. The `Heartbeat` alert in Prometheus always fires on purpose.
2. Alertmanager passes it on to Healthchecks.io about every 5 minutes. It never goes to Discord.
3. When the heartbeat stops for too long, Healthchecks.io sends the warning to Discord.

To set it up, create a check on Healthchecks.io with a period of 1 day and a grace time of 1 hour, connect it to Discord, and put its ping URL in `HEALTHCHECKS_PING_URL` in `.env`. Then run `docker compose up -d --wait`.

The warning and the recovery, from a test with a shorter limit of 10 minutes:

![Discord cards from Healthchecks.io: homelab is down, then up again](docs/images/healthchecks-alerts.png)

One day is long on purpose. This laptop is turned off at night and pauses for games, and that should not cause a warning. On a machine that is always on, a few minutes is a better choice.

## Daily summary

An n8n workflow reads the metrics from Prometheus and sends one summary card to Discord per day. It checks for a run regularly instead of at one fixed time, because the laptop is not always on. A Remove Duplicates node keeps it to one card per day. The workflow lives in the n8n database, so it is included in the backups but not in this repository.

![n8n workflow: Schedule Trigger, Remove Duplicates, HTTP Request, Discord](docs/images/n8n-workflow.png)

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
| Stop Alertmanager for 11 minutes, with the Healthchecks.io limit set to 10 minutes | Warning in Discord 10 minutes after the last heartbeat, recovery message once it was back |
| The C: drive went above 90% during normal use | Alert after 10 minutes, recovery message once it dropped |
| Install on an empty Ubuntu 26.04 with the Ansible playbook | All 12 containers running after 7 minutes and 38 seconds, including downloads |
| Run the same playbook again | Nothing changed, took 11 seconds |
| Start WSL from fully off with the scheduled task | n8n answered after 19 seconds |
| Open a real game, then close it | Homelab paused, then resumed on its own |
| Unplug the router's LAN cable, then plug it back in | Alert after 2 minutes, cleared on its own once the cable was back |
| Read the router with the community `public` or a wrong one | No answer |
| Open Grafana from a phone on mobile data with Tailscale on | Dashboard opened with live data |
| Turn Tailscale off on the phone | No data could be loaded, and it came back once Tailscale was on again |
| Open Grafana without signing in | Rejected |
| Reach the internet from Prometheus | Blocked |
| Read the n8n database with the statistics account | Denied |

Not tested yet: the memory alert has only been checked with sample data.
