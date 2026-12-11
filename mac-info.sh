#!/bin/bash
# mac-info -- "About This Mac" in the terminal.
#
# Model, chip, memory, storage, macOS, every display, the AppleCare / warranty
# status macOS has cached, then the serial numbers last, in a block of their own
# (so everything above copies without them). Read-only.
#
#   mac-info                       everything
#   mac-info --without-warranty    no AppleCare / warranty section
#   mac-info --without-serialnumbers   no serial numbers or MAC addresses (safe to paste anywhere)
#   mac-info --without-network     no Network section (interfaces, IPs, MACs)
#   mac-info --no-color            plain text (also NO_COLOR=1, or any pipe)
#   mac-info --debug               show where each value came from (stderr)
#
# Needs nothing beyond macOS: system_profiler/ioreg for the data, JavaScript
# for Automation (osascript) to read it. No python, no jq, no sudo.
# https://github.com/baldwinsung/mac-info  (MIT)
# Written by Claude (Anthropic) in Claude Code. Provided as is, without warranty:
# use at your own risk. Warranty data is macOS's cache, not Apple's word: confirm
# at checkcoverage.apple.com. Not affiliated with Apple.
VERSION=1.7.3

usage() { sed -n '2,15p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'; }
[ "$(uname -s)" = Darwin ] || { echo "mac-info: macOS only" >&2; exit 1; }

MACINFO_WARRANTY=1 MACINFO_SERIALS=1 MACINFO_NETWORK=1 MACINFO_DEBUG=0
COLOR=1; [ -t 1 ] && [ -z "${NO_COLOR:-}" ] || COLOR=0
for arg in "$@"; do
  case "$arg" in
    --without-warranty|--without-applecare|--no-warranty|--no-applecare) MACINFO_WARRANTY=0 ;;
    --without-serialnumbers|--without-serial-numbers|--without-serials|--no-serials) MACINFO_SERIALS=0 ;;
    --without-network|--no-network) MACINFO_NETWORK=0 ;;
    --no-color|--no-colour) COLOR=0 ;;
    --debug) MACINFO_DEBUG=1 ;;
    -v|--version) echo "mac-info $VERSION"; exit 0 ;;
    -h|--help) usage || true
               echo "Options: --without-warranty (--without-applecare), --without-serialnumbers (--without-serials), --without-network, --no-color, --debug, --version"; exit 0 ;;
    *) echo "mac-info: unknown option $arg (try --help)" >&2; exit 2 ;;
  esac
done
export MACINFO_WARRANTY MACINFO_SERIALS MACINFO_NETWORK MACINFO_DEBUG MACINFO_COLOR=$COLOR

exec /usr/bin/osascript -l JavaScript - <<'JS'
ObjC.import('Foundation');
const app = Application.currentApplication();
app.includeStandardAdditions = true;
const sh = c => { try { return app.doShellScript(c).replace(/\r/g, '\n').trim(); } catch (e) { return ''; } };
const env = k => { const v = $.NSProcessInfo.processInfo.environment.objectForKey(k); return v.isNil() ? '' : v.js; };
const DEBUG = env('MACINFO_DEBUG') === '1';
const dbg = (what, v) => { if (DEBUG) console.log('[debug] ' + what + ': ' + (typeof v === 'string' ? v : JSON.stringify(v))); };
const prof = t => {
  try { return JSON.parse(sh('/usr/sbin/system_profiler -json ' + t + ' 2>/dev/null'))[t] || []; }
  catch (e) { return []; }
};

// --- style ------------------------------------------------------------------
const C = env('MACINFO_COLOR') === '1';
const sgr = code => s => C ? '\x1b[' + code + 'm' + s + '\x1b[0m' : s;
const bold = sgr('1'), dim = sgr('2'), label = sgr('1;36'), accent = sgr('1;35'), serial = sgr('33'),
      green = sgr('1;32'), yellow = sgr('1;33'), red = sgr('1;31');
