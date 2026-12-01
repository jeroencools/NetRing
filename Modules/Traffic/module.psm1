# NetRing module: Traffic
# Live download and upload graph of one network adapter. The speeds come
# from the byte counters of the adapter itself (.NET NetworkInterface), so
# it needs no administrator rights and measures ALL traffic of the adapter,
# not just that of one program.
#
# Works on Windows PowerShell 5.1 and PowerShell 7.
# This file only contains ASCII characters: symbols are built with [char].

Set-StrictMode -Version 2.0

$script:Sym = @{
    H      = [string][char]0x2500   # horizontal line
    V      = [string][char]0x2502   # vertical line
    Tick   = [string][char]0x2524   # vertical line with a tick to the left
    Corner = [string][char]0x2514   # bottom left corner
    Full   = [string][char]0x2588   # full block
    Half   = [string][char]0x2584   # lower half block
    Down   = [string][char]0x2193   # arrow down
    Up     = [string][char]0x2191   # arrow up
    Mid    = [string][char]0x00B7   # middle dot: idle
}
# Timeline shades from quiet to busy (shades exist in every console font).
$script:Shades = @(0x2591, 0x2592, 0x2593, 0x2588) | ForEach-Object { [string][char]$_ }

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
    Down  = 'Yellow'       # download graph
    Up    = 'DarkYellow'   # upload graph
}

$script:GraphRows = 5          # rows per graph, each row holds two levels
$script:MinScale = 64000       # bits/s: the graph never zooms in further than this

# ----------------------------------------------------------------------------
# Adapter
# ----------------------------------------------------------------------------

function Get-TrafficLocalAddress {
    # The local address the OS uses for the internet: a UDP "connect" to
    # 8.8.8.8 sends no packet but makes the OS pick the route.
    $socket = $null
    try {
        $socket = New-Object System.Net.Sockets.Socket([System.Net.Sockets.AddressFamily]::InterNetwork, [System.Net.Sockets.SocketType]::Dgram, [System.Net.Sockets.ProtocolType]::Udp)
        $socket.Connect([System.Net.IPAddress]::Parse('8.8.8.8'), 53)
        $local = $socket.LocalEndPoint.Address.ToString()
        if ($local -and $local -ne '0.0.0.0') { return $local }
    } catch {
    } finally {
        if ($socket) { $socket.Dispose() }
    }
    return ''
}

function Get-TrafficIPv4 {
    param($Nic)
    try {
        foreach ($u in $Nic.GetIPProperties().UnicastAddresses) {
            if ($u.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) { return $u.Address.ToString() }
        }
    } catch { }
    return ''
}

