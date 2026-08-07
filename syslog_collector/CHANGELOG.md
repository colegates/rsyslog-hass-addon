# Changelog

## 1.0.0

Initial release.

- rsyslog collector listening on 514/udp and 514/tcp.
- Writes plain text logs to `/share/syslog/<HOSTNAME>/YYYY-MM-DD.log`, with an
  ISO-8601 timestamp, hostname, tag and message per line.
- Configurable retention (`retention_days`, 1–365, default 30), pruned at
  start-up and once every 24 hours.
- Daily rollover follows the Home Assistant timezone, falling back to UTC.
- Built locally on the host from the Dockerfile; no prebuilt image is pulled.
