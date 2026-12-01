# NetRing module: Connections
# Which programs on this computer talk to which servers? Shows the open TCP
# connections per program, live, with the name of every server and who owns
# it (Microsoft, Google, Amazon, ...). New connections light up, closed ones
# fade out. At the end: a summary per program and per owner, and CSV export.
#
# Names come from Windows' own DNS cache first (the names your programs
# really looked up), then from a reverse lookup of the address.
#
# Works on Windows PowerShell 5.1 and PowerShell 7, no administrator rights.
# This file only contains ASCII characters: symbols are built with [char].

Set-StrictMode -Version 2.0

$script:Sym = @{
    H    = [string][char]0x2500   # horizontal line
    Full = [string][char]0x2588   # full block
    ArrowUp   = [string][char]0x2191
    ArrowDown = [string][char]0x2193
}

# Color theme, inspired by the One Ring (same palette as the other modules).
$script:Theme = @{
    Title = 'DarkYellow'
    Key   = 'Yellow'
    Text  = 'White'
    Muted = 'Gray'
    Dim   = 'DarkGray'
    Ok    = 'DarkYellow'
    Warn  = 'Yellow'
    Fire  = 'Red'
    New   = 'Yellow'
    Gone  = 'DarkRed'
}

$script:FreshRounds = 3       # a new connection stays highlighted this many refreshes
$script:FadeRounds = 2        # a closed connection stays visible this many refreshes
$script:MaxLookups = 16       # reverse lookups started per refresh

# Owner by the end of the server name. Checked from the most specific suffix.
$script:Owners = [ordered]@{
    'Google'     = @('1e100.net', 'google.com', 'google.be', 'googleapis.com', 'gstatic.com', 'googleusercontent.com', 'youtube.com', 'ytimg.com', 'googlevideo.com', 'ggpht.com', 'doubleclick.net', 'gvt1.com', 'gvt2.com', 'googlesyndication.com', 'google-analytics.com', 'withgoogle.com', 'gmail.com')
    'Microsoft'  = @('microsoft.com', 'msft.net', 'msedge.net', 'azure.com', 'azure.net', 'azureedge.net', 'azurefd.net', 'windows.net', 'windows.com', 'windowsupdate.com', 'live.com', 'live.net', 'office.com', 'office.net', 'office365.com', 'outlook.com', 'skype.com', 'bing.com', 'bing.net', 'msn.com', 'sharepoint.com', 'onedrive.com', 'onenote.com', 'trafficmanager.net', 'cloudapp.net', 'microsoftonline.com', 'msauth.net', 'msftauth.net', 'xboxlive.com', 'xbox.com', 'visualstudio.com', 'vscode.dev', 'github.com', 'githubusercontent.com', 'linkedin.com', 'licdn.com', 'teams.cdn.office.net', 'msecnd.net', 'aka.ms')
    'Apple'      = @('apple.com', 'icloud.com', 'icloud-content.com', 'mzstatic.com', 'aaplimg.com', 'apple-dns.net', 'cdn-apple.com')
    'Amazon'     = @('amazonaws.com', 'amazon.com', 'amazon.de', 'amazon.nl', 'cloudfront.net', 'awsglobalaccelerator.com', 'a2z.com', 'amazontrust.com')
    'Cloudflare' = @('cloudflare.com', 'cloudflare.net', 'cloudflare-dns.com', 'one.one.one.one')
    'Akamai'     = @('akamai.net', 'akamaiedge.net', 'akamaitechnologies.com', 'akamaized.net', 'edgekey.net', 'edgesuite.net', 'akadns.net', 'akamaihd.net')
    'Meta'       = @('facebook.com', 'facebook.net', 'fbcdn.net', 'instagram.com', 'cdninstagram.com', 'whatsapp.com', 'whatsapp.net', 'messenger.com')
    'Fastly'     = @('fastly.net', 'fastlylb.net', 'fastly.com')
    'Spotify'    = @('spotify.com', 'scdn.co', 'spotifycdn.com')
    'Discord'    = @('discord.com', 'discord.gg', 'discord.media', 'discordapp.com', 'discordapp.net')
    'Valve'      = @('steampowered.com', 'steamserver.net', 'steamcontent.com', 'steamstatic.com', 'valve.net')
    'Dropbox'    = @('dropbox.com', 'dropboxapi.com', 'dropbox-dns.com')
    'Zoom'       = @('zoom.us', 'zoom.com')
    'Smartschool' = @('smartschool.be')
    'Mozilla'    = @('mozilla.com', 'mozilla.org', 'mozilla.net', 'firefox.com')
    'Adobe'      = @('adobe.com', 'adobe.io', 'adobelogin.com', 'typekit.net')
    'Hetzner'    = @('your-server.de', 'hetzner.com', 'hetzner.de')
    'OVH'        = @('ovh.net', 'ovh.com', 'ip-51-38-0.eu')
    'Telenet'    = @('telenet.be', 'telenet-ops.be')
    'Proximus'   = @('proximus.be', 'skynet.be')
}

# Well-known addresses that have no useful reverse name.
$script:KnownAddresses = @{
    '1.1.1.1' = @('one.one.one.one', 'Cloudflare'); '1.0.0.1' = @('one.one.one.one', 'Cloudflare')
    '8.8.8.8' = @('dns.google', 'Google');          '8.8.4.4' = @('dns.google', 'Google')
    '9.9.9.9' = @('dns.quad9.net', 'Quad9');        '149.112.112.112' = @('dns.quad9.net', 'Quad9')
}

$script:Services = @{
    20 = 'ftp'; 21 = 'ftp'; 22 = 'ssh'; 23 = 'telnet'; 25 = 'smtp'; 53 = 'dns'; 80 = 'http'; 110 = 'pop3'
    123 = 'ntp'; 135 = 'rpc'; 139 = 'netbios'; 143 = 'imap'; 389 = 'ldap'; 443 = 'https'; 445 = 'smb'
    465 = 'smtps'; 587 = 'smtp'; 636 = 'ldaps'; 853 = 'dns-tls'; 993 = 'imaps'; 995 = 'pop3s'
    1433 = 'mssql'; 1883 = 'mqtt'; 3306 = 'mysql'; 3389 = 'rdp'; 3478 = 'stun'; 5222 = 'xmpp'
    5223 = 'apple-push'; 5228 = 'google-push'; 5432 = 'postgres'; 5900 = 'vnc'; 7680 = 'delivery'
    8080 = 'http-alt'; 8443 = 'https-alt'; 8883 = 'mqtts'; 9000 = 'http-alt'
}

# ----------------------------------------------------------------------------
# Reading the connections
# ----------------------------------------------------------------------------