const vis = s => s.replace(/\x1b\[[0-9;]*m/g, '');
const pad = (s, n) => s + ' '.repeat(Math.max(0, n - [...vis(s)].length));

// --- data -------------------------------------------------------------------
const hw = prof('SPHardwareDataType')[0] || {};
const gpus = prof('SPDisplaysDataType');
const kind = hw.machine_name || 'Mac';
dbg('SPHardwareDataType keys', Object.keys(hw));

// Marketing name ("MacBook Pro (16-inch, 2026)"), first source that has it:
// device tree (Apple Silicon), the name cache About This Mac keeps, then the
// ServerInformation model table. Falls back to machine_name ("MacBook Pro").
const productSources = [
  // Apple Silicon keeps it on the device tree's "product" node (IODeviceTree
  // plane, not the default IOService one); PlistBuddy decodes the data value.
  ['ioreg IODeviceTree product', () => sh("/usr/sbin/ioreg -arp IODeviceTree -n product -d1 | /usr/libexec/PlistBuddy -c 'print :0:product-name' /dev/stdin 2>/dev/null")],
  ['ioreg IODeviceTree any', () => sh("/usr/sbin/ioreg -arp IODeviceTree -k product-name | /usr/libexec/PlistBuddy -c 'print :0:product-name' /dev/stdin 2>/dev/null")],
  ['ioreg product-name (plist)', () => sh("/usr/sbin/ioreg -ar -k product-name | /usr/libexec/PlistBuddy -c 'print :0:product-name' /dev/stdin 2>/dev/null")],
  ['ioreg product-name (text)', () => {
    // macOS 27: a nested device-tree node, e.g. | |  "product-name" = <"MacBook Pro (16-inch, M5 Pro)">
    const m = /"product-name" = <("?)([^>"]*)"?>/.exec(sh("/usr/sbin/ioreg -lw0 -p IODeviceTree | grep -m1 '\"product-name\" = <'") ||
                                                       sh('/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice'));
    if (!m) return '';
    return m[1] ? m[2] : (m[2].match(/../g) || []).map(h => String.fromCharCode(parseInt(h, 16))).join('');
  }],
  ['About This Mac cache', () => { const m = /= "([^"]+)"/.exec(sh('defaults read com.apple.SystemProfiler "CPU Names" 2>/dev/null')); return m ? m[1] : ''; }],
  ['SIMachineAttributes', () => !hw.machine_model ? '' : sh(
    "f=$(find /System/Library/PrivateFrameworks/ServerInformation.framework -name SIMachineAttributes.plist -path '*en.lproj*' 2>/dev/null | head -1); " +
    "[ -n \"$f\" ] && /usr/libexec/PlistBuddy -c 'print :" + hw.machine_model + ":_LOCALIZABLE_:marketingModel' \"$f\" 2>/dev/null")],
];
let product = '';
for (const [name, f] of productSources) {
  const v = f().replace(/[\x00-\x1f]/g, '').trim();
  dbg('model name from ' + name, v || '(none)');
  if (v && !product) { product = v; if (!DEBUG) break; }
}
if (DEBUG && !product) dbg('ioreg lines naming a product', sh(
  "/usr/sbin/ioreg -lw0 -p IODeviceTree | grep -iE 'product-name|marketing|\"model\"|product-description' | head -8; " +
  "/usr/sbin/ioreg -lw0 | grep -iE 'product-name|marketing-name' | head -4").split('\n'));
product = product || kind;

// Chip
let chip = hw.chip_type || [hw.cpu_type, hw.current_processor_speed].filter(Boolean).join(' ') || 'unknown';
// number_processors is "proc <total>:<perf>:<eff>" (M5 Pro: "proc 18:6:12"), but some
// Macs put an extra 0 group first (M4 mini: 10 cores showed as "0P + 4E"): drop zero
// groups, then the last two are performance + efficiency.
const procNums = ((hw.number_processors || '').match(/\d+/g) || []).map(Number);
const groups = procNums.slice(1).filter(n => n > 0);
const cores = procNums.length ? [null, procNums[0], ...(groups.length >= 2 ? groups.slice(-2) : [])] : null;
const gpuCores = (gpus.find(g => g.sppci_cores) || {}).sppci_cores;
const chipDetail = [cores ? cores[1] + '-core CPU' + (cores.length === 4 ? ' (' + cores[2] + 'P + ' + cores[3] + 'E)' : '') : '',
                    gpuCores ? gpuCores + '-core GPU' : ''].filter(Boolean).join(' · ');