function Get-TrafficCandidates {
    # Adapters that are up and are not the loopback adapter.
    $list = @()
    foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($nic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
        if ($nic.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
        $list += $nic
    }
    return $list
}

function Find-TrafficAdapter {
    # Returns @{ Nic; Note }. Throws with the list of adapters when nothing matches.
    param([string]$Spec)

    $candidates = @(Get-TrafficCandidates)
    $Spec = "$Spec".Trim().Trim('"')
    if (-not $Spec -or $Spec -eq 'auto') {
        $local = Get-TrafficLocalAddress
        if ($local) {
            foreach ($nic in $candidates) {
                try {
                    foreach ($u in $nic.GetIPProperties().UnicastAddresses) {
                        if ($u.Address.ToString() -eq $local) { return @{ Nic = $nic; Note = 'the adapter you use for the internet' } }
                    }
                } catch { }
            }
        }
        # No route to the internet: take the first adapter with an IPv4 address.
        foreach ($nic in $candidates) {
            if (Get-TrafficIPv4 $nic) { return @{ Nic = $nic; Note = 'no route to the internet found, first adapter that is up' } }
        }
        throw 'No network adapter is up.'
    }

    $exact = @($candidates | Where-Object { $_.Name -eq $Spec })
    if ($exact.Count -eq 1) { return @{ Nic = $exact[0]; Note = '' } }
    $like = @($candidates | Where-Object { $_.Name -like "*$Spec*" -or $_.Description -like "*$Spec*" })
    if ($like.Count -eq 1) { return @{ Nic = $like[0]; Note = '' } }

    $names = ($candidates | ForEach-Object { "'$($_.Name)'" }) -join ', '
    if (-not $names) { $names = 'none' }
    if ($like.Count -gt 1) { throw ("'{0}' matches more than one adapter. Adapters that are up: {1}" -f $Spec, $names) }
    throw ("No adapter that is up matches '{0}'. Adapters that are up: {1}" -f $Spec, $names)
}

function Get-TrafficCounters {
    # Total bytes received and sent by the adapter since it came up.
    param($Nic)
    $stats = $Nic.GetIPStatistics()
    return @{ Rx = [int64]$stats.BytesReceived; Tx = [int64]$stats.BytesSent }
}

# ----------------------------------------------------------------------------
# Formatting
# ----------------------------------------------------------------------------

function ConvertTo-TrafficSeconds {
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

function Format-TrafficDuration {
    param([double]$Seconds)
    $s = [int][math]::Round($Seconds)
    if ($s -lt 60) { return "$s s" }
    if ($s -lt 3600) { return ("{0} min {1} s" -f [int][math]::Floor($s / 60), ($s % 60)) }
    return ("{0} h {1} min" -f [int][math]::Floor($s / 3600), [int][math]::Floor(($s % 3600) / 60))
}

function Format-TrafficRate {
    # Bits per second as text: 820 kbit/s, 12.4 Mbit/s, 1.2 Gbit/s.
    param([double]$Bits)
    if ($Bits -lt 1000) { return ("{0:0} bit/s" -f $Bits) }
    if ($Bits -lt 1e6) { return ("{0:0} kbit/s" -f ($Bits / 1e3)) }
    if ($Bits -lt 1e9) {
        if ($Bits -lt 1e7) { return ("{0:0.0} Mbit/s" -f ($Bits / 1e6)) }
        return ("{0:0} Mbit/s" -f ($Bits / 1e6))
    }
    return ("{0:0.0} Gbit/s" -f ($Bits / 1e9))
}

function Format-TrafficScale {
    # Short axis label: 64k, 2M, 500M, 1G.
    param([double]$Bits)
    if ($Bits -lt 1e6) { return ("{0:0}k" -f ($Bits / 1e3)) }
    if ($Bits -lt 1e9) { return ("{0:0}M" -f ($Bits / 1e6)) }
    return ("{0:0}G" -f ($Bits / 1e9))
}

function Format-TrafficBytes {
    param([double]$Bytes)
    if ($Bytes -lt 1024) { return ("{0:0} B" -f $Bytes) }
    if ($Bytes -lt 1048576) { return ("{0:0.0} KB" -f ($Bytes / 1024)) }
    if ($Bytes -lt 1073741824) { return ("{0:0.0} MB" -f ($Bytes / 1048576)) }
    return ("{0:0.00} GB" -f ($Bytes / 1073741824))
}

function Get-TrafficNiceScale {
    # Rounds up to 1, 2 or 5 times a power of ten, so the axis label is readable.
    param([double]$Bits)
    if ($Bits -lt $script:MinScale) { $Bits = $script:MinScale }
    $power = [math]::Pow(10, [math]::Floor([math]::Log10($Bits)))
    foreach ($step in @(1, 2, 5, 10)) {
        if ($Bits -le $step * $power) { return $step * $power }
    }
    return 10 * $power
}

# ----------------------------------------------------------------------------
# Drawing
# ----------------------------------------------------------------------------

function Get-TrafficWidth {
    $width = 100
    try { $width = [Console]::WindowWidth } catch { }
    if ($width -lt 40) { $width = 40 }
    return $width
}

function Get-TrafficGraphWidth {
    param([int]$Width)
    return [math]::Max(10, [math]::Min(120, $Width - 11))
}

function Write-TrafficLine {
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

function Get-TrafficGraphRows {
    # Turns the last values into $GraphRows strings (top row first).
    # Each row holds two levels: a half block and a full block. The newest
    # value is on the right, so the graph scrolls to the left.
    param($Values, [int]$Columns, [double]$Scale)
    $levels = $script:GraphRows * 2
    $start = [math]::Max(0, $Values.Count - $Columns)
    $units = @()
    for ($i = $start; $i -lt $Values.Count; $i++) {
        $u = [int][math]::Round($Values[$i] / $Scale * $levels)
        if ($Values[$i] -gt 0 -and $u -lt 1) { $u = 1 }   # any traffic is visible
        if ($u -gt $levels) { $u = $levels }
        $units += $u
    }
    $rows = @()
    for ($r = 0; $r -lt $script:GraphRows; $r++) {
        $base = ($script:GraphRows - 1 - $r) * 2
        $sb = New-Object System.Text.StringBuilder
        # Newest value on the right: empty columns first.
        [void]$sb.Append(' ' * [math]::Max(0, $Columns - $units.Count))
        foreach ($u in $units) {
            if ($u -ge $base + 2) { [void]$sb.Append($script:Sym.Full) }
            elseif ($u -eq $base + 1) { [void]$sb.Append($script:Sym.Half) }
            else { [void]$sb.Append(' ') }
        }
        $rows += $sb.ToString()
    }
    return $rows
}

function Write-TrafficGraph {
    # Title line, the graph and its base line. Returns the number of lines.
    param([string]$Title, [string]$Arrow, $Values, $Stats, [string]$Color, [int]$Width)

    $columns = Get-TrafficGraphWidth $Width
    $now = 0.0
    if ($Values.Count -gt 0) { $now = $Values[$Values.Count - 1] }
    $visible = 0.0
    $start = [math]::Max(0, $Values.Count - $columns)
    for ($i = $start; $i -lt $Values.Count; $i++) { if ($Values[$i] -gt $visible) { $visible = $Values[$i] } }
    $scale = Get-TrafficNiceScale $visible

    $head = @(@(("  {0,-9}" -f $Title), $script:Theme.Text), @(("{0} {1,-12}" -f $Arrow, (Format-TrafficRate $now)), $Color))
    $head += , @(("  peak {0,-12}" -f (Format-TrafficRate $Stats.Peak)), $script:Theme.Muted)
    $head += , @(("  avg {0,-12}" -f (Format-TrafficRate $Stats.Avg)), $script:Theme.Muted)
    $head += , @(("  total {0}" -f (Format-TrafficBytes $Stats.Bytes)), $script:Theme.Muted)
    Write-TrafficLine $head $Width

    $rows = Get-TrafficGraphRows $Values $columns $scale
    for ($r = 0; $r -lt $rows.Count; $r++) {
        $axis = '       ' + $script:Sym.V + ' '
        if ($r -eq 0) { $axis = ("{0,6} {1} " -f (Format-TrafficScale $scale), $script:Sym.Tick) }
        Write-TrafficLine @(@($axis, $script:Theme.Dim), @($rows[$r], $Color)) $Width
    }
    $base = ("{0,6} {1}{2}" -f '0', $script:Sym.Corner, ($script:Sym.H * ($columns + 1)))
    Write-TrafficLine @(, @($base, $script:Theme.Dim)) $Width
    return 2 + $rows.Count
}

function Write-TrafficScreen {
    # Draws the whole live block. Returns the number of lines written.
    param($State, [int]$Width, [string]$Limit)

    $s = $script:Sym
    $lines = 0
    $running = Format-TrafficDuration ((Get-Date) - $State.Started).TotalSeconds
    $head = @(@('  Traffic', $script:Theme.Key), @(("   {0}" -f $State.Name), $script:Theme.Text))
    if ($State.Ip) { $head += , @(("  {0}" -f $State.Ip), $script:Theme.Muted) }
    if ($State.Link) { $head += , @(("   link {0}" -f $State.Link), $script:Theme.Muted) }
    $head += , @(("   running {0}" -f $running), $script:Theme.Muted)
    if ($Limit) { $head += , @(("  of {0}" -f $Limit), $script:Theme.Muted) }
    $head += , @('   q = stop', $script:Theme.Dim)
    Write-TrafficLine $head $Width; $lines++
    Write-TrafficLine @(, @(("  {0}" -f ($s.H * 7)), $script:Theme.Title)) $Width; $lines++
    if ($State.Note) { Write-TrafficLine @(, @(("  {0}" -f $State.Note), $script:Theme.Dim)) $Width } else { Write-TrafficLine @() $Width }
    $lines++

    $lines += Write-TrafficGraph 'Download' $s.Down $State.DownHistory $State.DownStats $script:Theme.Down $Width
    Write-TrafficLine @() $Width; $lines++
    $lines += Write-TrafficGraph 'Upload' $s.Up $State.UpHistory $State.UpStats $script:Theme.Up $Width
    Write-TrafficLine @() $Width; $lines++
    Write-TrafficLine @(, @('  Each graph zooms to its own busiest moment on screen: the number at the top is its scale.', $script:Theme.Dim)) $Width; $lines++
    return $lines
}

function Get-TrafficBlockLines {
    # Lines Write-TrafficScreen draws: header 3, two graphs, 2 blank lines, 1 note.
    return 3 + 2 * (2 + $script:GraphRows) + 2 + 1
}

# ----------------------------------------------------------------------------
# Measuring
# ----------------------------------------------------------------------------

function New-TrafficStats {
    return @{ Peak = 0.0; PeakTime = $null; Avg = 0.0; Bytes = [int64]0; Sum = 0.0; Count = 0 }
}

function Update-TrafficStats {
    param($Stats, [double]$Bits, [int64]$Bytes, [datetime]$Time, [double]$Seconds)
    $Stats.Bytes += $Bytes
    if ($Bits -gt $Stats.Peak) { $Stats.Peak = $Bits; $Stats.PeakTime = $Time }
    $Stats.Sum += $Seconds
    if ($Stats.Sum -gt 0) { $Stats.Avg = $Stats.Bytes * 8.0 / $Stats.Sum }
    $Stats.Count++
}

function Get-TrafficDelta {
    # Bytes since the previous reading. A negative delta (counters reset
    # because the adapter restarted) counts as 0.
    param([int64]$Now, [int64]$Before)
    $d = $Now - $Before
    if ($d -lt 0) { return [int64]0 }
    return $d
}

# ----------------------------------------------------------------------------
# Summary and timeline
# ----------------------------------------------------------------------------

function Write-TrafficSummary {
    param($State)

    $s = $script:Sym
    $total = ((Get-Date) - $State.Started).TotalSeconds
    Write-Host ''
    Write-Host ("  Summary   {0}, {1}" -f $State.Name, (Format-TrafficDuration $total)) -ForegroundColor $script:Theme.Title
    Write-Host ("  {0}" -f ($s.H * 7)) -ForegroundColor $script:Theme.Title
    Write-Host ("   {0,-11}{1,-14}{2,-26}{3}" -f '', 'Average', 'Peak', 'Total') -ForegroundColor $script:Theme.Muted
    foreach ($row in @(@('Download', $State.DownStats, $script:Theme.Down), @('Upload', $State.UpStats, $script:Theme.Up))) {
        $st = $row[1]
        $peak = Format-TrafficRate $st.Peak
        if ($null -ne $st.PeakTime) { $peak = "{0} at {1:HH:mm:ss}" -f $peak, $st.PeakTime }
        Write-Host ("   {0,-11}" -f $row[0]) -ForegroundColor $script:Theme.Text -NoNewline
        Write-Host ("{0,-14}{1,-26}{2}" -f (Format-TrafficRate $st.Avg), $peak, (Format-TrafficBytes $st.Bytes)) -ForegroundColor $row[2]
    }
}

function Write-TrafficTimeline {
    # The whole run squeezed into one bar per direction. Each column is a
    # slice of time; the shade shows how busy it was compared to the peak.
    param($Log, $State, [int]$Width)

    $rounds = $Log.Count
    if ($rounds -lt 2) { return }
    $columns = [math]::Min($rounds, [math]::Min(100, $Width - 34))
    if ($columns -lt 10) { return }
    $first = $Log[0].Time
    $last = $Log[$rounds - 1].Time
    $span = ($last - $first).TotalSeconds
    $pad = ' ' * 14

    Write-Host ''
    Write-Host '  Timeline' -ForegroundColor $script:Theme.Title -NoNewline
    if ($rounds -gt $columns) {
        $slice = $span / $columns
        $sliceText = Format-TrafficDuration $slice
        if ($slice -lt 1) { $sliceText = "{0:0.0} s" -f $slice }
        Write-Host ("    1 column = {0}" -f $sliceText) -ForegroundColor $script:Theme.Dim
    } else {
        Write-Host '    1 column = 1 measurement' -ForegroundColor $script:Theme.Dim
    }

    $axis = New-Object char[] $columns
    for ($i = 0; $i -lt $columns; $i++) { $axis[$i] = ' ' }
    $put = {
        param([string]$Text, [int]$At)
        $At = [math]::Max(0, [math]::Min($columns - $Text.Length, $At))
        for ($k = 0; $k -lt $Text.Length; $k++) { $axis[$At + $k] = $Text[$k] }
    }
    & $put ("{0:HH:mm:ss}" -f $first) 0
    if ($columns -ge 20) { & $put ("{0:HH:mm:ss}" -f $last) ($columns - 8) }
    if ($columns -ge 40) { & $put ("{0:HH:mm:ss}" -f $first.AddSeconds($span / 2)) ([int]($columns / 2) - 4) }
    Write-Host ($pad + (New-Object string (, $axis))) -ForegroundColor $script:Theme.Dim

    foreach ($dir in @(@('Download', 'Down', $State.DownStats, $script:Theme.Down), @('Upload', 'Up', $State.UpStats, $script:Theme.Up))) {
        $key = $dir[1]
        $peak = $dir[2].Peak
        Write-Host ("   {0,-11}" -f $dir[0]) -ForegroundColor $script:Theme.Text -NoNewline
        $sb = New-Object System.Text.StringBuilder
        for ($c = 0; $c -lt $columns; $c++) {
            $from = [int][math]::Floor($c * $rounds / $columns)
            $to = [int][math]::Floor(($c + 1) * $rounds / $columns)
            if ($to -le $from) { $to = $from + 1 }
            $sum = 0.0
            for ($r = $from; $r -lt $to; $r++) { $sum += $Log[$r][$key] }
            $avg = $sum / ($to - $from)
            if ($avg -le 0 -or $peak -le 0) { [void]$sb.Append($script:Sym.Mid); continue }
            $share = $avg / $peak
            $i = 0
            if ($share -ge 0.75) { $i = 3 } elseif ($share -ge 0.5) { $i = 2 } elseif ($share -ge 0.25) { $i = 1 }
            [void]$sb.Append($script:Shades[$i])
        }
        Write-Host $sb.ToString() -ForegroundColor $dir[3] -NoNewline
        Write-Host ("  peak {0}" -f (Format-TrafficRate $peak)) -ForegroundColor $script:Theme.Muted
    }
    $b = $script:Shades
    Write-Host ("{0}{1} idle  {2} < 25% of the peak  {3} 25-49%  {4} 50-74%  {5} 75%+" -f $pad, $script:Sym.Mid, $b[0], $b[1], $b[2], $b[3]) -ForegroundColor $script:Theme.Dim
}

# ----------------------------------------------------------------------------
# Export
# ----------------------------------------------------------------------------

function Get-TrafficExportPath {
    $docs = ''
    try { $docs = [Environment]::GetFolderPath('MyDocuments') } catch { }
    if (-not $docs) { $docs = $HOME }
    return (Join-Path (Join-Path $docs 'NetRing') ("traffic-{0:yyyyMMdd-HHmmss}.csv" -f (Get-Date)))
}

function Read-TrafficExportPath {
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
                $default = Get-TrafficExportPath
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

function Export-TrafficResults {
    # Summary: one row per direction. Log: one row per measurement, in Mbit/s
    # (ready for an Excel line chart) and in bytes. Returns the log path.
    param($State, $Log, [string]$Path)

    $folder = Split-Path -Parent $Path
    if ($folder -and -not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    $now = Get-Date
    $rows = foreach ($dir in @(@('Download', $State.DownStats), @('Upload', $State.UpStats))) {
        $st = $dir[1]
        $peakTime = ''
        if ($null -ne $st.PeakTime) { $peakTime = "{0:yyyy-MM-dd HH:mm:ss}" -f $st.PeakTime }
        [pscustomobject]@{
            Start       = "{0:yyyy-MM-dd HH:mm:ss}" -f $State.Started
            End         = "{0:yyyy-MM-dd HH:mm:ss}" -f $now
            DurationSec = [int][math]::Round(($now - $State.Started).TotalSeconds)
            Adapter     = $State.Name
            Address     = $State.Ip
            Direction   = $dir[0]
            AvgMbit     = [math]::Round($st.Avg / 1e6, 3)
            PeakMbit    = [math]::Round($st.Peak / 1e6, 3)
            PeakTime    = $peakTime
            TotalMB     = [math]::Round($st.Bytes / 1048576, 2)
        }
    }
    $encoding = 'UTF8'
    if ($PSVersionTable.PSVersion.Major -ge 6) { $encoding = 'utf8BOM' }   # BOM: Excel reads it correctly
    $rows | Export-Csv -LiteralPath $Path -NoTypeInformation -UseCulture -Encoding $encoding

    $logPath = ($Path -replace '\.csv$', '') + '-log.csv'
    $culture = Get-Culture
    $sep = $culture.TextInfo.ListSeparator   # same separator as -UseCulture
    $full = $logPath
    try { $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($logPath) } catch { }
    $writer = New-Object System.IO.StreamWriter($full, $false, (New-Object System.Text.UTF8Encoding($true)))
    try {
        $writer.WriteLine((@('"Time"', '"DownMbit"', '"UpMbit"', '"DownBytes"', '"UpBytes"') -join $sep))
        foreach ($r in $Log) {
            $line = @(
                ('"{0}"' -f $r.Time.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture))
                ($r.Down / 1e6).ToString('0.###', $culture)
                ($r.Up / 1e6).ToString('0.###', $culture)
                $r.DownBytes
                $r.UpBytes
            ) -join $sep
            $writer.WriteLine($line)
        }
    } finally {
        $writer.Dispose()
    }
    return $logPath
}

# ----------------------------------------------------------------------------
# Keyboard
# ----------------------------------------------------------------------------

function Test-TrafficStopKey {
    # True when q or Ctrl+C was pressed. Never blocks.
    try {
        while ([Console]::KeyAvailable) {
            $key = [Console]::ReadKey($true)
            if ($key.Key -eq [ConsoleKey]::Q) { return $true }
            if ($key.Key -eq [ConsoleKey]::C -and ($key.Modifiers -band [ConsoleModifiers]::Control)) { return $true }
        }
    } catch { }
    return $false
}

# ----------------------------------------------------------------------------
# Exported tool
# ----------------------------------------------------------------------------

function Invoke-NRTraffic {
    <#
    .SYNOPSIS
        Live download and upload graph of a network adapter.
    .EXAMPLE
        Invoke-NRTraffic -Adapter wi-fi -Duration 5m
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Adapter = 'auto',

        [Parameter(Position = 1)]
        [ValidateRange(250, 10000)]
        [int]$Interval = 1000,

        [Parameter(Position = 2)]
        [string]$Duration = '0',

        [Parameter(Position = 3)]
        [string]$Export = 'ask'
    )

    $limit = ConvertTo-TrafficSeconds $Duration
    $found = Find-TrafficAdapter $Adapter
    $nic = $found.Nic
    $link = ''
    # Virtual adapters report 0, -1 or a huge dummy value: only show a believable speed.
    try { if ($nic.Speed -gt 0 -and $nic.Speed -le 4e11) { $link = Format-TrafficRate ([double]$nic.Speed) } } catch { }
    $limitText = ''
    if ($limit -gt 0) { $limitText = Format-TrafficDuration $limit }

    # Live drawing needs a real console; otherwise print one line per measurement.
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

    $state = @{
        Name        = $nic.Name
        Ip          = Get-TrafficIPv4 $nic
        Link        = $link
        Note        = $found.Note
        Started     = Get-Date
        DownHistory = New-Object System.Collections.Generic.List[double]
        UpHistory   = New-Object System.Collections.Generic.List[double]
        DownStats   = New-TrafficStats
        UpStats     = New-TrafficStats
    }
    $log = New-Object System.Collections.Generic.List[object]
    $keep = 120
    $oldCtrlC = $false
    $oldCursor = $true
    $top = 0

    Write-Host ''
    if (-not $live) {
        $text = "  Traffic: {0}" -f $state.Name
        if ($state.Ip) { $text += "  $($state.Ip)" }
        Write-Host $text -ForegroundColor $script:Theme.Key
    }

    $before = Get-TrafficCounters $nic
    $beforeTime = Get-Date
    $state.Started = $beforeTime
    try {
        if ($keys) {
            try { $oldCtrlC = [Console]::TreatControlCAsInput; [Console]::TreatControlCAsInput = $true } catch { }
        }
        if ($live) {
            try { $oldCursor = [Console]::CursorVisible; [Console]::CursorVisible = $false } catch { }
            # Reserve room for the whole block first, so scrolling cannot move it.
            $blockLines = Get-TrafficBlockLines
            for ($i = 0; $i -lt $blockLines; $i++) { Write-Host '' }
            $top = [math]::Max(0, [Console]::CursorTop - $blockLines)
            try {
                [Console]::SetCursorPosition(0, $top)
                [void](Write-TrafficScreen -State $state -Width (Get-TrafficWidth) -Limit $limitText)
            } catch { $live = $false }
        }

        $stop = $false
        while (-not $stop) {
            # Wait for the next measurement, but react to q at once.
            while (((Get-Date) - $beforeTime).TotalMilliseconds -lt $Interval) {
                if ($keys -and (Test-TrafficStopKey)) { $stop = $true; break }
                Start-Sleep -Milliseconds 50
            }
            if ($stop) { break }

            $now = Get-Date
            $after = Get-TrafficCounters $nic
            $seconds = ($now - $beforeTime).TotalSeconds
            if ($seconds -le 0) { $seconds = 0.001 }
            $rx = Get-TrafficDelta $after.Rx $before.Rx
            $tx = Get-TrafficDelta $after.Tx $before.Tx
            $down = $rx * 8.0 / $seconds
            $up = $tx * 8.0 / $seconds
            $before = $after
            $beforeTime = $now

            $state.DownHistory.Add($down)
            $state.UpHistory.Add($up)
            while ($state.DownHistory.Count -gt $keep) { $state.DownHistory.RemoveAt(0); $state.UpHistory.RemoveAt(0) }
            Update-TrafficStats $state.DownStats $down $rx $now $seconds
            Update-TrafficStats $state.UpStats $up $tx $now $seconds
            $log.Add(@{ Time = $now; Down = $down; Up = $up; DownBytes = $rx; UpBytes = $tx })

            if ($live) {
                try {
                    $width = Get-TrafficWidth
                    $keep = Get-TrafficGraphWidth $width
                    [Console]::SetCursorPosition(0, $top)
                    [void](Write-TrafficScreen -State $state -Width $width -Limit $limitText)
                } catch {
                    $live = $false   # console went away (resized very small, redirected)
                }
            } else {
                Write-Host ("  {0:HH:mm:ss}  {1} {2,-14} {3} {4}" -f $now, $script:Sym.Down, (Format-TrafficRate $down), $script:Sym.Up, (Format-TrafficRate $up)) -ForegroundColor $script:Theme.Muted
            }

            if ($limit -gt 0 -and ($now - $state.Started).TotalSeconds -ge $limit) { break }
        }
    } finally {
        if ($keys) { try { [Console]::TreatControlCAsInput = $oldCtrlC } catch { } }
        if ($live) { try { [Console]::CursorVisible = $oldCursor } catch { } }
    }

    Write-TrafficSummary -State $state
    Write-TrafficTimeline -Log $log -State $state -Width (Get-TrafficWidth)

    if ($log.Count -eq 0) { Write-Host ''; return }
    $path = Read-TrafficExportPath -Export ("$Export".Trim()) -Keys $keys
    if ($path) {
        if ($path -notmatch '\.csv$') { $path = "$path.csv" }
        try {
            $logPath = Export-TrafficResults -State $state -Log $log -Path $path
            $full = $path
            try { $full = (Resolve-Path -LiteralPath $path).Path } catch { }
            $fullLog = $logPath
            try { $fullLog = (Resolve-Path -LiteralPath $logPath).Path } catch { }
            Write-Host ("  [*] Summary  {0}" -f $full) -ForegroundColor $script:Theme.Ok
            Write-Host ("  [*] Full log ({0} measurements)  {1}" -f $log.Count, $fullLog) -ForegroundColor $script:Theme.Ok
        } catch {
            Write-Host ("  [x] Could not write the CSV: {0}" -f $_.Exception.Message) -ForegroundColor $script:Theme.Fire
        }
    }
    Write-Host ''
}

Export-ModuleMember -Function 'Invoke-NRTraffic'