function ConvertTo-ConnState {
    # netstat state text -> the names Get-NetTCPConnection uses.
    param([string]$Text)
    switch ($Text.ToUpperInvariant()) {
        'ESTABLISHED' { return 'Established' }
        'TIME_WAIT'   { return 'TimeWait' }
        'CLOSE_WAIT'  { return 'CloseWait' }
        'SYN_SENT'    { return 'SynSent' }
        'SYN_RECEIVED' { return 'SynReceived' }
        'FIN_WAIT_1'  { return 'FinWait1' }
        'FIN_WAIT_2'  { return 'FinWait2' }
        'LAST_ACK'    { return 'LastAck' }
        'CLOSING'     { return 'Closing' }
        'LISTENING'   { return 'Listen' }
        default       { return $Text }
    }
}

function Split-ConnEndpoint {
    # '10.0.0.1:443' or '[2a00::1]:443' -> @(address, port)
    param([string]$Text)
    $i = $Text.LastIndexOf(':')
    if ($i -lt 0) { return @($Text, 0) }
    $address = $Text.Substring(0, $i).Trim('[', ']')
    $port = 0
    [void][int]::TryParse($Text.Substring($i + 1), [ref]$port)
    return @($address, $port)
}

function ConvertFrom-ConnNetstat {
    # Parses the TCP lines of 'netstat -ano' (Windows format).
    param([string[]]$Lines)
    foreach ($line in $Lines) {
        if ($line -notmatch '^\s*TCP\s+(\S+)\s+(\S+)\s+(\S+)\s+(\d+)\s*$') { continue }
        $local = Split-ConnEndpoint $Matches[1]
        $remote = Split-ConnEndpoint $Matches[2]
        @{
            LocalAddress  = $local[0]; LocalPort = $local[1]
            RemoteAddress = $remote[0]; RemotePort = $remote[1]
            State         = ConvertTo-ConnState $Matches[3]
            Pid           = [int]$Matches[4]
        }
    }
}

function Get-ConnRaw {
    # All TCP connections as hashtables. Get-NetTCPConnection when it exists,
    # otherwise netstat. Returns @{ Source; Items }.
    if (Get-Command -Name Get-NetTCPConnection -ErrorAction SilentlyContinue) {
        $items = foreach ($c in @(Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
            @{
                LocalAddress  = [string]$c.LocalAddress; LocalPort = [int]$c.LocalPort
                RemoteAddress = [string]$c.RemoteAddress; RemotePort = [int]$c.RemotePort
                State         = [string]$c.State
                Pid           = [int]$c.OwningProcess
            }
        }
        return @{ Source = 'Get-NetTCPConnection'; Items = @($items) }
    }
    if ($env:OS -eq 'Windows_NT') {
        $lines = @(& netstat.exe -ano 2>$null)
        return @{ Source = 'netstat'; Items = @(ConvertFrom-ConnNetstat $lines) }
    }
    throw 'Reading connections needs Windows (Get-NetTCPConnection or netstat).'
}

function Test-ConnLoopback {
    param([string]$Address)
    return ($Address -like '127.*' -or $Address -eq '::1' -or $Address -like '::ffff:127.*')
}

function Test-ConnUnspecified {
    param([string]$Address)
    return (-not $Address -or $Address -eq '0.0.0.0' -or $Address -eq '::')
}

function Get-ConnProcessNames {
    # PID -> program name, read once per refresh.
    $names = @{}
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        try { $names[[int]$p.Id] = $p.ProcessName } catch { }
    }
    $names[0] = 'Idle'
    if (-not $names.ContainsKey(4)) { $names[4] = 'System' }
    return $names
}

function Get-ConnSnapshot {
    # The connections to show: no loopback, no listening sockets, filtered on
    # state and program. Returns a hashtable key -> connection.
    param([string]$State, [string]$Program)

    $raw = Get-ConnRaw
    $names = Get-ConnProcessNames
    $result = @{}
    foreach ($c in $raw.Items) {
        if ($c.State -eq 'Listen' -or $c.State -eq 'Bound') { continue }
        if (Test-ConnUnspecified $c.RemoteAddress) { continue }
        if (Test-ConnLoopback $c.RemoteAddress) { continue }
        if ($State -ne 'all' -and $c.State -ne 'Established') { continue }
        $name = ''
        if ($names.ContainsKey($c.Pid)) { $name = $names[$c.Pid] } else { $name = "pid $($c.Pid)" }
        if ($Program -and $Program -ne 'all') {
            if ($Program -match '^\d+$') {
                if ($c.Pid -ne [int]$Program) { continue }
            } elseif ($name -notlike "*$Program*") { continue }
        }
        $remote = $c.RemoteAddress -replace '^::ffff:', ''
        $key = '{0}|{1}|{2}|{3}' -f $c.Pid, $remote, $c.RemotePort, $c.LocalPort
        $result[$key] = @{
            Key = $key; Program = $name; Pid = $c.Pid
            LocalAddress = ($c.LocalAddress -replace '^::ffff:', ''); LocalPort = $c.LocalPort
            RemoteAddress = $remote; RemotePort = $c.RemotePort; State = $c.State
        }
    }
    return @{ Source = $raw.Source; Items = $result }
}

# ----------------------------------------------------------------------------
# Names and owners
# ----------------------------------------------------------------------------

function Test-ConnPrivate {
    # Addresses that never leave your own network (or your provider's).
    param([string]$Address)
    $ip = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$ip)) { return '' }
    if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
        $text = $ip.ToString().ToLowerInvariant()
        if ($text.StartsWith('fe80')) { return 'local network' }
        if ($text.StartsWith('fc') -or $text.StartsWith('fd')) { return 'local network' }
        return ''
    }
    $b = $ip.GetAddressBytes()
    if ($b[0] -eq 10) { return 'local network' }
    if ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) { return 'local network' }
    if ($b[0] -eq 192 -and $b[1] -eq 168) { return 'local network' }
    if ($b[0] -eq 169 -and $b[1] -eq 254) { return 'local network' }
    if ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) { return 'provider network' }
    return ''
}

function Get-ConnOwner {
    # Owner from a server name: a known company, otherwise the domain itself
    # (the last two parts of the name). '' when there is no name.
    param([string]$Name)
    if (-not $Name) { return '' }
    $n = $Name.ToLowerInvariant().TrimEnd('.')
    foreach ($owner in $script:Owners.Keys) {
        foreach ($suffix in $script:Owners[$owner]) {
            if ($n -eq $suffix -or $n.EndsWith('.' + $suffix)) { return $owner }
        }
    }
    $parts = $n.Split('.')
    if ($parts.Count -ge 2) {
        $domain = $parts[$parts.Count - 2] + '.' + $parts[$parts.Count - 1]
        # co.uk, com.au, ...: take one part more
        if ($parts.Count -ge 3 -and $parts[$parts.Count - 2] -in @('co', 'com', 'org', 'net', 'ac', 'gov')) {
            $domain = $parts[$parts.Count - 3] + '.' + $domain
        }
        return $domain
    }
    return $n
}