// Storage: the startup disk's APFS container
const dk = k => sh("diskutil info -plist / | plutil -extract " + k + " raw - 2>/dev/null");
const gb = b => { const n = Number(b) / 1e9; return n >= 1000 ? (n / 1000).toFixed(n >= 10000 ? 0 : 1).replace(/\.0$/, '') + ' TB' : Math.round(n) + ' GB'; };
const total = dk('APFSContainerSize') || dk('TotalSize'), free = dk('APFSContainerFree') || dk('FreeSpace');

// macOS name: known versions, else Setup Assistant's license file (new releases).
const ver = sh('/usr/bin/sw_vers -productVersion'), build = sh('/usr/bin/sw_vers -buildVersion');
let osName = {'27': 'Golden Gate', '26': 'Tahoe', '15': 'Sequoia', '14': 'Sonoma', '13': 'Ventura',
              '12': 'Monterey', '11': 'Big Sur'}[ver.split('.')[0]] || '';
if (!osName) osName = sh("find '/System/Library/CoreServices/Setup Assistant.app/Contents/Resources' -name 'OSXSoftwareLicense.rtf' 2>/dev/null" +
  " | head -1 | tr '\\n' '\\0' | xargs -0 grep -hoE 'AGREEMENT FOR macOS [A-Z][a-z]+( [A-Z][a-z]+)?' 2>/dev/null | head -1 | sed 's/.*macOS //'");
dbg('macOS', [ver, build, osName]);

// Displays. system_profiler only has the EDID serial (hex, e.g. 172c10cf); Apple's
// own serial (e.g. C02XXXXXXXXX) is in ioreg's DisplayAttributes > ProductAttributes,
// matched by that same EDID serial in decimal.
const attrs = [];
sh("/usr/sbin/ioreg -lw0 | grep -o '\"ProductAttributes\" *= *{[^}]*}'").split('\n').forEach(l => {
  const get = k => { const m = new RegExp('"' + k + '" *= *"?([^",}]*)"?').exec(l); return m ? m[1].trim() : ''; };
  const a = { sn: get('SerialNumber'), alnum: get('AlphanumericSerialNumber'), name: get('ProductName') };
  if ((a.sn || a.alnum) && !attrs.some(b => b.sn === a.sn && b.alnum === a.alnum)) attrs.push(a);
});
dbg('ioreg ProductAttributes', attrs);
const used = new Set();
const appleSerial = (d, edid) => {
  let i = edid ? attrs.findIndex((a, j) => !used.has(j) && a.sn && Number(a.sn) === parseInt(edid, 16)) : -1;
  if (i < 0) i = attrs.findIndex((a, j) => !used.has(j) && a.alnum && a.name && a.name === d._name);
  if (i < 0) return '';
  used.add(i); return attrs[i].alnum;
};
const res = d => (d._spdisplays_resolution || d._spdisplays_pixels || '')
  .replace(/ x /, ' × ').replace(/(\d+)\.00 ?Hz/, '$1 Hz').replace(/\s+/g, ' ').trim();
