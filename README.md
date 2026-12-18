```
    _   __     __  ____  _
   / | / /__  / /_/ __ \(_)___  ____ _
  /  |/ / _ \/ __/ /_/ / / __ \/ __ `/
 / /|  /  __/ /_/ _, _/ / / / / /_/ /
/_/ |_/\___/\__/_/ |_/_/_/ /_/\__, /
                             /____/
```

> *"One NetRing to rule them all"*

# NetRing

NetRing is a modular command line framework for PowerShell that bundles a collection of network tools into one interactive toolkit.

> **Status:** early development. The framework and its modules are being built step by step.

---

## Table of contents

- [Key features](#key-features)
- [Screenshots](#screenshots)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Usage](#usage)
- [Project structure](#project-structure)
- [Writing a module](#writing-a-module)
- [Roadmap](#roadmap)

---

## Key features

- **Interactive menus.** Pick a category and a tool by typing its number
- **Aliases for speed.** Type `ALIAS PARAMETER PARAMETER` instead of clicking through several menu levels.
- **Modular by design.** Every tool lives in its own module. A broken or missing module never takes down the framework or any other module.
- **Network focused.** The toolkit concentrates on network diagnostics, discovery and administration.
- **Pure PowerShell.** No external installer needed; NetRing runs from the PowerShell console you already use.

## Screenshots

<table>
  <tr>
    <td width="50%"><a href="Img/Screenshot1.png"><img src="Img/Screenshot1.png" alt="Screenshot 1" width="100%"></a></td>
    <td width="50%"><a href="Img/Screenshot2.png"><img src="Img/Screenshot2.png" alt="Screenshot 2" width="100%"></a></td>
  </tr>
  <tr>
    <td width="50%"><a href="Img/Screenshot3.png"><img src="Img/Screenshot3.png" alt="Screenshot 3" width="100%"></a></td>
    <td width="50%"><a href="Img/Screenshot4.png"><img src="Img/Screenshot4.png" alt="Screenshot 4" width="100%"></a></td>
  </tr>
  <tr>
    <td width="50%"><a href="Img/Screenshot5.png"><img src="Img/Screenshot5.png" alt="Screenshot 5" width="100%"></a></td>
    <td width="50%"><a href="Img/Screenshot6.png"><img src="Img/Screenshot6.png" alt="Screenshot 6" width="100%"></a></td>
  </tr>
</table>

## How it works

NetRing has a small core and a set of independent modules.

| Component | Responsibility |
|-----------|----------------|
| **Core** | Shows the banner with a short network summary (one line per active adapter: IP/prefix, gateway, DHCP server, DNS), builds the menus, parses aliases and loads the modules. |
| **Modules** | Each module contains one or more tools and registers its own menu entries and aliases with the core. |
| **Isolation layer** | Every module is loaded and executed inside its own error boundary. If a module fails to load or throws an error, NetRing reports it and keeps running. |

Because modules only talk to the core and never to each other directly, you can add, update or remove a module without touching the rest of the toolkit.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7
- Administrator rights may be needed for some network tools

## Getting started

### 1. Get the files

Put NetRing in a folder of your choice, for example `C:\Tools\NetRing`.

```powershell
git clone https://github.com/jeroencools/NetRing.git C:\Tools\NetRing
```

Or download the ZIP from GitHub and extract it. Windows marks every file from a downloaded ZIP as "from the internet", and PowerShell then refuses to load the unsigned scripts (every module shows up as failed). Remove that mark once:

```powershell
Get-ChildItem -Path C:\Tools\NetRing -Recurse | Unblock-File
```

With `git clone` this step is not needed.

### 2. Allow scripts (once)

Windows PowerShell blocks all scripts by default. Allow local scripts for your own account; this needs no administrator rights:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

`RemoteSigned` runs scripts on your own disk and still blocks unsigned scripts from the internet. If you would rather not change it permanently, allow scripts for the current window only with `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` (you have to repeat that in every new window).

On a managed computer (school or company) the policy may be set by Group Policy or Intune. `Get-ExecutionPolicy -List` shows it: when `MachinePolicy` or `UserPolicy` is `AllSigned` or `Restricted`, the commands above have no effect and NetRing can only run when its scripts are signed.

### 3. Start NetRing

```powershell
cd C:\Tools\NetRing