function New-ConnResolver {
    return @{
        Names     = @{}    # address -> name ('' = no name)
        Pending   = @{}    # address -> lookup task
        CacheTime = [datetime]::MinValue
        DnsCache  = @{}    # address -> name your programs looked up
    }
}

function Update-ConnDnsCache {
    # Windows remembers which name led to which address: the best name there
    # is, because it is the one the program asked for. Read every 10 s.
    param($Resolver)
    if (((Get-Date) - $Resolver.CacheTime).TotalSeconds -lt 10) { return }
    $Resolver.CacheTime = Get-Date
    if (-not (Get-Command -Name Get-DnsClientCache -ErrorAction SilentlyContinue)) { return }
    try {
        foreach ($e in @(Get-DnsClientCache -ErrorAction SilentlyContinue)) {
            # Type 1 = A, 28 = AAAA. Data is the address, Entry the name asked for.
            if (($e.Type -eq 1 -or $e.Type -eq 28) -and $e.Data -and $e.Entry) {
                $Resolver.DnsCache[[string]$e.Data] = [string]$e.Entry
            }
        }
    } catch { }
}

function Update-ConnNames {
    # Fills in the names of the given addresses as far as known now. Starts
    # reverse lookups in the background; their answers arrive later.
    param($Resolver, [string[]]$Addresses, [bool]$Resolve)

    if ($Resolve) { Update-ConnDnsCache $Resolver }

    # Collect finished lookups.
    foreach ($address in @($Resolver.Pending.Keys)) {
        $task = $Resolver.Pending[$address]
        if (-not $task.IsCompleted) { continue }
        $name = ''
        if ($task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
            try { $name = [string]$task.Result.HostName } catch { }
            if ($name -eq $address) { $name = '' }
        }
        if (-not $Resolver.Names[$address]) { $Resolver.Names[$address] = $name }
        $Resolver.Pending.Remove($address)
    }

    $started = 0
    foreach ($address in $Addresses) {
        if ($Resolver.Names.ContainsKey($address) -and $Resolver.Names[$address]) { continue }
        if ($script:KnownAddresses.ContainsKey($address)) { $Resolver.Names[$address] = $script:KnownAddresses[$address][0]; continue }
        if ($Resolver.DnsCache.ContainsKey($address)) { $Resolver.Names[$address] = $Resolver.DnsCache[$address]; continue }
        if ($Resolver.Names.ContainsKey($address)) { continue }   # looked up before, no name
        if (-not $Resolve -or $Resolver.Pending.ContainsKey($address) -or $started -ge $script:MaxLookups) { continue }
        if (Test-ConnPrivate $address) { $Resolver.Names[$address] = ''; continue }
        try {
            $Resolver.Pending[$address] = [System.Net.Dns]::GetHostEntryAsync($address)
            $started++
        } catch {
            $Resolver.Names[$address] = ''
        }
    }
}

function Get-ConnLabel {
    # @(name, owner) for an address, from what the resolver knows now.
    param($Resolver, [string]$Address)
    $name = ''
    if ($Resolver.Names.ContainsKey($Address)) { $name = $Resolver.Names[$Address] }
    $owner = ''
    if ($script:KnownAddresses.ContainsKey($Address)) { $owner = $script:KnownAddresses[$Address][1] }
    if (-not $owner) { $owner = Test-ConnPrivate $Address }
    if (-not $owner) { $owner = Get-ConnOwner $name }
    return @($name, $owner)
}

# ----------------------------------------------------------------------------
# Tracking
# ----------------------------------------------------------------------------

function Update-ConnTracker {
    # Merges a snapshot into the tracker: new connections get a record,
    # missing ones are marked closed. Returns the counts of new and closed.
    param($Tracker, $Snapshot, [int]$Round, [datetime]$Now, [bool]$First)

    $new = 0; $closed = 0
    foreach ($key in $Snapshot.Keys) {
        $c = $Snapshot[$key]
        if ($Tracker.ContainsKey($key) -and -not $Tracker[$key].Gone) {
            $t = $Tracker[$key]
            $t.LastSeen = $Now; $t.LastRound = $Round; $t.State = $c.State
            continue
        }
        $fresh = -1000
        if (-not $First) { $fresh = $Round; $new++ }
        $Tracker[$key] = @{
            Key = $key; Program = $c.Program; Pid = $c.Pid
            LocalAddress = $c.LocalAddress; LocalPort = $c.LocalPort
            RemoteAddress = $c.RemoteAddress; RemotePort = $c.RemotePort; State = $c.State
            FirstSeen = $Now; LastSeen = $Now; FirstRound = $fresh; LastRound = $Round
            Gone = $false; GoneRound = 0; AtStart = $First
            Name = ''; Owner = ''
        }
    }
    foreach ($t in @($Tracker.Values)) {
        if ($t.Gone -or $t.LastRound -eq $Round) { continue }
        $t.Gone = $true; $t.GoneRound = $Round; $closed++
    }
    return @{ New = $new; Closed = $closed }
}

# ----------------------------------------------------------------------------
# Formatting and drawing
# ----------------------------------------------------------------------------

function ConvertTo-ConnSeconds {
    # '0' = no limit, '90' = 90 s, '30s', '10m', '2h'. Invalid -> throws.
    param([string]$Text)
    $Text = "$Text".Trim().ToLowerInvariant()
    if (-not $Text) { return 0 }
    if ($Text -match '^(\d+)\s*(s|sec|m|min|h|u)?$') {
        $n = [int]$Matches[1]
        switch ($Matches[2]) {
            { $_ -in @('m', 'min') } { return $n * 60 }
            { $_ -in @('h', 'u') }   { return $n * 3600 }
            default                  { return $n }
        }
    }
    throw "Duration '$Text' is not valid. Use for example 0, 90, 30s, 10m or 2h."
}

function Format-ConnDuration {
    param([double]$Seconds)
    $s = [int][math]::Round($Seconds)
    if ($s -lt 60) { return "$s s" }
    if ($s -lt 3600) { return ("{0} min {1} s" -f [int][math]::Floor($s / 60), ($s % 60)) }
    return ("{0} h {1} min" -f [int][math]::Floor($s / 3600), [int][math]::Floor(($s % 3600) / 60))
}

function Format-ConnAge {
    # Short age for the table: 12 s, 3 min, 2 h.
    param([double]$Seconds)
    $s = [int][math]::Round($Seconds)
    if ($s -lt 60) { return "$s s" }
    if ($s -lt 3600) { return ("{0} min" -f [int][math]::Floor($s / 60)) }
    return ("{0} h" -f [int][math]::Floor($s / 3600))
}