const displays = [];
// Virtual displays (Apple Remote Desktop / Screen Sharing, DisplayLink-style
// dummies) are skipped: anything marked virtual, or a display with no monitor
// name, no EDID serial and no vendor id, which no real monitor lacks.
let skippedVirtual = 0;
gpus.forEach(g => (g.spdisplays_ndrvs || []).forEach(d => {
  dbg('display', d);
  const unnamed = !d._name || /^spdisplays_/.test(d._name);
  // Apple Remote Desktop's virtual display (mini2024, macOS 27): product id 76697274
  // ("virt" in hex), vendor id 756e6b6e ("unkn"), manufacture week and year 0.
  const hexText = h => (String(h || '').match(/../g) || []).map(x => String.fromCharCode(parseInt(x, 16))).join('');
  const virtual = /virtual/i.test(JSON.stringify(d)) ||
    hexText(d['_spdisplays_display-product-id']) === 'virt' ||
    hexText(d['_spdisplays_display-vendor-id']) === 'unkn' ||
    (unnamed && d.spdisplays_connection_type !== 'spdisplays_internal' && !d['_spdisplays_display-serial-number'] &&
     (!d['_spdisplays_display-vendor-id'] || (d['_spdisplays_display-year'] === '0' && d['_spdisplays_display-week'] === '0')));
  if (virtual) { skippedVirtual++; return; }
  const builtin = d.spdisplays_connection_type === 'spdisplays_internal' || d._name === 'Color LCD';
  const edid = String(d['_spdisplays_display-serial-number'] || '').trim();
  const xdr = /xdr/i.test(JSON.stringify(d));
  displays.push({
    // _name is the monitor's own name; "spdisplays_display" means it didn't report one.
    name: builtin ? 'Built-in ' + (xdr ? 'Liquid Retina XDR' : 'Retina') + ' display'
                  : (d._name && !/^spdisplays_/.test(d._name) ? d._name : 'External display'),
    builtin, res: res(d),
    serial: builtin ? '' : (appleSerial(d, edid) || (edid ? 'EDID ' + edid : '')),
  });
}));
displays.sort((a, b) => b.builtin - a.builtin);
const nBuiltin = displays.filter(d => d.builtin).length, nExt = displays.length - nBuiltin;
dbg('virtual displays skipped', String(skippedVirtual));

// AppleCare / warranty: what System Settings > General > About > Coverage cached,
// one JSON per device on the Apple Account, in ~/Library/Application Support/
// com.apple.NewDeviceOutreach/caches/coverageDetails/<serial>.json
// (coverageLabel "Limited Warranty" / "AppleCare+" / "Coverage Expired",
// settingsCoverageSection.coverageExpirationLabel "Expires September 22, 2027").
// This Mac is the file named after its serial. No network call.
const MONTHS = ['January','February','March','April','May','June','July','August','September','October','November','December'];
const coverage = (() => { try {
  const dir = env('HOME') + '/Library/Application Support/com.apple.NewDeviceOutreach/caches/coverageDetails';
  const files = (ObjC.deepUnwrap($.NSFileManager.defaultManager.contentsOfDirectoryAtPathError(dir, null)) || [])
    .filter(n => /\.json$/.test(n));
  return files.map(n => {
    const txt = $.NSString.stringWithContentsOfFileEncodingError(dir + '/' + n, $.NSUTF8StringEncoding, null);
    let j = {}; try { j = JSON.parse(txt.js); } catch (e) { return null; }
    const flat = [], walk = (o, k) => (o && typeof o === 'object') ? Object.keys(o).forEach(x => walk(o[x], k ? k + '.' + x : x)) : flat.push([k, o]);
    walk(j, '');
    dbg('coverage ' + n, flat.map(([k, v]) => k + ' = ' + String(v).slice(0, 90)));
    const sec = j.settingsCoverageSection || {};
    const expText = sec.coverageExpirationLabel || (flat.find(([k, v]) => /expir|enddate/i.test(k) && typeof v === 'string' && /\d{4}/.test(v)) || [])[1] || '';
    const md = /([A-Z][a-z]+) (\d{1,2}), (\d{4})/.exec(expText), iso = /(\d{4})-(\d\d)-(\d\d)/.exec(expText);
    const end = md && MONTHS.indexOf(md[1]) >= 0 ? new Date(+md[3], MONTHS.indexOf(md[1]), +md[2])
              : iso ? new Date(+iso[1], +iso[2] - 1, +iso[3]) : null;
    const kindOf = (flat.find(([k, v]) => typeof v === 'string' && / for your ([a-z ]+?)[.,]?$/i.test(v)) || [])[1];
    return { serial: j.serialNumber || n.replace(/\.json$/, ''), label: j.coverageLabel || '', expText, end,
             device: kindOf ? / for your ([a-z ]+?)[.,]?$/i.exec(kindOf)[1] : '' };
  }).filter(Boolean);
} catch (e) { dbg('coverage error', String(e)); return []; } })();
const myCoverage = coverage.find(c => c.serial === hw.serial_number);
const otherCoverage = coverage.filter(c => c !== myCoverage);

