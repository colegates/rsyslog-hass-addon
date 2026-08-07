# Home Assistant Add-on Repository

Home Assistant add-ons, built for a UniFi Dream Machine Pro on a home network.

## Add-ons

### [Syslog Collector](./syslog_collector)

An rsyslog server that writes plain per-host, per-day log files to
`/share/syslog/<HOSTNAME>/YYYY-MM-DD.log`. Built for collecting UniFi firewall,
DHCP, WAN and IDS/IPS events somewhere you can `grep` them.

No database, no index, no dashboards — just text files and a configurable
retention window.

Full documentation: [`syslog_collector/DOCS.md`](./syslog_collector/DOCS.md).

## Installing

In Home Assistant:

1. **Settings → Add-ons → Add-on Store**
2. **⋮** (top right) → **Repositories**
3. Paste this URL and click **Add**, then **Close**:

   ```
   https://github.com/colegates/rsyslog-hass-addon
   ```

4. Refresh the page if the new section does not appear (Ctrl-Shift-R).
5. Find **Syslog Collector** under *Colegates Home Assistant Add-ons* and click
   **Install**.

The first install takes a few minutes: there is no prebuilt image, so Home
Assistant builds the container on your host from the Dockerfile. That is
deliberate — nothing is pulled from a third-party registry.

6. Set `retention_days` on the **Configuration** tab if you want something other
   than 30.
7. **Start** the add-on, and turn on **Start on boot** and **Watchdog**.

## Checking it works before touching the UDM Pro

Send a test message from any Linux or macOS machine on the LAN, using your Home
Assistant host's IP:

```bash
logger -n 192.168.1.10 -P 514 -d "hello from $(hostname)"
```

Then confirm it landed — via the SSH add-on or the Samba share:

```bash
ls -la /share/syslog/
tail -f /share/syslog/*/$(date +%F).log
```

If your message is there, the collector is working. Anything that goes wrong
after this point is on the UniFi side.

## Pointing the UDM Pro at it

**Settings → System → Remote Logging** (called **Syslog Server** on older
firmware). Set the server to your Home Assistant host's IP, port **514**, and
save.

UniFi sends almost nothing by default, so also:

- Tick **Log** on each individual firewall rule you care about — including the
  DNS NAT-redirect rules. This is per rule; there is no global switch, and
  missing it is the usual reason "syslog isn't working".
- Enable logging under **Security → Threat Management** for IDS/IPS events.
- Leave **Debug** logging off unless you are actively troubleshooting.

Then watch the rules match:

```bash
tail -f /share/syslog/UDMPRO/$(date +%F).log | grep FW-RULE
```

### Disk usage

With firewall logging on, expect roughly **20–100 MB per day**. `/share` sits on
the Home Assistant data partition, so 30 days at the top of that range is around
3 GB. Lower `retention_days` if that is tight.

## Security

Syslog has no authentication and UDP messages are trivially spoofed. This
add-on accepts messages from anything that can reach port 514 on your Home
Assistant host — keep it on a trusted LAN and never expose 514 to the internet.

Message hostnames are sanitised before being used as directory names, so a
hostile sender cannot make rsyslog write outside `/share/syslog`. See the
security notes in [`DOCS.md`](./syslog_collector/DOCS.md#security-notes).

## Development

`.github/workflows/lint.yaml` runs on every push and pull request:

- [`frenck/action-addon-linter`](https://github.com/frenck/action-addon-linter)
  validates `config.yaml` and `build.yaml`.
- `shellcheck` checks `run.sh`.

Both are worth running before pushing. To build and exercise the add-on locally
with Docker:

```bash
cd syslog_collector
docker build --build-arg BUILD_FROM=ghcr.io/home-assistant/amd64-base:3.24 -t syslog-collector:test .
```

`run.sh` needs the Supervisor API to read its options, so a bare `docker run`
will report that retention could not be read and disable pruning — that is the
intended fail-safe, not a bug.

## Licence

MIT — see [LICENSE](./LICENSE).
