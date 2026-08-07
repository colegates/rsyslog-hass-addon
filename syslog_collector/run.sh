#!/usr/bin/with-contenv bashio
# shellcheck shell=bash
# ==============================================================================
# Home Assistant add-on: Syslog Collector
#
# Runs rsyslogd in the foreground as PID 1 and prunes expired daily log files
# once at start-up and once a day thereafter.
# ==============================================================================
set -o errexit
set -o nounset
set -o pipefail

readonly SYSLOG_ROOT="/share/syslog"
readonly SECONDS_PER_DAY=86400

# ------------------------------------------------------------------------------
# Aligns the container clock with the Home Assistant system timezone.
#
# The daily filename comes from the receiving clock, so without this the files
# roll over at 00:00 UTC instead of at local midnight. The Supervisor passes the
# configured zone in TZ, and tzdata already ships in the base image.
# ------------------------------------------------------------------------------
apply_timezone() {
    if [[ -n "${TZ:-}" ]] && [[ -f "/usr/share/zoneinfo/${TZ}" ]]; then
        ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime
        echo "${TZ}" > /etc/timezone
        bashio::log.info "Timezone ${TZ}; log files roll over at local midnight."
    else
        bashio::log.warning "No usable timezone from the Supervisor - using UTC."
        bashio::log.warning "Log files will roll over at 00:00 UTC."
    fi
}

# ------------------------------------------------------------------------------
# True only for a whole number of days inside the range the schema allows.
#
# This is a data-loss guard, not just tidiness. If the retention value is empty
# - which happens when the Supervisor API is briefly unreachable at start-up,
# and which `bashio::config` reports with a zero exit status - then the cutoff
# arithmetic below evaluates an empty string as 0 and produces a cutoff of
# *tomorrow*, which matches and deletes every log file including today's.
# ------------------------------------------------------------------------------
is_valid_retention() {
    local value="${1:-}"
    [[ "${value}" =~ ^[0-9]+$ ]] && (( value >= 1 )) && (( value <= 365 ))
}

# ------------------------------------------------------------------------------
# Deletes daily log files older than the retention window.
#
# Pruning is driven by the date in the filename, not by mtime. mtime is not
# trustworthy here: restoring a Home Assistant backup, or copying /share to a
# new install, rewrites every mtime to the restore date. That would make old
# logs immortal and quietly fill the data partition. The filename is written by
# us and is authoritative, and ISO-8601 dates compare correctly as strings.
#
# Retention is inclusive of today: retention_days=30 keeps today plus the
# previous 29 days, so exactly 30 daily files per host survive.
# ------------------------------------------------------------------------------
prune_old_logs() {
    local retention="${1:-}"
    local cutoff file day
    local removed=0

    if ! is_valid_retention "${retention}"; then
        bashio::log.error "Refusing to prune with retention '${retention}'."
        return 1
    fi

    cutoff="$(date -d "@$(( $(date +%s) - (retention - 1) * SECONDS_PER_DAY ))" +%F)"

    while IFS= read -r file; do
        day="$(basename "${file}" .log)"

        # Only ever touch files this add-on named itself.
        [[ "${day}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue

        if [[ "${day}" < "${cutoff}" ]]; then
            rm -f "${file}"
            removed=$(( removed + 1 ))
        fi
    done < <(find "${SYSLOG_ROOT}" -type f -name '*.log')

    # Tidy up per-host directories emptied by pruning - never the root itself.
    find "${SYSLOG_ROOT}" -mindepth 1 -type d -empty -delete || true

    if (( removed > 0 )); then
        bashio::log.info "Pruned ${removed} log file(s) dated before ${cutoff}."
    fi
}

main() {
    local retention
    retention="$(bashio::config 'retention_days')" || retention=""

    if ! is_valid_retention "${retention}"; then
        bashio::log.error "retention_days is '${retention}', which is not a whole"
        bashio::log.error "number of days between 1 and 365. Pruning is DISABLED;"
        bashio::log.error "no log files will be deleted. Collection continues."
        retention=""
    else
        bashio::log.info "Retention: ${retention} days (today plus $(( retention - 1 )) previous)."
    fi

    apply_timezone

    mkdir -p "${SYSLOG_ROOT}"
    if [[ ! -w "${SYSLOG_ROOT}" ]]; then
        bashio::exit.nok "${SYSLOG_ROOT} is not writable - is the share mapping present?"
    fi

    # Losing the logs is far worse than keeping too many, so an unusable
    # retention value turns pruning off rather than guessing a default.
    if [[ -n "${retention}" ]]; then
        prune_old_logs "${retention}" || true

        # Keep pruning for as long as the add-on runs. The container is torn
        # down as a unit, so this loop needs no shutdown handling of its own.
        (
            while true; do
                sleep "${SECONDS_PER_DAY}"
                prune_old_logs "${retention}" \
                    || bashio::log.warning "Pruning failed; will retry tomorrow."
            done
        ) &
    fi

    bashio::log.info "Listening for syslog on 514/udp and 514/tcp."
    exec rsyslogd -n -f /etc/rsyslog.conf
}

main "$@"