// Other devices' model: from this Mac's Bluetooth list, when a paired device
// reports the same serial (AirPods/Beats usually do). Apple product IDs ->
// model; unknown IDs show the device's Bluetooth name. Only devices that have
// paired with this Mac can be named; the rest keep the word from the cache.
const APPLE_AUDIO = { '0x2002': 'AirPods (1st generation)', '0x200F': 'AirPods (2nd generation)',
  '0x2013': 'AirPods (3rd generation)', '0x2019': 'AirPods 4', '0x201B': 'AirPods 4 (ANC)',
  '0x200E': 'AirPods Pro', '0x2014': 'AirPods Pro (2nd generation)', '0x2024': 'AirPods Pro (2nd generation, USB-C)',
  '0x200A': 'AirPods Max', '0x201F': 'AirPods Max (USB-C)',
  '0x200B': 'Powerbeats Pro', '0x2012': 'Beats Fit Pro', '0x2017': 'Beats Studio Pro' };
if (otherCoverage.length) {
  const bt = [];
  const walkBt = o => {
    if (Array.isArray(o)) return o.forEach(walkBt);
    if (!o || typeof o !== 'object') return;
    Object.keys(o).forEach(k => {
      const v = o[k];
      if (v && typeof v === 'object' && !Array.isArray(v) && Object.keys(v).some(x => /^device_/.test(x))) {
        const serials = Object.keys(v).filter(x => /serial/i.test(x)).map(x => String(v[x]).trim()).filter(Boolean);
        bt.push({ name: k, pid: String(v.device_productID || '').replace(/^0x/i, '0x').toUpperCase().replace(/^0X/, '0x'),
                  type: v.device_minorType || '', serials });
      } else walkBt(v);
    });
  };
  walkBt(prof('SPBluetoothDataType'));
  dbg('bluetooth devices', bt);
  otherCoverage.forEach(c => {
    const d = bt.find(b => b.serials.some(x => x.toUpperCase() === c.serial.toUpperCase()));
    if (!d) return;
    c.model = APPLE_AUDIO[d.pid] || '';
    c.btName = d.name;
  });
}

// --- output -----------------------------------------------------------------
const host = sh('/usr/sbin/scutil --get LocalHostName') || sh('hostname -s');
const L = 11, IND = ' '.repeat(2 + L);
const row = (k, v, sub) => { const r = ['  ' + label(pad(k, L)) + v]; if (sub) r.push(IND + dim(sub)); return r; };
const nw = Math.max(0, ...displays.map(d => d.name.length));
const width = Math.max(48, 2 + L + 3 + nw + 2 + Math.max(0, ...displays.map(d => d.res.length)));
const rule = '  ' + dim('─'.repeat(width - 2));

const out = ['', '  ' + accent('') + '  ' + bold(host) + '  ' + dim(product), rule];
out.push(...row('Model', bold(product), hw.machine_model ? 'Model identifier ' + hw.machine_model : ''));
out.push(...row('Chip', bold(chip), chipDetail));
out.push(...row('Memory', bold(hw.physical_memory || 'unknown')));
if (total) out.push(...row('Storage', bold(gb(total)), free ? gb(free) + ' available' : ''));
out.push(...row('macOS', bold(['macOS', osName, ver].filter(Boolean).join(' ')), build ? 'Build ' + build : ''));
out.push(...row('Displays', bold(displays.length ? String(displays.length) : 'None'),
  nBuiltin && nExt ? nBuiltin + ' built-in + ' + nExt + ' external' : nExt ? nExt + ' external' : ''));
displays.forEach((d, i) => out.push(IND + accent(String(i + 1)) + '  ' + pad(d.name, nw) + '  ' + dim(d.res)));
out.push(rule);

// Names for the other covered devices (serials block + warranty lines).
otherCoverage.forEach(c => { c.what = c.model ? c.model + (c.btName && c.btName !== c.model ? ' · ' + c.btName : '')
                                              : c.btName || 'model unknown (not paired with this Mac)'; });
const cap = w => w ? w[0].toUpperCase() + w.slice(1) : 'Device';