function Format-ConnFit {
    # Fits text in a column of $Width, always with one space after it.
    # Text that is too long is cut, with ~ as the last character.
    param([string]$Text, [int]$Width)
    if ($Width -le 1) { return ' ' * [math]::Max(0, $Width) }
    $room = $Width - 1
    if ($Text.Length -gt $room) { $Text = $Text.Substring(0, $room - 1) + '~' }
    return $Text.PadRight($Width)
}

function Format-ConnPort {
    param([int]$Port)
    if ($script:Services.ContainsKey($Port)) { return ("{0} {1}" -f $Port, $script:Services[$Port]) }
    return [string]$Port
}

function Get-ConnWindow {
    $width = 100; $height = 30
    try { $width = [Console]::WindowWidth; $height = [Console]::WindowHeight } catch { }
    if ($width -lt 60) { $width = 60 }
    if ($height -lt 15) { $height = 15 }
    return @{ Width = $width; Height = $height }
}

function Write-ConnLine {
    # Writes one screen line from segments @(text, color) and clears the rest.
    param([object[]]$Segments, [int]$Width)
    $used = 0
    foreach ($seg in $Segments) {
        $text = [string]$seg[0]
        $room = $Width - 1 - $used
        if ($room -le 0) { break }
        if ($text.Length -gt $room) { $text = $text.Substring(0, $room) }
        if ($text.Length -gt 0) { Write-Host $text -ForegroundColor $seg[1] -NoNewline }
        $used += $text.Length
    }
    Write-Host (' ' * [math]::Max(0, $Width - 1 - $used))
}

function Get-ConnColumns {
    # Column widths for a screen width. The name column takes what is left.
    param([int]$Width)
    $c = @{ Mark = 2; Program = 17; Pid = 7; Remote = 19; Count = 4; Port = 13; Owner = 15; Age = 7; Narrow = $false }
    if ($Width -lt 100) {
        # Narrow window: no PID column and only the port number, so the name fits.
        $c = @{ Mark = 2; Program = 13; Pid = 0; Remote = 17; Count = 4; Port = 6; Owner = 13; Age = 7; Narrow = $true }
    }
    $fixed = 2 + $c.Mark + $c.Program + $c.Pid + $c.Remote + $c.Count + $c.Port + $c.Owner + $c.Age
    $c.Name = [math]::Max(8, $Width - 1 - $fixed)
    return $c
}

function Get-ConnVisible {
    # The rows to show this refresh: open connections and the ones that
    # closed a moment ago, sorted by program and server.
    param($Tracker, [int]$Round)
    $rows = @($Tracker.Values | Where-Object { -not $_.Gone -or ($Round - $_.GoneRound) -lt $script:FadeRounds })
    return @($rows | Sort-Object -Property @{ Expression = { $_.Program } }, @{ Expression = { $_.Owner } }, @{ Expression = { $_.RemoteAddress } }, @{ Expression = { $_.RemotePort } })
}

function Get-ConnOwnerCounts {
    # Connections per owner, busiest first: objects with Owner and Count.
    param($Items)
    $counts = @{}
    foreach ($t in $Items) {
        $owner = $t.Owner
        if (-not $owner) { $owner = 'unknown' }
        if ($counts.ContainsKey($owner)) { $counts[$owner]++ } else { $counts[$owner] = 1 }
    }
    $list = foreach ($k in $counts.Keys) { [pscustomobject]@{ Owner = $k; Count = $counts[$k] } }
    return @($list | Sort-Object -Property @{ Expression = { $_.Count }; Descending = $true }, Owner)
}

function Get-ConnListRows {
    # Merges connections from the same program to the same server and port
    # into one row (browsers open several at once). Returns row objects.
    param($Items, [int]$Round)
    $groups = [ordered]@{}
    foreach ($t in $Items) {
        $key = '{0}|{1}|{2}' -f $t.Pid, $t.RemoteAddress, $t.RemotePort
        if (-not $groups.Contains($key)) { $groups[$key] = New-Object System.Collections.Generic.List[object] }
        $groups[$key].Add($t)
    }
    foreach ($key in $groups.Keys) {
        $list = $groups[$key]
        $open = @($list | Where-Object { -not $_.Gone })
        $first = $list[0]
        $status = 'open'
        $count = $open.Count
        $oldest = $null
        if ($open.Count -eq 0) {
            $status = 'closed'; $count = $list.Count
        } else {
            $oldest = @($open | Sort-Object -Property @{ Expression = { $_.FirstSeen } })[0]
            if (@($open | Where-Object { ($Round - $_.FirstRound) -lt $script:FreshRounds }).Count -eq $open.Count) { $status = 'new' }
        }
        $name = ''; $owner = ''
        foreach ($t in $list) { if (-not $name -and $t.Name) { $name = $t.Name }; if (-not $owner -and $t.Owner) { $owner = $t.Owner } }
        [pscustomobject]@{
            Program = $first.Program; Pid = $first.Pid
            RemoteAddress = $first.RemoteAddress; RemotePort = $first.RemotePort
            Name = $name; Owner = $owner; Count = $count; Status = $status
            FirstSeen = $(if ($oldest) { $oldest.FirstSeen } else { $first.FirstSeen })
            AtStart = $(if ($oldest) { $oldest.AtStart } else { $false })
        }
    }
}

function Get-ConnProgramRows {
    # One row per program: open, new and closed connections, servers, owners.
    param($Items, [int]$Round)
    $groups = [ordered]@{}
    foreach ($t in $Items) {
        if (-not $groups.Contains($t.Program)) { $groups[$t.Program] = New-Object System.Collections.Generic.List[object] }
        $groups[$t.Program].Add($t)
    }
    $rows = foreach ($program in $groups.Keys) {
        $list = $groups[$program]
        $open = @($list | Where-Object { -not $_.Gone })
        $fresh = @($open | Where-Object { ($Round - $_.FirstRound) -lt $script:FreshRounds })
        $gone = @($list | Where-Object { $_.Gone })
        $pids = @($list | ForEach-Object { $_.Pid } | Sort-Object -Unique)
        $pidText = [string]$pids[0]
        if ($pids.Count -gt 1) { $pidText = "{0} +{1}" -f $pids[0], ($pids.Count - 1) }
        $owners = @(Get-ConnOwnerCounts $open | Select-Object -First 4 | ForEach-Object { "{0} {1}" -f $_.Owner, $_.Count })
        [pscustomobject]@{
            Program = $program; Pids = $pidText
            Open = $open.Count; New = $fresh.Count; Closed = $gone.Count
            Servers = @($open | ForEach-Object { $_.RemoteAddress } | Sort-Object -Unique).Count
            Owners = ($owners -join ', ')
        }
    }
    return @($rows | Sort-Object -Property @{ Expression = { $_.Open }; Descending = $true }, Program)
}

