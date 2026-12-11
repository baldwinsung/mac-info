<h1 align="center">mac-info</h1>

<p align="center">
  <b>About This Mac, in your terminal.</b><br>
  Model, chip, memory, storage, macOS, every display, AppleCare status, network interfaces, and every serial number, in one command.
</p>

<p align="center">
  <img alt="macOS 12+" src="https://img.shields.io/badge/macOS-12%2B-000000?logo=apple&logoColor=white">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-supported-555555">
  <img alt="bash" src="https://img.shields.io/badge/bash-JXA-4EAA25?logo=gnubash&logoColor=white">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-brightgreen">
  <img alt="Read-only" src="https://img.shields.io/badge/read--only-no%20sudo-blue">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-yellow">
  <a href="https://claude.com/claude-code"><img alt="Built with Claude Code" src="https://img.shields.io/badge/built%20with-Claude%20Code-D97757?logo=claude&logoColor=white"></a>
</p>

<p align="center">
  <img src="screenshots/mac-info.png" width="640" alt="mac-info output: hardware summary, AppleCare / warranty, network, serial numbers">
</p>

```sh
curl -fsSL https://raw.githubusercontent.com/baldwinsung/mac-info/main/mac-info.sh | bash
```

## Why

- **📋 Paste-friendly.** Serial numbers always come **last**, in their own block. Copy everything
  above it into a ticket, chat or inventory without leaking a serial. Or drop them entirely with
  `--without-serialnumbers`.
- **🖥️ Every display, by name.** Built-in and external, with resolution and refresh rate, plus the
  real Apple serial of each external display (e.g. `C02…`), not just the EDID number.
- **🛡️ AppleCare at a glance.** Your Mac's plan, end date and a countdown bar, with green / yellow /
  red status, plus your other covered devices (AirPods and more) on the same Apple Account.
- **🌐 Network at a glance.** Each port (Ethernet, Wi-Fi…) with its device, IP address and
  hardware MAC address, the default route, and whether Private Wi-Fi Address is on.
- **🪶 Nothing to install.** One bash file. No Python, no jq, no Homebrew, no `sudo`. It only reads.
- **🔒 No network calls.** Everything comes from the Mac itself.

## Install

```sh
mkdir -p ~/bin
curl -fsSL https://raw.githubusercontent.com/baldwinsung/mac-info/main/mac-info.sh -o ~/bin/mac-info
chmod +x ~/bin/mac-info
mac-info
```

Add `~/bin` to your `PATH` if it isn't already, or run `~/bin/mac-info`.

## Options

| Option | What it does |
|---|---|
| *(none)* | everything: hardware, AppleCare / warranty, network, serial numbers |
| `--without-warranty`, `--without-applecare` | leave out the AppleCare / warranty section |
| `--without-serialnumbers`, `--without-serials` | leave out every serial number (Mac, displays, other devices) and the MAC addresses: safe to paste anywhere |
| `--without-network` | leave out the Network section (interfaces, IP and MAC addresses) |
| `--no-color` | plain text (also `NO_COLOR=1`, or when piped) |
| `--debug` | print, on stderr, where each value came from |
| `--version`, `--help` | |

Options combine: `mac-info --without-serialnumbers --without-warranty` prints only the hardware
summary. With the one-line `curl | bash`, put options after `bash -s --`:

```sh
curl -fsSL https://raw.githubusercontent.com/baldwinsung/mac-info/main/mac-info.sh | bash -s -- --without-serialnumbers
```

## What you get

| Section | Shows |
|---|---|
| **Hardware** | model name and identifier · chip with CPU (performance + efficiency) and GPU cores · memory · storage and free space · macOS name, version and build · every display with resolution |
| **AppleCare / warranty** | one card per device: plan (Limited Warranty, AppleCare+…), `ACTIVE` / `ENDING SOON` / `EXPIRED`, end date; a 12-month bar for Apple's one-year Limited Warranty; a nudge to add AppleCare+ in the last 60 days |
| **Network** | one row per network port: connected or not, device (`en0`), IPv4 (plus IPv6 and extra addresses below it), hardware MAC address, which one has the default route, and whether Wi-Fi's **Private Wi-Fi Address** is on or off (on = the address in use differs from the hardware one; it is compared, since reading the setting needs admin rights). Inactive Thunderbolt ports, bridges and virtual adapters are hidden |
| **Serial numbers** | the Mac, each external display, and your other covered devices (AirPods…), always last |

