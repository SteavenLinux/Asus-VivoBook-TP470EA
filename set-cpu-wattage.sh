#!/usr/bin/env bash
set -euo pipefail

# Default CPU wattage limits (in Watts)
PL1_WATTS=64
PL2_WATTS=64

ORIG_ARGS=("$@")
SCRIPT_PATH="$(realpath "$0")"
SERVICE_NAME="cpu-wattage.service"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Default (no options): creates and enables ${SERVICE_NAME} to run on startup
(and after resume from sleep) and applies the CPU wattage limits immediately.

Options:
  --watts <W>     Set both PL1 and PL2 wattage in Watts (default: ${PL1_WATTS})
  --pl1 <W>       Set sustained PL1 wattage in Watts (default: ${PL1_WATTS})
  --pl2 <W>       Set burst PL2 wattage in Watts (default: ${PL2_WATTS})
  --apply         Apply power limits once (used by the systemd service)
  --install       Install/enable startup service and apply now (default)
  --uninstall     Disable/remove startup service and restore 28 W MMIO PL1
  --status        Show current RAPL power limits and service status
  -h, --help      Show this help message
EOF
}

ACTION="install"
CUSTOM_FLAGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --watts)
            [[ $# -ge 2 ]] || { echo "Error: --watts requires a value." >&2; exit 1; }
            PL1_WATTS="$2"
            PL2_WATTS="$2"
            CUSTOM_FLAGS+=(--pl1 "$2" --pl2 "$2")
            shift 2
            ;;
        --pl1)
            [[ $# -ge 2 ]] || { echo "Error: --pl1 requires a value." >&2; exit 1; }
            PL1_WATTS="$2"
            CUSTOM_FLAGS+=(--pl1 "$2")
            shift 2
            ;;
        --pl2)
            [[ $# -ge 2 ]] || { echo "Error: --pl2 requires a value." >&2; exit 1; }
            PL2_WATTS="$2"
            CUSTOM_FLAGS+=(--pl2 "$2")
            shift 2
            ;;
        --apply)
            ACTION="apply"
            shift
            ;;
        --install)
            ACTION="install"
            shift
            ;;
        --uninstall)
            ACTION="uninstall"
            shift
            ;;
        --status)
            ACTION="status"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

validate_watts() {
    if ! [[ "$1" =~ ^[0-9]+$ ]] || (( "$1" < 5 || "$1" > 120 )); then
        echo "Error: wattage '$1' must be an integer between 5 and 120." >&2
        exit 1
    fi
}

require_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        if [[ ${#ORIG_ARGS[@]} -gt 0 ]]; then
            exec sudo "${SCRIPT_PATH}" "${ORIG_ARGS[@]}"
        else
            exec sudo "${SCRIPT_PATH}"
        fi
    fi
}

show_status() {
    echo "=== Current Intel RAPL Power Limits ==="
    for domain in intel-rapl:0 intel-rapl-mmio:0; do
        local base="/sys/class/powercap/${domain}"
        if [[ -d "${base}" ]]; then
            local pl1_uw pl2_uw pl1_str pl2_str
            pl1_uw="$(cat "${base}/constraint_0_power_limit_uw" 2>/dev/null || echo N/A)"
            pl2_uw="$(cat "${base}/constraint_1_power_limit_uw" 2>/dev/null || echo N/A)"
            if [[ "${pl1_uw}" =~ ^[0-9]+$ ]]; then
                pl1_str="$((pl1_uw / 1000000)) W (${pl1_uw} uW)"
            else
                pl1_str="${pl1_uw}"
            fi
            if [[ "${pl2_uw}" =~ ^[0-9]+$ ]]; then
                pl2_str="$((pl2_uw / 1000000)) W (${pl2_uw} uW)"
            else
                pl2_str="${pl2_uw}"
            fi
            echo "${domain}: PL1=${pl1_str}, PL2=${pl2_str}"
        fi
    done
    echo "=== Systemd Service (${SERVICE_NAME}) ==="
    if [[ -f "${SERVICE_FILE}" ]]; then
        systemctl is-enabled "${SERVICE_NAME}" 2>/dev/null || true
        systemctl status "${SERVICE_NAME}" --no-pager -n 5 2>/dev/null || true
    else
        echo "Not installed (${SERVICE_FILE} does not exist)"
    fi
}

apply_limits() {
    validate_watts "${PL1_WATTS}"
    validate_watts "${PL2_WATTS}"

    local pl1_uw=$((PL1_WATTS * 1000000))
    local pl2_uw=$((PL2_WATTS * 1000000))

    for domain in intel-rapl:0 intel-rapl-mmio:0; do
        local base="/sys/class/powercap/${domain}"
        if [[ -w "${base}/constraint_0_power_limit_uw" ]]; then
            echo "${pl1_uw}" > "${base}/constraint_0_power_limit_uw"
        fi
        if [[ -w "${base}/constraint_1_power_limit_uw" ]]; then
            echo "${pl2_uw}" > "${base}/constraint_1_power_limit_uw"
        fi
    done

    echo "Applied CPU limits: PL1=${PL1_WATTS} W, PL2=${PL2_WATTS} W"
    for domain in intel-rapl:0 intel-rapl-mmio:0; do
        local base="/sys/class/powercap/${domain}"
        if [[ -d "${base}" ]]; then
            local cur_pl1 cur_pl2
            cur_pl1="$(cat "${base}/constraint_0_power_limit_uw" 2>/dev/null || echo N/A)"
            cur_pl2="$(cat "${base}/constraint_1_power_limit_uw" 2>/dev/null || echo N/A)"
            echo "  ${domain}: PL1=${cur_pl1} uW, PL2=${cur_pl2} uW"
        fi
    done
}

install_service() {
    validate_watts "${PL1_WATTS}"
    validate_watts "${PL2_WATTS}"

    local exec_args="--apply"
    if [[ ${#CUSTOM_FLAGS[@]} -gt 0 ]]; then
        exec_args="--apply ${CUSTOM_FLAGS[*]}"
    fi

    cat > "${SERVICE_FILE}" <<EOF
[Unit]
Description=Set Intel CPU RAPL wattage limits (${PL1_WATTS}W PL1 / ${PL2_WATTS}W PL2)
After=tuned.service tuned-ppd.service suspend.target hibernate.target hybrid-sleep.target

[Service]
Type=oneshot
ExecStart=/usr/bin/bash ${SCRIPT_PATH} ${exec_args}

[Install]
WantedBy=multi-user.target suspend.target hibernate.target hybrid-sleep.target
EOF

    systemctl daemon-reload
    systemctl enable --now "${SERVICE_NAME}"
    echo ""
    show_status
}

uninstall_service() {
    if [[ -f "${SERVICE_FILE}" ]]; then
        systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true
        rm -f "${SERVICE_FILE}"
        systemctl daemon-reload
        echo "Removed ${SERVICE_FILE}."
    else
        echo "Service ${SERVICE_NAME} is not installed."
    fi

    if [[ -w /sys/class/powercap/intel-rapl-mmio:0/constraint_0_power_limit_uw ]]; then
        echo 28000000 > /sys/class/powercap/intel-rapl-mmio:0/constraint_0_power_limit_uw
        echo "Restored MMIO PL1 to 28 W."
    fi
}

case "${ACTION}" in
    status)
        show_status
        ;;
    apply)
        require_root
        apply_limits
        ;;
    install)
        require_root
        install_service
        ;;
    uninstall)
        require_root
        uninstall_service
        ;;
esac