# Start the toolkit
.\NetRing.ps1

# Or run one alias directly and return to PowerShell
.\NetRing.ps1 trace 8.8.8.8
```

### 4. Start NetRing from anywhere (optional)

Add a small `netring` command to your PowerShell profile. Run this once from the NetRing folder:

```powershell
cd C:\Tools\NetRing
if (-not (Test-Path $PROFILE)) { New-Item -ItemType File -Path $PROFILE -Force | Out-Null }
Add-Content -Path $PROFILE -Value ("function netring {{ & '{0}' @args }}" -f (Resolve-Path .\NetRing.ps1).Path)
. $PROFILE
```

From now on you can type `netring` in every PowerShell window, also with an alias and its parameters:

```powershell
netring
netring trace 8.8.8.8
netring dig vibo.be compare
```

Good to know:

- The profile is a script too, so it only loads when scripts are allowed (step 2).
- Windows PowerShell 5.1 and PowerShell 7 each have their own profile. Use both? Run the commands in both.
- Moved the NetRing folder? Open the profile with `notepad $PROFILE` and fix the path.
- Update NetRing with `git -C C:\Tools\NetRing pull` (or download and unblock the new ZIP).

### Update

With git:

```powershell
git -C C:\Tools\NetRing pull
```

Modules you added yourself in their own folder under `Modules` are left alone by `git pull`. Did you change one of the NetRing files itself? Then git refuses to overwrite it; keep your change aside with `git -C C:\Tools\NetRing stash` first.

With the ZIP: copy your own modules (if any) somewhere safe, delete the NetRing folder, extract the new ZIP to the same place, put your modules back and unblock the files again (step 1). Extracting over the old folder works too, but files that were removed from NetRing then stay behind.

The `netring` command in your profile keeps working as long as the folder stays in the same place. Is NetRing still open? Type `reload` to load the new modules, or restart it.

### Uninstall

Close NetRing first, then:

```powershell
# 1. Remove the netring command from your profile (other lines in the profile stay)
(Get-Content $PROFILE) | Where-Object { $_ -notmatch '^function netring \{' } | Set-Content $PROFILE
Remove-Item Function:\netring -ErrorAction SilentlyContinue

# 2. Remove the NetRing folder
Remove-Item -Path C:\Tools\NetRing -Recurse -Force
```

Optional:

```powershell
# 3. Remove your saved results (CSV exports of ports, pulse, traffic and conns)
Remove-Item -Path (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'NetRing') -Recurse -Force