function Write-ConnListRow {
    param($Row, $Col, [bool]$SameProgram, [int]$Width)
    $mark = '  '; $color = $script:Theme.Text
    $age = Format-ConnAge ((Get-Date) - $Row.FirstSeen).TotalSeconds
    if ($Row.AtStart) { $age = '>' + $age }
    if ($Row.Status -eq 'closed') { $mark = '- '; $color = $script:Theme.Gone; $age = 'closed' }
    elseif ($Row.Status -eq 'new') { $mark = '+ '; $color = $script:Theme.New; $age = 'new' }
    $program = $Row.Program
    $pidText = [string]$Row.Pid
    if ($SameProgram) { $program = ''; $pidText = '' }   # group under one program name
    $portText = Format-ConnPort $Row.RemotePort
    if ($Col.Narrow) { $portText = [string]$Row.RemotePort }
    $server = $Row.RemoteAddress
    $countText = ''
    if ($Row.Count -gt 1) { $countText = "x{0}" -f $Row.Count }
    $nameText = $Row.Name
    if (-not $nameText) { $nameText = '-' }
    $nameColor = $color
    if (-not $Row.Name -and $Row.Status -ne 'closed') { $nameColor = $script:Theme.Dim }
    $ownerColor = $script:Theme.Muted
    if ($Row.Status -eq 'closed') { $ownerColor = $color } elseif ($Row.Owner -eq 'local network') { $ownerColor = $script:Theme.Dim }
    $segments = @(
        , @(('  ' + $mark), $color)
        , @((Format-ConnFit $program $Col.Program), $color)
        , @((Format-ConnFit $pidText $Col.Pid), $script:Theme.Dim)
        , @((Format-ConnFit $server $Col.Remote), $color)
        , @((Format-ConnFit $countText $Col.Count), $script:Theme.Key)
        , @((Format-ConnFit $portText $Col.Port), $script:Theme.Muted)
        , @((Format-ConnFit $nameText $Col.Name), $nameColor)
        , @((Format-ConnFit $Row.Owner $Col.Owner), $ownerColor)
        , @((Format-ConnFit $age $Col.Age), $script:Theme.Dim)
    )
    Write-ConnLine $segments $Width
}

function Write-ConnProgramRow {
    param($Row, [int]$Width)
    $color = $script:Theme.Text; $mark = '  '
    if ($Row.New -gt 0) { $mark = '+ '; $color = $script:Theme.New }
    elseif ($Row.Open -eq 0) { $mark = '- '; $color = $script:Theme.Gone }
    $newText = ''; if ($Row.New -gt 0) { $newText = "+{0}" -f $Row.New }
    $goneText = ''; if ($Row.Closed -gt 0) { $goneText = "-{0}" -f $Row.Closed }
    $segments = @(
        , @(('  ' + $mark), $color)
        , @((Format-ConnFit $Row.Program 20), $color)
        , @((Format-ConnFit $Row.Pids 11), $script:Theme.Dim)
        , @((Format-ConnFit ([string]$Row.Open) 6), $color)
        , @((Format-ConnFit $newText 5), $script:Theme.New)
        , @((Format-ConnFit $goneText 5), $script:Theme.Gone)
        , @((Format-ConnFit ([string]$Row.Servers) 9), $script:Theme.Muted)
        , @($Row.Owners, $script:Theme.Ok)
    )
    Write-ConnLine $segments $Width
}

function Write-ConnScreen {
    # Draws the whole live block of exactly $Lines lines. The view is 'auto'
    # (list when it fits, otherwise per program), 'list' or 'programs'.
    # Returns @{ View; Total; Room; Offset } so the caller can scroll.
    param($State, $Tracker, [int]$Round, [int]$Width, [int]$Lines, [string]$Limit, [string]$View = 'auto', [int]$Offset = 0)

    $s = $script:Sym
    $col = Get-ConnColumns $Width
    $all = @(Get-ConnVisible $Tracker $Round)
    $open = @($all | Where-Object { -not $_.Gone })
    $programs = @($open | ForEach-Object { $_.Program } | Sort-Object -Unique)
    $used = 0

    # Room for rows: header (3) and footer (blank, owners, keys) = 6 lines.
    $room = [math]::Max(1, $Lines - 6)
    $listRows = @(Get-ConnListRows $all $Round)
    $effective = $View
    if ($View -eq 'auto') {
        $effective = 'list'
        if ($listRows.Count -gt $room) { $effective = 'programs' }
    }
    $rows = $listRows
    if ($effective -eq 'programs') { $rows = @(Get-ConnProgramRows $all $Round) }
    $maxOffset = [math]::Max(0, $rows.Count - $room)
    if ($Offset -gt $maxOffset) { $Offset = $maxOffset }
    if ($Offset -lt 0) { $Offset = 0 }

    $running = Format-ConnDuration ((Get-Date) - $State.Started).TotalSeconds
    $word = 'programs'
    if ($programs.Count -eq 1) { $word = 'program' }
    $head = @(@('  Connections', $script:Theme.Key), @(("   {0} open, {1} {2}" -f $open.Count, $programs.Count, $word), $script:Theme.Text))
    if ($State.Filter) { $head += , @(("   filter: {0}" -f $State.Filter), $script:Theme.Warn) }
    $viewText = 'per connection'
    if ($effective -eq 'programs') { $viewText = 'per program' }
    $head += , @(("   view: {0}" -f $viewText), $script:Theme.Muted)
    $head += , @(("   running {0}" -f $running), $script:Theme.Muted)
    if ($Limit) { $head += , @(("  of {0}" -f $Limit), $script:Theme.Muted) }
    Write-ConnLine $head $Width; $used++
    Write-ConnLine @(, @(("  {0}" -f ($s.H * 11)), $script:Theme.Title)) $Width; $used++

    if ($effective -eq 'programs') {
        $header = '    ' + (Format-ConnFit 'Program' 20) + (Format-ConnFit 'PID' 11) + (Format-ConnFit 'Open' 6) + (Format-ConnFit 'New' 5) + (Format-ConnFit 'Gone' 5) + (Format-ConnFit 'Servers' 9) + 'Owners'
    } else {
        $header = '  ' + (' ' * $col.Mark) + (Format-ConnFit 'Program' $col.Program) + (Format-ConnFit 'PID' $col.Pid) + (Format-ConnFit 'Server' $col.Remote) + (Format-ConnFit '' $col.Count) + (Format-ConnFit 'Port' $col.Port) + (Format-ConnFit 'Name' $col.Name) + (Format-ConnFit 'Owner' $col.Owner) + (Format-ConnFit 'Open' $col.Age)
    }
    Write-ConnLine @(, @($header, $script:Theme.Muted)) $Width; $used++

    $previous = ''
    if ($Offset -gt 0) { $previous = $rows[$Offset - 1].Program }
    $end = [math]::Min($rows.Count, $Offset + $room)
    for ($i = $Offset; $i -lt $end; $i++) {
        $r = $rows[$i]
        if ($effective -eq 'programs') {
            Write-ConnProgramRow $r $Width
        } else {
            Write-ConnListRow $r $col ($r.Program -eq $previous -and $r.Status -ne 'closed' -and $i -ne $Offset) $Width
            $previous = $r.Program
        }
        $used++
    }
    if ($rows.Count -eq 0) { Write-ConnLine @(, @('    no open connections (yet)', $script:Theme.Dim)) $Width; $used++ }
    while ($used -lt $Lines - 3) { Write-ConnLine @() $Width; $used++ }

    Write-ConnLine @() $Width; $used++
    # Owners as small bars, busiest first, as many as fit on one line.
    $segments = @(, @('  Owners  ', $script:Theme.Title))
    $length = 10
    foreach ($pair in @(Get-ConnOwnerCounts $open)) {
        $bar = $s.Full * [math]::Min(8, [math]::Max(1, $pair.Count))
        $part = "{0} {1} {2}   " -f $pair.Owner, $bar, $pair.Count
        if ($length + $part.Length -gt $Width - 2) { break }
        $segments += , @(("{0} " -f $pair.Owner), $script:Theme.Text)
        $segments += , @($bar, $script:Theme.Ok)
        $segments += , @((" {0}   " -f $pair.Count), $script:Theme.Muted)
        $length += $part.Length
    }
    Write-ConnLine $segments $Width; $used++

    # Keys and position. Scroll keys only when there is something to scroll.
    $keysLine = @(@('  ', $script:Theme.Dim), @('+ new', $script:Theme.New), @('  ', $script:Theme.Dim), @('- closed', $script:Theme.Gone), @('  > open at start', $script:Theme.Dim))
    if ($rows.Count -gt $room) {
        $keysLine += , @(("   rows {0}-{1} of {2}" -f ($Offset + 1), $end, $rows.Count), $script:Theme.Warn)
        $keysLine += , @(("   {0}{1} PgUp PgDn scroll" -f $s.ArrowUp, $s.ArrowDown), $script:Theme.Dim)
    }
    $other = 'per program'
    if ($effective -eq 'programs') { $other = 'per connection' }
    $keysLine += , @(("   v = {0}   q = stop" -f $other), $script:Theme.Dim)
    Write-ConnLine $keysLine $Width; $used++

    return @{ View = $effective; Total = $rows.Count; Room = $room; Offset = $Offset }
}

