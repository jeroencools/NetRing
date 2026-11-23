# NetRing core: console helpers (banner, colored output, small UI pieces).
# This file only contains ASCII characters on purpose: Windows PowerShell 5.1
# misreads non-ASCII characters in scripts saved without a BOM.

# NetRing color theme, inspired by the One Ring: gold, dark gold and the
# fire of Mount Doom. Change the colors here, the whole core follows.
# Allowed values: the 16 console colors (Get-Help about_Colors or
# [enum]::GetNames([System.ConsoleColor])).
$script:NRTheme = @{
    # Note: in Windows Terminal 'DarkYellow' is the real gold and 'Yellow'
    # is a pale cream color.
    Primary = 'DarkYellow'   # titles, prompt: gold
    Accent  = 'DarkYellow'   # underlines, tagline
    Key     = 'Yellow'       # menu numbers, aliases, usage lines: pale gold
    Text    = 'White'        # normal text
    Muted   = 'Gray'         # secondary text
    Dim     = 'DarkGray'     # hints, lines
    Ok      = 'DarkYellow'   # loaded, success
    Warn    = 'Yellow'       # warnings (always with [!])
    Error   = 'Red'          # errors: fire
    # Banner, top to bottom: the gold of the ring melting into the fire.
    Banner  = @('Yellow', 'Yellow', 'DarkYellow', 'DarkYellow', 'Red', 'DarkRed')
}

function Initialize-NRConsole {
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    } catch {
        # Some hosts (for example the ISE) do not allow this. Not fatal.
    }
}

