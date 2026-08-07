# Home Assistant Add-on: Syslog Collector

An rsyslog server for your Home Assistant box. It listens on port 514 and writes
what it receives to plain text files — one directory per sending host, one file
per day — so you can grep them.

There is no database, no index and no web UI. That is deliberate: for a handful
of devices, flat files and `grep` beat a log stack you also have to maintain.

## What it does

- Listens on **514/udp** and **514/tcp**.
- Writes to `/share/syslog/<HOSTNAME>/YYYY-MM-DD.log`.
- Deletes files older than the retention window, once a day.

Each line looks like this:

```
2026-08-07T21:00:00+01:00 UDMPRO kernel: [FW-RULE] DESCR="OpenDNS redirect" SRC=192.168.1.50 DST=208.67.222.123 DPT=53
```

That is: an ISO-8601 timestamp, the sending host, the syslog tag, then the
message. ISO-8601 sorts correctly as text, so `sort` and range comparisons on
these files do what you would expect.

## Configuration

```yaml
retention_days: 30
```

### Option: `retention_days`

How many days of logs to keep, per host. Accepts 1–365, default 30.

Retention **includes today**: `30` keeps today plus the previous 29 days, so
each host ends up with at most 30 daily files.

Pruning runs once when the add-on starts and every 24 hours after that. It only
deletes files it recognises as its own — files named exactly `YYYY-MM-DD.log`.
Anything else you leave in `/share/syslog` is left alone.

Pruning decides a file's age from the **date in its filename**, not from the
file's modification time. Restoring a Home Assistant backup rewrites every
modification time to the restore date, and an mtime-based prune would then
consider every old log brand new and keep it forever until the disk filled.

If the retention value is ever unreadable — for example the Supervisor API is
briefly unavailable at start-up — pruning switches **off** and logs an error
rather than guessing. Collection continues. Keeping too many logs is a much
smaller problem than deleting the wrong ones.

## Where the files land

```
/share/syslog/
├── UDMPRO/
│   ├── 2026-08-06.log
│   └── 2026-08-07.log
└── 192.168.1.20/
    └── 2026-08-07.log
```

`/share` is the standard Home Assistant share folder, so you can reach these
files from the **Samba** or **SSH** add-ons, or with the File Editor.

The directory name comes from the hostname in the syslog message. UniFi devices
often send an IP address rather than a name, so do not be surprised by a
directory called `192.168.1.20`.

The date in the **filename** comes from this add-on's clock at the moment the
message arrives. The timestamp **inside** each line is what the sending device
claimed. They will differ if a device's clock is wrong — which is the point: a
device with a bad clock cannot scatter entries across implausible dates, and
today's messages are always in today's file.

Files roll over at local midnight, using the timezone set in Home Assistant
(**Settings → System → General**). If Home Assistant does not supply one, the
add-on falls back to UTC and says so in its log.

## Pointing the UDM Pro at it

On the UniFi console: **Settings → System → Remote Logging**. On older firmware
this is called **Syslog Server**.

Enable it, set the server to your Home Assistant host's IP address and the port
to **514**, and save.

### Then turn some logging on

Out of the box UniFi sends almost nothing, and this is the step people miss.

- **Firewall rules:** tick **Log** on each individual rule you care about. This
  is per rule — there is no global switch. Include your DNS NAT-redirect rules
  if you want to confirm they are matching.
- **IDS/IPS:** enable logging under **Security → Threat Management**.
- **Debug logging:** leave it off unless you are actively troubleshooting. It is
  extremely noisy.

### Expect a fair amount of data

With firewall logging on, budget roughly **20–100 MB per day**. `/share` lives
on the Home Assistant data partition, so at 100 MB/day a 30-day window is about
3 GB. Check you have the space, and lower `retention_days` if you do not.

## Checking it works

Before touching the UDM Pro, send a message from any Linux or macOS machine on
the same LAN, replacing the IP with your Home Assistant host's:

```bash
logger -n 192.168.1.10 -P 514 -d "hello from $(hostname)"
```

Then look for it — from the SSH add-on, or the Samba share:

```bash
ls -la /share/syslog/
tail -f /share/syslog/*/$(date +%F).log
```

A directory named after the sending machine, containing your message, means the
collector is working and the problem (if any) is on the UniFi side.

Once the UDM Pro is configured, watch its firewall rules match in real time:

```bash
tail -f /share/syslog/UDMPRO/$(date +%F).log | grep FW-RULE
```

Or check a DNS redirect rule is catching traffic:

```bash
grep 'DPT=53' /share/syslog/UDMPRO/2026-08-07.log
```

## Security notes

**This add-on accepts syslog from anything that can reach port 514.** There is
no authentication in syslog, and messages over UDP are trivially spoofed — that
is a property of the protocol, not of this add-on. Do not expose port 514 to the
internet, and treat the contents as untrusted input.

Because the hostname in a message decides which directory it is written to, and
that hostname is attacker-controlled, the add-on sanitises it before it reaches
the filesystem. Without that, a crafted packet with a hostname of
`../../../etc/foo` would make rsyslog write outside `/share/syslog` — this was
confirmed against rsyslog 8.2604.0 during development, so the sanitisation in
`rsyslog.conf` is load-bearing. Hostile hostnames turn into odd-looking
directory names such as `.._.._.._etc_foo`, all safely inside `/share/syslog`.

## Troubleshooting

**Nothing appears in `/share/syslog`**

Check the add-on log first (**Log** tab). It reports the retention value, the
timezone and the port it is listening on at start-up.

If start-up looks clean, the messages are not arriving. Confirm with the
`logger` command above from a machine on the same LAN — that separates "the
collector is broken" from "the UDM Pro is not sending".

**The add-on will not start, port already in use**

Something else on the host has port 514. Another syslog add-on is the usual
culprit.

**Logs arrive but firewall events are missing**

Logging is off on those rules. See "Then turn some logging on" above — it is per
rule, and it is the most common cause.

**The directory is an IP address rather than a name**

Normal for UniFi gear. The device is not sending a hostname.

**Old logs are not being deleted**

Check the add-on log for a pruning error. Pruning deliberately disables itself
rather than risk deleting the wrong files if the retention value cannot be read.
Restarting the add-on retries it.