# 4. Put the execution policy back to the default (only if no other script of yours needs it)
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy Undefined
```

Using both Windows PowerShell 5.1 and PowerShell 7? Run step 1 in both, as each has its own profile.

## Usage

### Menu mode

The main menu always shows the same categories in the same order, so the numbers never change when modules are added. Empty categories are shown in gray with `0 tools`.

| Nr | Category | Question it answers |
|----|----------|---------------------|
| 1 | This machine | How is my own computer set up? |
| 2 | Discovery | What is on the network, and which services do the hosts run? |
| 3 | Connectivity | Can I reach a host, and along which path? |
| 4 | DNS & Web | Does the name resolve, and what does the server answer? |
| 5 | Security | Is it set up safely? |
| 6 | Monitoring | What happens over time? |
| 7 | Calculators | Network math, no network needed |

The order runs from your own computer outwards. New categories are only added at the bottom, so the numbers of the existing ones stay the same.

The categories are defined in `Core/Categories.psd1`. Modules with an unknown category end up in an extra category `Other`.

After starting NetRing you see the main menu. Type a number and press Enter to go one level deeper. Use `0` (or `back`) to return to the previous menu. Several numbers on one line form a path from the main menu, so `3 1` always opens the first tool of Connectivity.


### Alias mode

Navigating with numbers is great for exploring but slow when you know exactly what you want. Every tool therefore also has an alias. Instead of typing

```
5 [Enter]  3 [Enter]  2 [Enter]  ...
```

you type the alias followed by its parameters on a single line:

```
netring> ALIAS PARAMETER PARAMETER
```

Parameters are positional in the order shown by `help <alias>`. Named parameters also work and can be mixed:

```
netring> trace 8.8.8.8 20
netring> trace 8.8.8.8 -Probes 1 -Resolve off
```

Required parameters you leave out are asked for interactively.

Built in commands:

| Command | Description |
|---------|-------------|
| `help` | Show general help. |
| `help <alias>` | Show help and parameters for a specific tool. |
| `aliases` | List all available aliases. |
| `modules` | List loaded modules and their status. |
| `menu` / Enter | Show the current menu again. In the main menu the banner and the network summary come back too, freshly read. |
| `back` / `0` | Return to the previous menu. |
| `reload` | Reload all modules without restarting. |
| `clear` | Clear the screen. |
| `exit` | Quit NetRing. |

## Project structure

```
NetRing/
├── NetRing.ps1               # Entry point
├── Core/                     # The core, never contains tool logic
│   ├── Categories.psd1       # Menu categories: order and names        
│   ├── Console.ps1           # Banner, network summary, colors, output helpers
│   ├── ModuleLoader.ps1      # Discovers, validates and loads modules
│   ├── AliasParser.ps1       # Tokenizer, argument binding, error boundary
│   └── Menu.ps1              # Menu engine, built in commands, shell loop
├── Img/                      # Screenshots used in this README
├── Modules/                  # One folder per module
│   ├── _Template/            # Starting point for a new module (ignored)
│   ├── AdapterControl/
│   ├── Dig/
│   ├── LanInfo/
│   ├── NetScan/
│   ├── PortScan/
│   ├── Connections/
│   ├── Pulse/
│   ├── Traffic/
│   ├── VisualTrace/
│   └── WebExplain/
│       ├── module.psd1       # Metadata: name, version, menu entries, aliases
│       └── module.psm1       # Tool logic
└── README.md
```

## Modules

| Module | Category | Alias | Description |
|--------|----------|-------|-------------|
| NetScan | Discovery | `scan [Subnet] [Timeout] [Resolve] [Ask]` | Who is on my network? Scans a subnet (`192.168.1.0/24`), a range (`192.168.1.100-200`) or one address. Pings every address in parallel and combines it with the ARP table (devices that block ping still show up), vendor from the MAC address, hostname and a rough guess of the device type based on gateway, name, vendor and TTL. No port scan. Asks for confirmation and warns to only scan networks you may scan. Put the IEEE `oui.txt` in `Modules/NetScan` for a complete vendor list. |
| PortScan | Discovery | `ports <Target> [Ports] [Timeout] [Banner] [Show] [Ask] [Export]` | TCP connect scan of one host, a range or a subnet. Ports as a single port, list, range or preset (`top`, `web`, `windows`, `mail`, `remote`, `all`). Shows open, closed (refused) and filtered (no answer, firewall), with service explanation, risk notes and optional banners. One host: a table; several hosts: a grid (up to 8 ports) or a list of open ports. Exports the open ports to CSV (all ports with `-Show all`) with the list separator of the computer (`;` on a Belgian Windows). |
| WebExplain | DNS & Web | `explain <Url> [Follow] [Timeout] [DnsServer]` | Shows step by step what happens when you open a website: DNS lookup (hosts file, local DNS cache or which DNS server answered, authoritative or not, with CNAMEs and TTL; `-DnsServer` asks a chosen server directly), the TCP three-way handshake, TLS with protocol, cipher and certificate chain, the HTTP request and the response headers with a short explanation. Ends with a timeline per phase and follows redirects. |
| Dig | DNS & Web | `dig <Name> [Type] [Server] [View]` | dig for Windows that shows the whole path of a DNS request. Accepts dig style input in any order: `dig google.be MX @1.1.1.1 +short`, an IP address for a reverse lookup (`dig 8.8.8.8`, `dig -x 8.8.8.8`). Speaks the DNS protocol itself (UDP, TCP when the answer is too big, EDNS) and shows the classic dig output (header, flags, question, answer, authority and additional sections, query time). Then follows the request step by step: the stub resolver of this PC (hosts file and DNS cache), your DNS server and whether it is a forwarder or a resolver (found with a whoami question, with the owner such as Telenet, Cloudflare or Google), and a walk of its own from a root server via the TLD servers to the authoritative name server, with referrals, glue and CNAMEs. When a firewall only lets DNS through to your own DNS server (common on school networks), it shows the path as known by your DNS server instead: the root, TLD and authoritative name servers of every zone, asked through that server. Tells whether your DNS server walks the tree itself (like Unbound) or forwards to another resolver, by comparing its outgoing address with your public address (over DNS, or HTTPS when DNS is blocked). Detects DNS interception (a "root server" that answers with recursion), compares your DNS server's answer with the authoritative one and tells from the TTL whether it came from a cache. Ends with a compact path line. `-View dig` gives only the dig output, `trace` only the path, `short` only the answers. `compare` (`dig kotaku.com compare`) asks your DNS server, Google, Cloudflare, Quad9, Cisco OpenDNS and the authoritative name server the same question at the same time and shows one table with answer, TTL, time and a verdict per resolver: same, other addresses (CDN), hidden (NXDOMAIN while the name exists), blocked with the reason the resolver gives (Extended DNS Error, such as `16 Censored`), a sinkhole address (`0.0.0.0`), a redirect, or no answer (dropped by a firewall) versus refused (Reject). The public resolvers to compare are listed in `$script:PublicResolvers` in `module.psm1`. Record types: A, AAAA, MX, NS, TXT, CNAME, SOA, PTR, SRV, CAA, DS, DNSKEY. |
| VisualTrace | Connectivity | `trace <Target> [MaxHops] [Timeout] [Probes] [Resolve]` | Traceroute that draws the path hop by hop with latency bars, network zones (LAN, CGNAT, PUBLIC), latency jumps and a compact path map. |
| AdapterControl | This machine | `nic [Adapter] [Action] [Address] [Gateway] [Dns]` | Choose an adapter and get the actions that fit it: set a static IP (address, subnet, gateway, DNS) or put everything back to automatic (DHCP for IP, gateway and DNS), set DNS servers (or auto), renew or release the DHCP lease, restart, disable or enable the adapter, flush the DNS cache. Shows before and after, asks before applying, checks that a new static IP is free (ping) and puts the old configuration back when setting it fails. Example: `nic ethernet static 192.168.1.50/24 192.168.1.1 1.1.1.1,8.8.8.8`. Most actions need administrator rights. |
| LanInfo | This machine | `lan [Filter] [View] [All]` | Network configuration per adapter: IP, subnet mask, network range, gateway, DHCP (and DHCP server), DNS, IPv6, MAC and MTU. Marks the adapter of the default route and warns for APIPA addresses. `-View table` gives one line per adapter. |
| Pulse | Monitoring | `pulse [Targets] [Interval] [Duration] [Timeout] [Export]` | Live heartbeat: pings several targets in parallel every round and draws a small latency graph per target, with the last value and the share of answered pings. Automatic targets are the gateway, the DNS server, an internet address and a name, so it can tell where the connection breaks: your own network, beyond it (firewall, modem, provider) or only DNS. Logs every outage (2 or more lost pings in a row) with start, end and duration, ends with a summary and a timeline (the whole run as one bar per target) and saves it to CSV (one row per target: sent, lost, loss %, min/avg/max ms, outages, downtime, status), plus a full log `-log.csv` with one row per round (time and the ms per target, empty = lost, ready for an Excel line chart) and the outages in `-outages.csv` when there were any. Stop with `q`, or set a duration (`10m`, `8h`). |
| Traffic | Monitoring | `traffic [Adapter] [Interval] [Duration] [Export]` | Live download and upload graph of one adapter (automatically the one you use for the internet), read from the byte counters of the adapter itself, so it measures all traffic and needs no administrator rights. Shows the current speed, peak, average and total, ends with a summary and a timeline of the whole run and saves it to CSV, plus a full log `-log.csv` with one row per measurement in Mbit/s and bytes. Stop with `q`. |
| Connections | Monitoring | `conns [Program] [Interval] [Duration] [State] [Resolve] [Export]` | Live list of the open TCP connections per program, with the server name and its owner (Microsoft, Google, Amazon, ...). Names come from the Windows DNS cache first (the names your programs really looked up), then from a reverse lookup. New connections light up with `+`, closed ones fade with `-`. Connections from one program to the same server and port are merged into one row (`x6`). When the list does not fit, it switches to one line per program; `v` switches the view, the arrow keys and PgUp/PgDn scroll. Filter on a program or PID (`conns chrome`). Ends with a summary per program and a bar chart per owner, and saves both to CSV, plus a log `-log.csv` with every connection seen. Stop with `q`. |

## Writing a module

A module is a self contained folder inside `Modules/`. It describes itself to the core through its metadata: its name, the menu category it belongs to, the tools it offers and the alias for each tool. The core discovers the module at startup and adds it to the menus automatically.

The quickest start is to copy `Modules/_Template` to `Modules/<ModuleName>` and edit both files. Folders whose name starts with `_` are skipped by the loader.

`module.psd1` keys:

| Key | Required | Meaning |
|-----|----------|---------|
| `Name`, `Version` | yes | Module name and version. |
| `Category` | yes | Key of a category in `Core/Categories.psd1`: `local`, `discovery`, `connectivity`, `web` (DNS & Web), `security`, `monitoring` or `calculators`. Several modules can share a category. |
| `Tools` | yes | List of tools. Each tool has `Name`, `Alias`, `Command` and optionally `Description`, `Parameters` and `Examples`. |
| `MinPSVersion` | no | Minimum PowerShell version, for example `'5.1'`. |

Per tool you can also set `Interactive = $true`. In menu mode the core then does not ask for the parameters, because the tool asks for its own input (like `nic`).

Per tool you can also set `Order` to choose its position in the category menu: lower comes first, the default is 50, and tools with the same `Order` are sorted by name. Discovery uses it to show `scan` (10) before `ports` (20).

Every entry in `Parameters` has a `Name` that matches a parameter of the PowerShell function, plus `Required`, `Default` (shown in menus and help) and `Description`. The order of the list is the positional order in alias mode.

What the loader checks: both files exist, the metadata is complete, the module code loads, every `Command` is exported and every alias is unique, has no spaces, is not a number and is not a built in command. A module that fails a check is marked as failed in `modules` and the rest of NetRing keeps working. If two modules claim the same alias, the module that loads first (alphabetical folder order) keeps it.

Guidelines for every module:

1. Keep all logic inside the module folder.
2. Do not call functions of other modules directly.
3. Validate input and handle errors inside the module.
4. Provide a help text for every alias.
5. Use only ASCII characters in `.ps1`, `.psm1` and `.psd1` files. Windows PowerShell 5.1 misreads other characters in files saved without a BOM; build symbols with `[char]0x2500` and the like.
6. Write output with `Write-Host` and throw an error when something goes wrong. The core catches the error and shows it together with the usage line.

## Roadmap

- [x] Core: menus, aliases, module loader with error isolation
- [x] VisualTrace module (`trace`)
- [x] LanInfo module (`lan`)
- [x] AdapterControl module (`nic`)
- [x] WebExplain module (`explain`)
- [x] NetScan module (`scan`)
- [x] PortScan module (`ports`)
- [x] Pulse module (`pulse`)
- [x] Traffic module (`traffic`)
- [x] Connections module (`conns`)
- [x] Dig module (`dig`)
- [ ] Next modules: to be decided