// AppleCare / warranty: two lines per device, this Mac first; status badge on
// the right; a bar for Apple's one-year Limited Warranty (the only plan whose
// length is known: the cache has no start date):
//   ● MacBook Pro (16-inch, M5 Pro)                      ACTIVE
//     Limited Warranty · until September 22, 2027
//     ████████████████████████████░░░░░░░░░░  9 of 12 months left
if (env('MACINFO_WARRANTY') !== '0') {
  out.push('  ' + label('AppleCare / warranty'));
  const fmt = d => MONTHS[d.getMonth()] + ' ' + d.getDate() + ', ' + d.getFullYear();
  const span = days => { const a = Math.abs(days);
    if (a < 60) return a + ' day' + (a === 1 ? '' : 's');
    if (a < 730) return Math.round(a / 30.44) + ' months';
    const y = Math.floor(a / 365.25), m = Math.round((a - y * 365.25) / 30.44);
    return y + ' year' + (y > 1 ? 's' : '') + (m ? ' ' + m + ' month' + (m > 1 ? 's' : '') : ''); };
  const SUB = '    ';
  const device = (name, c) => {
    const days = c && c.end ? Math.ceil((c.end - Date.now()) / 864e5) : null;
    const expired = c && (days !== null ? days < 0 : /expired/i.test(c.label));
    const plan = !c ? '' : /expired/i.test(c.label) ? 'No coverage' : (c.label || 'Coverage');
    const [paint, badge] = !c ? [dim, 'NOT CACHED'] : expired ? [red, 'EXPIRED'] :
      days !== null && days <= 60 ? [yellow, 'ENDING SOON'] : c.label ? [green, 'ACTIVE'] : [dim, 'UNKNOWN'];
    const head = '  ' + paint('●') + ' ' + bold(name);
    out.push(head + ' '.repeat(Math.max(2, width - [...vis(head)].length - badge.length)) + paint(badge));
    if (!c) {
      out.push(SUB + dim('Not cached yet: open System Settings › General › About once,'));
      out.push(SUB + dim('or look up the serial at https://checkcoverage.apple.com'));
      return;
    }
    const bar = days !== null && days >= 0 && days <= 366 && /limited warranty/i.test(c.label);
    const when = days === null ? '' : days < 0 ? 'ended ' + fmt(c.end) + ' · ' + span(days) + ' ago'
                                               : 'until ' + fmt(c.end) + (bar ? '' : ' · ' + span(days) + ' left');
    out.push(SUB + [plan, when].filter(Boolean).join(dim(' · ')));
    if (bar) {
      const BAR = Math.max(20, Math.min(38, width - 24)), full = Math.round(BAR * Math.min(days, 365) / 365);
      const left = Math.max(0, Math.round(days / 30.44));
      out.push(SUB + paint('█'.repeat(full)) + dim('░'.repeat(BAR - full)) + '  ' + left + ' of 12 months left');
    }
    if (days !== null && days >= 0 && days <= 60)
      out.push(SUB + yellow('→') + ' ' + dim('Add or extend AppleCare+: System Settings › General › About'));
  };
  device(product, myCoverage);
  otherCoverage.forEach(c => device(c.model || c.btName || cap(c.device), c));
  out.push('  ' + dim('External displays are not covered here.'));
  out.push(rule);
}