function Write-NRBanner {
    param([Parameter(Mandatory)][hashtable]$Context)

    $banner = @'
    _   __     __  ____  _
   / | / /__  / /_/ __ \(_)___  ____ _
  /  |/ / _ \/ __/ /_/ / / __ \/ __ `/
 / /|  /  __/ /_/ _, _/ / / / / /_/ /
/_/ |_/\___/\__/_/ |_/_/_/ /_/\__, /
                             /____/
'@
    Write-Host ''
    $lines = $banner -split "\r?\n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $color = $script:NRTheme.Banner[[math]::Min($i, $script:NRTheme.Banner.Count - 1)]
        Write-Host $lines[$i] -ForegroundColor $color
    }
    Write-Host '   "One NetRing to rule them all"' -ForegroundColor $script:NRTheme.Accent
    Write-Host ''
    Write-NRNicSummary
    Write-Host ''
    $loaded = @($Context.Modules | Where-Object { $_.Status -eq 'Loaded' }).Count
    $failed = @($Context.Modules | Where-Object { $_.Status -eq 'Failed' }).Count
    Write-Host ("   v{0}  |  {1} module(s) loaded" -f $Context.Version, $loaded) -ForegroundColor $script:NRTheme.Muted -NoNewline
    if ($failed -gt 0) {
        Write-Host ("  |  {0} module(s) failed, type 'modules'" -f $failed) -ForegroundColor $script:NRTheme.Warn
    } else {
        Write-Host ''
    }
    Write-Host "   Type 'help' for help or 'aliases' for all shortcuts." -ForegroundColor $script:NRTheme.Dim
    Write-Host ''
}

function Write-NRTitle {
    param([Parameter(Mandatory)][string]$Text)
    Write-Host ''
    Write-Host ("  {0}" -f $Text) -ForegroundColor $script:NRTheme.Primary
    Write-Host ("  {0}" -f ('=' * $Text.Length)) -ForegroundColor $script:NRTheme.Accent
}

function Write-NRMenuItem {
    param(
        [Parameter(Mandatory)][string]$Key,
        [Parameter(Mandatory)][string]$Label,
        [string]$Hint = ''
    )
    Write-Host ("   {0,3}) " -f $Key) -ForegroundColor $script:NRTheme.Key -NoNewline
    Write-Host ("{0,-32}" -f $Label) -ForegroundColor $script:NRTheme.Text -NoNewline
    if ($Hint) {
        Write-Host $Hint -ForegroundColor $script:NRTheme.Dim
    } else {
        Write-Host ''
    }
}

function Write-NRInfo {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host ("  [*] {0}" -f $Message) -ForegroundColor $script:NRTheme.Muted
}

function Write-NRWarn {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host ("  [!] {0}" -f $Message) -ForegroundColor $script:NRTheme.Warn
}

function Write-NRError {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host ("  [x] {0}" -f $Message) -ForegroundColor $script:NRTheme.Error
}

# ----------------------------------------------------------------------------
# Network summary under the banner: one short line per active adapter.
# Read fresh every time the banner is shown (so a DHCP renew is visible).
# Any problem here only hides the summary, it never stops NetRing.
# ----------------------------------------------------------------------------

function Get-NRActiveNics {
    # Returns @{ Name; Ip; Prefix; Gateway; Dhcp; Dns } per connected adapter
    # with an IPv4 address. Uses CIM (WMI): one query, also gives the DHCP server.
    $ipv4 = '^\d{1,3}(\.\d{1,3}){3}$'
    $result = @()
    if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) { return }

    $configs = @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled = TRUE' -ErrorAction Stop)

    # Friendly names ("Wi-Fi", "Ethernet") of the adapters that are connected.
    $names = @{}
    $namesKnown = $false
    try {
        foreach ($a in @(Get-CimInstance -ClassName Win32_NetworkAdapter -Filter 'NetEnabled = TRUE' -ErrorAction Stop)) {
            $names[[int]$a.InterfaceIndex] = [string]$a.NetConnectionID
        }
        $namesKnown = $true
    } catch { }

    foreach ($c in $configs) {
        $index = [int]$c.InterfaceIndex
        if ($namesKnown -and -not $names.ContainsKey($index)) { continue }   # not connected

        $ips = @($c.IPAddress)
        $masks = @($c.IPSubnet)
        $ip = ''
        $mask = ''
        for ($i = 0; $i -lt $ips.Count; $i++) {
            if ([string]$ips[$i] -match $ipv4 -and [string]$ips[$i] -ne '0.0.0.0') {
                $ip = [string]$ips[$i]
                if ($i -lt $masks.Count) { $mask = [string]$masks[$i] }
                break
            }
        }
        if (-not $ip) { continue }

        $prefix = ''
        if ($mask -match $ipv4) {
            $bits = 0
            foreach ($octet in $mask.Split('.')) { $bits += ([Convert]::ToString([int]$octet, 2) -replace '0', '').Length }
            $prefix = [string]$bits
        }

        $name = ''
        if ($names.ContainsKey($index)) { $name = $names[$index] }
        if (-not $name) { $name = [string]$c.Description }

        $dhcp = 'static'
        if ($c.DHCPEnabled) {
            $dhcp = '?'
            if ([string]$c.DHCPServer -match $ipv4) { $dhcp = [string]$c.DHCPServer }
        }

        $result += @{
            Name    = $name
            Ip      = $ip
            Prefix  = $prefix
            Gateway = (@($c.DefaultIPGateway | Where-Object { [string]$_ -match $ipv4 }) -join ', ')
            Dhcp    = $dhcp
            Dns     = @($c.DNSServerSearchOrder | Where-Object { [string]$_ -match $ipv4 })
        }
    }
    # Adapters with a gateway (the ones that reach the internet) first.
    # The caller wraps the output in @(), so no array tricks are needed here.
    $result | Sort-Object @{ Expression = { if ($_.Gateway) { 0 } else { 1 } } }, @{ Expression = { $_.Name } }
}

function Write-NRNicSummary {
    try {
        $nics = @(Get-NRActiveNics)
    } catch {
        Write-Host '   (network information not available)' -ForegroundColor $script:NRTheme.Dim
        return
    }
    if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) {
        Write-Host '   (network information is only shown on Windows)' -ForegroundColor $script:NRTheme.Dim
        return
    }
    if ($nics.Count -eq 0) {
        Write-Host '   No active network connection.' -ForegroundColor $script:NRTheme.Warn
        return
    }
    foreach ($n in $nics) {
        $name = $n.Name
        if ($name.Length -gt 15) { $name = $name.Substring(0, 14) + '~' }
        $address = $n.Ip
        if ($n.Prefix) { $address = "{0}/{1}" -f $n.Ip, $n.Prefix }
        $gateway = $n.Gateway
        if (-not $gateway) { $gateway = '-' }
        $dns = @($n.Dns) -join ', '
        if (-not $dns) { $dns = '-' }

        Write-Host ("   {0,-16}" -f $name) -ForegroundColor $script:NRTheme.Key -NoNewline
        Write-Host ("{0,-19}" -f $address) -ForegroundColor $script:NRTheme.Text -NoNewline
        Write-Host 'gw ' -ForegroundColor $script:NRTheme.Dim -NoNewline
        Write-Host ("{0,-16}" -f $gateway) -ForegroundColor $script:NRTheme.Muted -NoNewline
        Write-Host 'dhcp ' -ForegroundColor $script:NRTheme.Dim -NoNewline
        Write-Host ("{0,-16}" -f $n.Dhcp) -ForegroundColor $script:NRTheme.Muted -NoNewline
        Write-Host 'dns ' -ForegroundColor $script:NRTheme.Dim -NoNewline
        Write-Host $dns -ForegroundColor $script:NRTheme.Muted
    }
}