Status words are written out, not only coloured, so plain-text copies still make sense.

## Where the data comes from

| What | Source |
|---|---|
| Model, chip, memory, Mac serial | `system_profiler SPHardwareDataType`; the marketing name ("MacBook Pro (16-inch, M5 Pro)") from the `IODeviceTree` registry |
| Storage | `diskutil info /` (the startup disk's APFS container) |
| macOS | `sw_vers`; the name from a built-in table, or Setup Assistant's license file for newer releases |
| Displays | `system_profiler SPDisplaysDataType` |
| Display serials | `ioreg` (`DisplayAttributes` › `ProductAttributes` › `AlphanumericSerialNumber`), matched to each display by its EDID serial. If a display doesn't report one, its EDID serial is shown, marked `EDID` |
| AppleCare / warranty | what macOS caches when you open **System Settings › General › About**: one JSON per device on your Apple Account in `~/Library/Application Support/com.apple.NewDeviceOutreach/caches/coverageDetails/` |
| Network | `networksetup -listallhardwareports` (ports and hardware MACs), `ifconfig` (state and addresses), `route -n get default` |
| Other devices' models | `system_profiler SPBluetoothDataType`, when the device has paired with this Mac and reports the same serial (Apple product ID → model, else its Bluetooth name) |

```mermaid
flowchart LR
  SP[system_profiler] --> M((mac-info))
  IO[ioreg] --> M
  DU[diskutil] --> M
  SW[sw_vers] --> M
  NDO[coverage cache] --> M
  BT[Bluetooth] --> M
  M --> H[Hardware]
  NS[networksetup / ifconfig] --> M
  M --> W[AppleCare / warranty]
  M --> N[Network]
  M --> S[Serial numbers]
```

## FAQ

**The warranty section says NOT CACHED.** macOS only fetches coverage when you open
**System Settings › General › About**. Open it once, then run `mac-info` again. You can also look
the serial up at [checkcoverage.apple.com](https://checkcoverage.apple.com).

**Why does a device show "model unknown"?** Its model comes from this Mac's Bluetooth list. Devices
that have never paired with this Mac (an iPhone, AirPods used only with a phone) show their serial
and coverage only.

**Why no serial for the built-in display?** It is part of the Mac; the Mac's serial covers it.

**Something looks wrong.** Run `mac-info --debug` and open an issue with the `[debug]` lines
(remove any serials you don't want to share).

## Disclaimer

> [!WARNING]
> **Use at your own risk.** mac-info is provided **as is**, without warranty of any kind (see
> [LICENSE](LICENSE)). It only reads information and changes nothing on your Mac, but you run it
> at your own risk.

- **Created with AI.** This script and its README were written by [Claude](https://claude.com/claude-code)
  (Anthropic's AI) in Claude Code, directed and tested by a person. Read the script before you
  run it: it is one short file.
- **Warranty information is not authoritative.** The AppleCare / warranty section shows what macOS
  last cached; it can be out of date or incomplete. For decisions that matter (repairs, claims,
  buying AppleCare+), confirm with Apple at [checkcoverage.apple.com](https://checkcoverage.apple.com)
  or Apple Support.
- **Undocumented sources.** Some values come from macOS internals Apple does not document
  (registry keys, cache files). A macOS update can change or remove them, and a line may then show
  `unknown` or go missing.
- **Serial numbers and addresses are sensitive.** Treat serial numbers, MAC addresses and IP
  addresses like any other identifier before you share them, or use `--without-serialnumbers`
  (drops serials and MACs) and `--without-network`.
- **Not affiliated with Apple.** Apple, Mac, macOS, AppleCare, AirPods and Thunderbolt Display are
  trademarks of Apple Inc. This project is not made, endorsed or supported by Apple.

## Requirements

macOS 12 or later, Apple Silicon or Intel. It is a bash wrapper around JavaScript for Automation
(`osascript -l JavaScript`), which every Mac has.

## License

[MIT](LICENSE). Created with [Claude Code](https://claude.com/claude-code).