# ----------------------------------------------------------------------------
# Summary
# ----------------------------------------------------------------------------

function Get-ConnProgramStats {
    # Per program: connections seen, distinct servers, owners (busiest first).
    param($Tracker)
    $groups = @{}
    foreach ($t in $Tracker.Values) {
        if (-not $groups.ContainsKey($t.Program)) { $groups[$t.Program] = New-Object System.Collections.Generic.List[object] }
        $groups[$t.Program].Add($t)
    }
    $rows = foreach ($program in $groups.Keys) {
        $items = $groups[$program]
        $servers = @($items | ForEach-Object { $_.RemoteAddress } | Sort-Object -Unique)
        $owners = @(Get-ConnOwnerCounts $items | ForEach-Object { $_.Owner })
        $pids = @($items | ForEach-Object { $_.Pid } | Sort-Object -Unique)
        [pscustomobject]@{
            Program     = $program
            Pids        = ($pids -join ' ')
            Connections = $items.Count
            Servers     = $servers.Count
            Owners      = ($owners -join ', ')
        }
    }
    return @($rows | Sort-Object -Property @{ Expression = { $_.Connections }; Descending = $true }, Program)
}

function Write-ConnSummary {
    param($State, $Tracker, [int]$Width)

    $s = $script:Sym
    $total = ((Get-Date) - $State.Started).TotalSeconds
    $all = @($Tracker.Values)
    $servers = @($all | ForEach-Object { $_.RemoteAddress } | Sort-Object -Unique)
    $stats = @(Get-ConnProgramStats $Tracker)
    Write-Host ''
    Write-Host ("  Summary   {0}: {1} connections from {2} programs to {3} servers" -f (Format-ConnDuration $total), $all.Count, $stats.Count, $servers.Count) -ForegroundColor $script:Theme.Title
    Write-Host ("  {0}" -f ($s.H * 7)) -ForegroundColor $script:Theme.Title
    if ($all.Count -eq 0) {
        Write-Host '   No connections seen.' -ForegroundColor $script:Theme.Muted
        return
    }
    $ownerWidth = [math]::Max(20, $Width - 43)
    Write-Host ("   {0,-20}{1,7}{2,9}   {3}" -f 'Program', 'Conns', 'Servers', 'Owners') -ForegroundColor $script:Theme.Muted
    foreach ($r in $stats) {
        Write-Host ("   {0}" -f (Format-ConnFit $r.Program 20)) -ForegroundColor $script:Theme.Text -NoNewline
        Write-Host ("{0,7}{1,9}   " -f $r.Connections, $r.Servers) -ForegroundColor $script:Theme.Muted -NoNewline
        Write-Host (Format-ConnFit $r.Owners $ownerWidth).TrimEnd() -ForegroundColor $script:Theme.Ok
    }

    # Who your computer talked to: a bar per owner, scaled to the busiest.
    $owners = @(Get-ConnOwnerCounts $all)
    if ($owners.Count -eq 0) { return }
    Write-Host ''
    Write-Host '  Who your computer talked to' -ForegroundColor $script:Theme.Title
    $max = $owners[0].Count
    $barWidth = [math]::Max(10, [math]::Min(40, $Width - 30))
    foreach ($pair in @($owners | Select-Object -First 12)) {
        $len = [math]::Max(1, [int][math]::Round($pair.Count / $max * $barWidth))
        Write-Host ("   {0}" -f (Format-ConnFit $pair.Owner 16)) -ForegroundColor $script:Theme.Text -NoNewline
        Write-Host ($s.Full * $len) -ForegroundColor $script:Theme.Ok -NoNewline
        Write-Host (" {0}" -f $pair.Count) -ForegroundColor $script:Theme.Muted
    }
    if ($owners.Count -gt 12) { Write-Host ("   ... and {0} more owners (see the CSV)" -f ($owners.Count - 12)) -ForegroundColor $script:Theme.Dim }
}

# ----------------------------------------------------------------------------
# Export
# ----------------------------------------------------------------------------

function Get-ConnExportPath {
    $docs = ''
    try { $docs = [Environment]::GetFolderPath('MyDocuments') } catch { }
    if (-not $docs) { $docs = $HOME }
    return (Join-Path (Join-Path $docs 'NetRing') ("conns-{0:yyyyMMdd-HHmmss}.csv" -f (Get-Date)))
}