// Network: one row per hardware port (networksetup), live state from ifconfig.
//   ● Wi-Fi   en1  10.10.20.88   c0:c7:db:12:fd:9c   default
// Inactive Thunderbolt ports and bridges are hidden. MACs are the hardware
// addresses; a Wi-Fi "private address" in use is noted. --without-serialnumbers
// leaves the MACs out too (they identify the hardware). No network calls.
if (env('MACINFO_NETWORK') !== '0') {
  const ports = [];
  let cur = null;
  sh('/usr/sbin/networksetup -listallhardwareports 2>/dev/null').split('\n').forEach(l => {
    let m;
    if ((m = /^Hardware Port: (.*)$/.exec(l))) { cur = { port: m[1].trim() }; ports.push(cur); }
    else if (cur && (m = /^Device: (.*)$/.exec(l))) cur.dev = m[1].trim();
    else if (cur && (m = /^Ethernet Address: (.*)$/.exec(l))) cur.hw = m[1].trim().toLowerCase();
  });
  const defDev = sh("/sbin/route -n get default 2>/dev/null | awk '/interface:/{print $2}'");
  const rows = ports.filter(p => p.dev).map(p => {
    const ifc = sh('/sbin/ifconfig ' + p.dev + ' 2>/dev/null');
    const v4 = (ifc.match(/\binet (\d+\.\d+\.\d+\.\d+)/g) || []).map(x => x.split(' ')[1]);
    const v6 = (ifc.match(/\binet6 ([0-9a-f:]+)/g) || []).map(x => x.split(' ')[1]).filter(a => !/^fe80:/i.test(a));
    const ether = ((/\bether ([0-9a-f:]{17})/i.exec(ifc) || [])[1] || '').toLowerCase();
    const active = /status: active/.test(ifc) || v4.length > 0;
    return Object.assign(p, { v4, v6, ether, active, def: p.dev === defDev });
  // Hidden when inactive: Thunderbolt ports, bridges, and virtual adapters whose MAC
  // is locally administered (2nd bit of the 1st byte, e.g. 5e:… c2:…: macOS made it up).
  }).filter(p => p.active || !(/thunderbolt|bridge/i.test(p.port) || (parseInt((p.hw || '0').slice(0, 2), 16) & 2)));
  dbg('network ports', rows);
  if (rows.length) {
    const showMac = env('MACINFO_SERIALS') !== '0';
    const pw = Math.max(...rows.map(r => r.port.length)), dw = Math.max(...rows.map(r => r.dev.length));
    const iw = Math.max(13, ...rows.map(r => (r.v4[0] || 'not connected').length));
    const mw = Math.max(0, ...rows.map(r => (r.hw || '').length));
    out.push('  ' + label('Network'));
    rows.sort((a, b) => b.def - a.def || b.active - a.active);
    rows.forEach(r => {
      const dot = r.active ? (r.v4.length ? green('●') : yellow('●')) : dim('○');
      const ip = r.v4[0] ? bold(pad(r.v4[0], iw)) : dim(pad(r.active ? 'no IPv4' : 'not connected', iw));
      const mac = showMac && r.hw ? '  ' + serial(pad(r.hw, mw)) : '';
      out.push('  ' + dot + ' ' + pad(r.port, pw) + '  ' + dim(pad(r.dev, dw)) + '  ' + ip + mac +
               (r.def ? '  ' + accent('default') : ''));
      const extra = [];
      if (r.v4.length > 1) extra.push('also ' + r.v4.slice(1).join(', '));
      if (r.v6.length) extra.push('IPv6 ' + r.v6[0]);
      // Private Wi-Fi Address: the address in use (ifconfig ether) differs from the
      // hardware one. Reading the per-network setting itself needs root, so compare.
      if (/wi-?fi|airport/i.test(r.port) && r.active && r.ether && r.hw)
        extra.push(r.ether !== r.hw ? 'Private Wi-Fi Address on' + (showMac ? ': using ' + r.ether : '')
                                    : 'Private Wi-Fi Address off');
      else if (showMac && r.ether && r.hw && r.ether !== r.hw) extra.push('using ' + r.ether);
      if (extra.length) out.push('    ' + ' '.repeat(pw + dw + 4) + dim(extra.join(' · ')));
    });
    out.push(rule);
  }
}

// Serial numbers, always last: copy everything above this block to leave them
// out. Other devices on the Apple Account (AirPods...) come from macOS's coverage cache.
if (env('MACINFO_SERIALS') !== '0') {
  const serials = [['Mac', product, hw.serial_number || '']];
  displays.forEach((d, i) => { if (!d.builtin) serials.push(['Display ' + (i + 1), d.name, d.serial]); });
  otherCoverage.forEach(c => serials.push([cap(c.device), c.what, c.serial]));
  const w0 = Math.max(...serials.map(s => s[0].length)), w1 = Math.max(...serials.map(s => s[1].length));
  out.push('  ' + label('Serial numbers'));
  serials.forEach(s => out.push('  ' + pad(s[0], w0) + '  ' + dim(pad(s[1], w1)) + '  ' +
    (s[2] ? (s[2].startsWith('EDID ') ? dim(s[2]) : serial(s[2])) : dim('not reported'))));
  if (nBuiltin) out.push('  ' + dim('The built-in display has no serial of its own.'));
} else if (out[out.length - 1] === rule) out.pop();  // no trailing divider
out.push('');
out.join('\n');
JS
