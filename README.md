# mac-info

**About This Mac, in the terminal.** One read-only script that shows the model,
chip, memory, storage, macOS version, every connected display, the AppleCare /
warranty status, and the serial numbers of the Mac, its external displays and
your other covered devices (AirPods...).

The serial numbers always come **last**, in a block of their own,
so you can copy the hardware lines into a ticket, a chat or an inventory without
pasting any serials by accident.

```
    my-mac  MacBook Pro (16-inch, M5 Pro)
  ─────────────────────────────────────────────────────────────────
  Model      MacBook Pro (16-inch, M5 Pro)
             Model identifier Mac17,8
  Chip       Apple M5 Pro
             18-core CPU (6P + 12E) · 20-core GPU
  Memory     24 GB
  Storage    995 GB
             918 GB available
  macOS      macOS Golden Gate 27.2.1
             Build 26B131
  Displays   4
             1 built-in + 3 external
             1  Built-in Liquid Retina XDR display  1728 × 1117 @ 120 Hz
             2  Thunderbolt Display                 2560 × 1440 @ 60 Hz
             3  Thunderbolt Display                 2560 × 1440 @ 60 Hz
             4  Thunderbolt Display                 2560 × 1440 @ 60 Hz
  ─────────────────────────────────────────────────────────────────
  AppleCare / warranty
  ● MacBook Pro (16-inch, M5 Pro)                            ACTIVE
    Limited Warranty · until September 22, 2027
    █████████████████████████████░░░░░░░░░  9 of 12 months left
  ● AirPods 4                                               EXPIRED
    No coverage
  External displays are not covered here.
  ─────────────────────────────────────────────────────────────────
  Serial numbers
  Mac         MacBook Pro (16-inch, M5 Pro)  XXXXXXXXXX
  Display 2   Thunderbolt Display            C02XXXXXXXXX
  Display 3   Thunderbolt Display            C02XXXXXXXXX
  Display 4   Thunderbolt Display            C02XXXXXXXXX
  Headphones  AirPods 4 · My AirPods         XXXXXXXXXX
  The built-in display has no serial of its own.
```

In a terminal it is in colour (green / yellow / red status dots and badges); piped or
with `--no-color` it is plain text, and the ACTIVE / ENDING SOON / EXPIRED badges still
say it in words. The bar is drawn only for Apple's one-year Limited Warranty, whose
length is known; within 60 days of the end it turns yellow and suggests AppleCare+.

## Run it

Once, without installing:

```sh
curl -fsSL https://raw.githubusercontent.com/baldwinsung/mac-info/main/mac-info.sh | bash
```

Install as `~/bin/mac-info`:

```sh
mkdir -p ~/bin
curl -fsSL https://raw.githubusercontent.com/baldwinsung/mac-info/main/mac-info.sh -o ~/bin/mac-info
chmod +x ~/bin/mac-info
mac-info
```

(Add `~/bin` to your `PATH` if it isn't already, or run `~/bin/mac-info`.)

## Options

| Option | What it does |
|---|---|
| `--without-warranty`, `--without-applecare` | leave out the AppleCare / warranty section |
| `--without-serialnumbers`, `--without-serials` | leave out every serial number (Mac, displays, other devices): the output is safe to paste anywhere |
| `--no-color` | plain text (also `NO_COLOR=1`, or when piped) |
| `--debug` | print, on stderr, where each value came from |
| `--version`, `--help` | |

With the one-line `curl | bash`, pass options after `bash -s --`:

```sh
curl -fsSL https://raw.githubusercontent.com/baldwinsung/mac-info/main/mac-info.sh | bash -s -- --without-warranty
```

Options combine: `mac-info --without-serialnumbers --without-warranty` prints only the hardware summary.

## Where the data comes from

| Line | Source |
|---|---|
| Model, chip, memory, Mac serial | `system_profiler SPHardwareDataType`; marketing name from the device tree, the About This Mac cache, or Apple's model table |
| Storage | `diskutil info /` (the startup disk's APFS container) |
| macOS | `sw_vers`; the name from a built-in table, or Setup Assistant's license file for newer releases |
| Displays | `system_profiler SPDisplaysDataType` |
| Display serials | `ioreg` (`DisplayAttributes` › `ProductAttributes` › `AlphanumericSerialNumber`), matched to each display by its EDID serial. If a display doesn't report one, its EDID serial is shown instead, marked `EDID` |
| AppleCare / warranty | what macOS caches when you open **System Settings › General › About**: one file per device on your Apple Account in `~/Library/Application Support/com.apple.NewDeviceOutreach/caches/coverageDetails/<serial>.json` (plan, e.g. Limited Warranty or AppleCare+, and the expiry date). This Mac is the file named after its serial; the others (AirPods, iPhone…) get a line too, and their serials join the Serial numbers block, with their model when they have paired with this Mac over Bluetooth and report the same serial (`system_profiler SPBluetoothDataType`; Apple product ID → model, else the device's Bluetooth name). No network call: if nothing is cached yet, open that pane once, or look the serial up at [checkcoverage.apple.com](https://checkcoverage.apple.com) |

```mermaid
flowchart LR
  SP[system_profiler] --> M[mac-info]
  IO[ioreg] --> M
  DU[diskutil] --> M
  SW[sw_vers] --> M
  NDO[NewDeviceOutreach cache] --> M
  M --> H[hardware summary]
  M --> S[serial numbers]
  M --> W[AppleCare / warranty]
```

## Requirements

macOS 12 or later, Apple Silicon or Intel. Nothing to install: it is a bash
wrapper around JavaScript for Automation (`osascript -l JavaScript`), so it needs
no Python, no jq, no Homebrew and no `sudo`. It reads only; it changes nothing.

## License

MIT