function Read-ConnExportPath {
    # ask: question with default yes (only with a keyboard), off: nothing, else the path.
    param([string]$Export, [bool]$Keys)
    $path = ''
    if ($Export -eq 'ask') {
        if ($Keys) {
            Write-Host ''
            Write-Host '  Save the results to CSV? ' -ForegroundColor $script:Theme.Text -NoNewline
            Write-Host '(y/n) ' -ForegroundColor $script:Theme.Dim -NoNewline
            Write-Host '[y]' -ForegroundColor $script:Theme.Key -NoNewline
            Write-Host ': ' -ForegroundColor $script:Theme.Text -NoNewline
            $answer = Read-Host
            $no = ($null -eq $answer) -or ($answer.Trim().ToLowerInvariant() -in @('n', 'no', 'nee'))
            if (-not $no) {
                $default = Get-ConnExportPath
                Write-Host '  File ' -ForegroundColor $script:Theme.Text -NoNewline
                Write-Host ("[{0}]" -f $default) -ForegroundColor $script:Theme.Key -NoNewline
                Write-Host ': ' -ForegroundColor $script:Theme.Text -NoNewline
                $typed = Read-Host
                if ($null -ne $typed -and $typed.Trim()) { $path = $typed.Trim().Trim('"') } else { $path = $default }
            }
        }
    } elseif ($Export -and $Export -ne 'off') {
        $path = $Export.Trim('"')
    }
    return $path
}

