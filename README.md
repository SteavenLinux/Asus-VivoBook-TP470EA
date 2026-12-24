# ASUS VivoBook TP470EA — Linux Utilities

Utilities and scripts for running Linux on the **ASUS VivoBook Flip 14 (TP470EA)**.

## `set-cpu-wattage.sh`

A Bash utility to configure Intel RAPL CPU power limits (**PL1** sustained and **PL2** burst) across both MSR (`intel-rapl:0`) and MMIO (`intel-rapl-mmio:0`) domains, with automatic persistence across reboots and sleep/resume cycles via a `systemd` service.

### Features

- Sets **PL1** (sustained) and **PL2** (burst) power limits in Watts (defaults to `64 W` for both; accepts integer values from `5` to `120` W).
- Updates both `/sys/class/powercap/intel-rapl:0` and `/sys/class/powercap/intel-rapl-mmio:0` constraints.
- Installs and enables `/etc/systemd/system/cpu-wattage.service` so limits are applied at startup and re-applied after suspend, hibernate, or hybrid-sleep (ordered after `tuned.service` and `tuned-ppd.service`).
- Automatically elevates with `sudo` when root privileges are required.
- Clean `--uninstall` option that removes the service and restores the MMIO PL1 limit to `28 W`.

### Requirements

- Linux kernel with Intel RAPL sysfs support (`/sys/class/powercap/intel-rapl:0` and/or `intel-rapl-mmio:0`)
- `systemd`
- `sudo` (or root access)

### Quick Start

Clone the repository to a permanent location (the installed `systemd` service references the script's absolute path):

```bash
git clone https://github.com/SteavenLinux/Asus-VivoBook-TP470EA.git
cd Asus-VivoBook-TP470EA
chmod +x set-cpu-wattage.sh
```

Install the `systemd` service and apply the default limits (`64 W` PL1 / `64 W` PL2) immediately:

```bash
./set-cpu-wattage.sh
```

### Usage

```text
Usage: set-cpu-wattage.sh [OPTIONS]

Options:
  --watts <W>     Set both PL1 and PL2 wattage in Watts (default: 64)
  --pl1 <W>       Set sustained PL1 wattage in Watts (default: 64)
  --pl2 <W>       Set burst PL2 wattage in Watts (default: 64)
  --apply         Apply power limits once (used by the systemd service)
  --install       Install/enable startup service and apply now (default)
  --uninstall     Disable/remove startup service and restore 28 W MMIO PL1
  --status        Show current RAPL power limits and service status
  -h, --help      Show this help message
```

### Examples

Check current RAPL power limits and service status (does not require root):

```bash
./set-cpu-wattage.sh --status
```

Install the service with custom PL1 and PL2 limits (e.g., `35 W` sustained, `50 W` burst):

```bash
./set-cpu-wattage.sh --pl1 35 --pl2 50
```

Install the service with the same limit for both PL1 and PL2 (e.g., `45 W`):

```bash
./set-cpu-wattage.sh --watts 45
```

Apply power limits once without installing or modifying the `systemd` service:

```bash
./set-cpu-wattage.sh --apply --watts 45
```

Disable and remove the `systemd` service and restore the `28 W` MMIO PL1 limit:

```bash
./set-cpu-wattage.sh --uninstall
```

### Notes

- **Keep the script in place:** Running `--install` writes `ExecStart=/usr/bin/bash <absolute-path-to-script> ...` into `/etc/systemd/system/cpu-wattage.service`. If you move the script later, re-run `./set-cpu-wattage.sh` (with your desired flags) to update the service.
- **Thermals & power:** Raising sustained power limits above stock defaults increases heat and fan noise. Monitor CPU temperatures under load and adjust `--pl1` / `--pl2` as needed for your cooling setup.