function Export-ConnResults {
    # Summary: one row per program. Log: one row per connection seen.
    # Returns the log path.
    param($State, $Tracker, [string]$Path)

    $folder = Split-Path -Parent $Path
    if ($folder -and -not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    $encoding = 'UTF8'
    if ($PSVersionTable.PSVersion.Major -ge 6) { $encoding = 'utf8BOM' }   # BOM: Excel reads it correctly
    $now = Get-Date

    $summary = foreach ($r in (Get-ConnProgramStats $Tracker)) {
        [pscustomobject]@{
            Start       = "{0:yyyy-MM-dd HH:mm:ss}" -f $State.Started
            End         = "{0:yyyy-MM-dd HH:mm:ss}" -f $now
            Program     = $r.Program
            PIDs        = $r.Pids
            Connections = $r.Connections
            Servers     = $r.Servers
            Owners      = $r.Owners
        }
    }
    @($summary) | Export-Csv -LiteralPath $Path -NoTypeInformation -UseCulture -Encoding $encoding

    $items = @($Tracker.Values | Sort-Object -Property @{ Expression = { $_.FirstSeen } }, @{ Expression = { $_.Program } })
    $log = foreach ($t in $items) {
        $closed = ''
        if ($t.Gone) { $closed = "{0:yyyy-MM-dd HH:mm:ss}" -f $t.LastSeen }
        $service = ''
        if ($script:Services.ContainsKey($t.RemotePort)) { $service = $script:Services[$t.RemotePort] }
        [pscustomobject]@{
            FirstSeen     = "{0:yyyy-MM-dd HH:mm:ss}" -f $t.FirstSeen
            OpenAtStart   = $(if ($t.AtStart) { 'yes' } else { 'no' })
            LastSeen      = "{0:yyyy-MM-dd HH:mm:ss}" -f $t.LastSeen
            Closed        = $closed
            Program       = $t.Program
            PID           = $t.Pid
            LocalAddress  = $t.LocalAddress
            LocalPort     = $t.LocalPort
            RemoteAddress = $t.RemoteAddress
            RemotePort    = $t.RemotePort
            Service       = $service
            Name          = $t.Name
            Owner         = $t.Owner
            State         = $t.State
        }
    }
    $logPath = ($Path -replace '\.csv$', '') + '-log.csv'
    @($log) | Export-Csv -LiteralPath $logPath -NoTypeInformation -UseCulture -Encoding $encoding
    return $logPath
}

# ----------------------------------------------------------------------------
# Keyboard
# ----------------------------------------------------------------------------

function Read-ConnKeys {
    # Keys pressed since the last call, as actions: stop, up, down, pgup,
    # pgdn, home, end, view. Never blocks.
    $actions = @()
    try {
        while ([Console]::KeyAvailable) {
            $key = [Console]::ReadKey($true)
            switch ($key.Key) {
                ([ConsoleKey]::Q)         { $actions += 'stop' }
                ([ConsoleKey]::C)         { if ($key.Modifiers -band [ConsoleModifiers]::Control) { $actions += 'stop' } }
                ([ConsoleKey]::UpArrow)   { $actions += 'up' }
                ([ConsoleKey]::DownArrow) { $actions += 'down' }
                ([ConsoleKey]::PageUp)    { $actions += 'pgup' }
                ([ConsoleKey]::PageDown)  { $actions += 'pgdn' }
                ([ConsoleKey]::Home)      { $actions += 'home' }
                ([ConsoleKey]::End)       { $actions += 'end' }
                ([ConsoleKey]::V)         { $actions += 'view' }
            }
        }
    } catch { }
    return $actions
}

# ----------------------------------------------------------------------------
# Exported tool
# ----------------------------------------------------------------------------

function Invoke-NRConnections {
    <#
    .SYNOPSIS
        Live list of the TCP connections per program, with server names and owners.
    .EXAMPLE
        Invoke-NRConnections -Program chrome -Duration 5m
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Program = 'all',

        [Parameter(Position = 1)]
        [ValidateRange(1000, 30000)]
        [int]$Interval = 2000,

        [Parameter(Position = 2)]
        [string]$Duration = '0',

        [Parameter(Position = 3)]
        [ValidateSet('established', 'all')]
        [string]$State = 'established',

        [Parameter(Position = 4)]
        [ValidateSet('on', 'off')]
        [string]$Resolve = 'on',

        [Parameter(Position = 5)]
        [string]$Export = 'ask'
    )

    $limit = ConvertTo-ConnSeconds $Duration
    $Program = "$Program".Trim().Trim('"')
    $filter = ''
    if ($Program -and $Program -ne 'all') { $filter = $Program }
    $doResolve = ($Resolve -eq 'on')
    $limitText = ''
    if ($limit -gt 0) { $limitText = Format-ConnDuration $limit }

    # Read once first: fails early (and clearly) when connections cannot be read.
    $snapshot = Get-ConnSnapshot -State $State -Program $Program

    $live = $true
    try {
        if ([Console]::IsOutputRedirected) { $live = $false }
        [void][Console]::CursorTop
    } catch { $live = $false }
    $keys = $true
    try { [void][Console]::KeyAvailable } catch { $keys = $false }
    if (-not $keys -and $limit -eq 0) {
        $limit = 60
        $limitText = '1 min (no keyboard to stop with q)'
    }

    $st = @{ Started = Get-Date; Filter = $filter; Source = $snapshot.Source }
    $tracker = @{}
    $resolver = New-ConnResolver
    $round = 0
    $oldCtrlC = $false
    $oldCursor = $true
    $top = 0
    $window = Get-ConnWindow
    # The block keeps one height for the whole run, so redrawing stays in place.
    $blockLines = [math]::Max(12, $window.Height - 4)
    $view = 'auto'
    $offset = 0
    $shownRound = 0
    $info = @{ View = 'list'; Total = 0; Room = 10; Offset = 0 }

    Write-Host ''
    if (-not $live) {
        $text = '  Connections'
        if ($filter) { $text += " (filter: $filter)" }
        Write-Host $text -ForegroundColor $script:Theme.Key
    }

    try {
        if ($keys) {
            try { $oldCtrlC = [Console]::TreatControlCAsInput; [Console]::TreatControlCAsInput = $true } catch { }
        }
        if ($live) {
            try { $oldCursor = [Console]::CursorVisible; [Console]::CursorVisible = $false } catch { }
            for ($i = 0; $i -lt $blockLines; $i++) { Write-Host '' }
            $top = [math]::Max(0, [Console]::CursorTop - $blockLines)
        }

        # Draws the block. A changed window size starts again at the top of a
        # clean screen, so nothing is left behind or scrolls away.
        $draw = {
            try {
                $now = Get-ConnWindow
                if ($now.Width -ne $script:ConnWindow.Width -or $now.Height -ne $script:ConnWindow.Height) {
                    [Console]::Clear()
                    $script:ConnTop = 0
                    $script:ConnLines = [math]::Max(12, $now.Height - 1)
                    $script:ConnWindow = $now
                }
                [Console]::SetCursorPosition(0, $script:ConnTop)
                $script:ConnInfo = Write-ConnScreen -State $st -Tracker $tracker -Round $shownRound -Width $now.Width -Lines $script:ConnLines -Limit $limitText -View $view -Offset $offset
                Set-Variable -Name info -Value $script:ConnInfo -Scope 1
                Set-Variable -Name offset -Value $script:ConnInfo.Offset -Scope 1
                return $true
            } catch {
                return $false   # console went away (redirected, too small)
            }
        }
        $script:ConnWindow = $window
        $script:ConnTop = $top
        $script:ConnLines = $blockLines

        $stop = $false
        while (-not $stop) {
            $roundStart = Get-Date
            if ($round -gt 0) { $snapshot = Get-ConnSnapshot -State $State -Program $Program }
            $counts = Update-ConnTracker -Tracker $tracker -Snapshot $snapshot.Items -Round $round -Now $roundStart -First ($round -eq 0)

            $addresses = @($tracker.Values | Where-Object { -not $_.Gone } | ForEach-Object { $_.RemoteAddress } | Sort-Object -Unique)
            Update-ConnNames -Resolver $resolver -Addresses $addresses -Resolve $doResolve
            foreach ($t in $tracker.Values) {
                $label = Get-ConnLabel $resolver $t.RemoteAddress
                if ($label[0]) { $t.Name = $label[0] }
                if ($label[1]) { $t.Owner = $label[1] }
            }

            $shownRound = $round
            if ($live) {
                $live = & $draw
            } else {
                foreach ($t in @($tracker.Values | Where-Object { ($round -gt 0) -and ((-not $_.Gone -and $_.FirstRound -eq $round) -or ($_.Gone -and $_.GoneRound -eq $round)) })) {
                    $mark = '+'; if ($t.Gone) { $mark = '-' }
                    Write-Host ("  {0:HH:mm:ss}  {1} {2} ({3}) {4}:{5} {6} {7}" -f $roundStart, $mark, $t.Program, $t.Pid, $t.RemoteAddress, $t.RemotePort, $t.Name, $t.Owner) -ForegroundColor $script:Theme.Muted
                }
                if ($round -eq 0) {
                    Write-Host ("  {0:HH:mm:ss}  {1} open connections" -f $roundStart, $snapshot.Items.Count) -ForegroundColor $script:Theme.Muted
                }
            }

            $round++
            if ($limit -gt 0 -and ((Get-Date) - $st.Started).TotalSeconds -ge $limit) { break }
            while (((Get-Date) - $roundStart).TotalMilliseconds -lt $Interval) {
                if ($keys) {
                    $actions = @(Read-ConnKeys)
                    if ($actions -contains 'stop') { $stop = $true; break }
                    if ($actions.Count -gt 0 -and $live) {
                        foreach ($a in $actions) {
                            switch ($a) {
                                'up'   { $offset-- }
                                'down' { $offset++ }
                                'pgup' { $offset -= [math]::Max(1, $info.Room - 1) }
                                'pgdn' { $offset += [math]::Max(1, $info.Room - 1) }
                                'home' { $offset = 0 }
                                'end'  { $offset = $info.Total }
                                'view' {
                                    if ($info.View -eq 'programs') { $view = 'list' } else { $view = 'programs' }
                                    $offset = 0
                                }
                            }
                        }
                        $live = & $draw   # react at once, without waiting for the next refresh
                    }
                }
                Start-Sleep -Milliseconds 50
            }
        }
    } finally {
        if ($keys) { try { [Console]::TreatControlCAsInput = $oldCtrlC } catch { } }
        if ($live) { try { [Console]::CursorVisible = $oldCursor } catch { } }
    }

    # Last chance for names that arrived after the final refresh.
    Start-Sleep -Milliseconds 300
    Update-ConnNames -Resolver $resolver -Addresses @() -Resolve $false
    foreach ($t in $tracker.Values) {
        $label = Get-ConnLabel $resolver $t.RemoteAddress
        if ($label[0]) { $t.Name = $label[0] }
        if ($label[1]) { $t.Owner = $label[1] }
    }

    Write-ConnSummary -State $st -Tracker $tracker -Width (Get-ConnWindow).Width

    if ($tracker.Count -eq 0) { Write-Host ''; return }
    $path = Read-ConnExportPath -Export ("$Export".Trim()) -Keys $keys
    if ($path) {
        if ($path -notmatch '\.csv$') { $path = "$path.csv" }
        try {
            $logPath = Export-ConnResults -State $st -Tracker $tracker -Path $path
            $full = $path
            try { $full = (Resolve-Path -LiteralPath $path).Path } catch { }
            $fullLog = $logPath
            try { $fullLog = (Resolve-Path -LiteralPath $logPath).Path } catch { }
            Write-Host ("  [*] Summary per program  {0}" -f $full) -ForegroundColor $script:Theme.Ok
            Write-Host ("  [*] Every connection ({0})  {1}" -f $tracker.Count, $fullLog) -ForegroundColor $script:Theme.Ok
        } catch {
            Write-Host ("  [x] Could not write the CSV: {0}" -f $_.Exception.Message) -ForegroundColor $script:Theme.Fire
        }
    }
    Write-Host ''
}

Export-ModuleMember -Function 'Invoke-NRConnections'
