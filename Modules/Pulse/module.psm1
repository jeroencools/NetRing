# NetRing module: Pulse
# A live heartbeat: pings several targets at the same time, every round,
# draws a small graph per target and logs every outage with its duration.
#
# With the automatic targets it watches the layers between you and the
# internet (gateway, DNS server, an internet address, a name) and tells you
# WHERE the connection breaks: in your own network, beyond it, or only DNS.
#
# Works on Windows PowerShell 5.1 and PowerShell 7 (.NET Ping, no admin).
# This file only contains ASCII characters: symbols are built with [char].

Set-StrictMode -Version 2.0

$script:Sym = @{
    H     = [string][char]0x2500   # horizontal line
    Dot   = [string][char]0x25CF   # filled circle: up
    Ring  = [string][char]0x25CB   # open circle: waiting
    Cross = [string][char]0x2715   # no answer
    Mid   = [string][char]0x00B7   # middle dot: no data yet
}
# Graph blocks from fast to slow: light, medium and dark shade, full block.
# (Shades exist in every console font; the small 'eighth' bars do not.)
$script:Blocks = @(0x2591, 0x2592, 0x2593, 0x2588) | ForEach-Object { [string][char]$_ }
# Upper limit in ms per block (the last block is everything from 100 ms).
$script:Steps = @(9, 29, 99)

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
    Fast  = 'Yellow'       # < 30 ms (pale gold)
    Mid   = 'DarkYellow'   # 30 - 99 ms (gold)
    Slow  = 'Red'          # >= 100 ms
}

$script:MaxTargets = 8
$script:DownAfter = 2      # this many lost pings in a row = outage
$script:EventLines = 6     # events shown on screen

# ----------------------------------------------------------------------------
# Targets
# ----------------------------------------------------------------------------

function Get-PulseLocalInterface {
    # The interface Windows (or Linux) uses for the internet: a UDP "connect"
    # to 8.8.8.8 sends no packet but makes the OS pick the route.
    $local = ''
    $socket = $null
    try {
        $socket = New-Object System.Net.Sockets.Socket([System.Net.Sockets.AddressFamily]::InterNetwork, [System.Net.Sockets.SocketType]::Dgram, [System.Net.Sockets.ProtocolType]::Udp)
        $socket.Connect([System.Net.IPAddress]::Parse('8.8.8.8'), 53)
        $local = $socket.LocalEndPoint.Address.ToString()
    } catch {
    } finally {
        if ($socket) { $socket.Dispose() }
    }
    if (-not $local -or $local -eq '0.0.0.0') { return $null }
    foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        try {
            $props = $nic.GetIPProperties()
            foreach ($u in $props.UnicastAddresses) {
                if ($u.Address.ToString() -eq $local) {
                    return @{ Name = $nic.Name; Local = $local; Props = $props }
                }
            }
        } catch { }
    }
    return @{ Name = ''; Local = $local; Props = $null }
}

function New-PulseTarget {
    param([string]$Label, [string]$Address, [int]$Layer = 0)
    return @{
        Label     = $Label
        Address   = $Address
        Layer     = $Layer          # 1 gateway, 2 DNS server, 3 internet, 4 name, 0 own target
        History   = New-Object System.Collections.Generic.List[int]   # ms, -1 = lost
        Sent      = 0
        Received  = 0
        Min       = [int]::MaxValue
        Max       = 0
        Total     = [int64]0
        Last      = -2              # -2 = nothing yet
        LostRun   = 0               # lost pings in a row
        FirstLost = $null           # time of the first lost ping of the current run
        Down      = $false
        DownSince = $null
        Outages   = 0
        DownTotal = 0.0             # seconds
        EverUp    = $false
        Silent    = $false          # never answered (announced once)
    }
}

function Get-PulseTargets {
    # Returns @{ Targets; Note }.
    param([string]$Spec)

    $targets = New-Object System.Collections.Generic.List[object]
    $note = ''
    if (-not $Spec -or $Spec -eq 'auto') {
        $iface = Get-PulseLocalInterface
        $gateway = ''
        $dns = ''
        if ($iface -and $iface.Props) {
            foreach ($g in $iface.Props.GatewayAddresses) {
                if ($g.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and $g.Address.ToString() -ne '0.0.0.0') { $gateway = $g.Address.ToString(); break }
            }
            foreach ($d in $iface.Props.DnsAddresses) {
                if ($d.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) { $dns = $d.ToString(); break }
            }
        }
        if ($iface -and $iface.Name) { $note = "adapter $($iface.Name), your address $($iface.Local)" }
        elseif (-not $iface) { $note = 'no route to the internet found: only the internet targets are watched' }

        if ($gateway) { $targets.Add((New-PulseTarget 'Gateway' $gateway 1)) }
        $internet = '1.1.1.1'
        if ($dns -and $dns -ne $gateway) {
            $targets.Add((New-PulseTarget 'DNS server' $dns 2))
            if ($dns -eq '1.1.1.1') { $internet = '8.8.8.8' }
        }
        $targets.Add((New-PulseTarget 'Internet' $internet 3))
        $targets.Add((New-PulseTarget 'Name' 'google.com' 4))
    } else {
        foreach ($part in ($Spec -split '[,; ]+')) {
            if (-not $part) { continue }
            if ($targets.Count -ge $script:MaxTargets) { throw ("At most {0} targets." -f $script:MaxTargets) }
            if ($part -notmatch '^[A-Za-z0-9.\-:]+$') { throw "'$part' is not a valid hostname or IP address." }
            $targets.Add((New-PulseTarget ("Target {0}" -f ($targets.Count + 1)) $part 0))
        }
        if ($targets.Count -eq 0) { throw 'Give at least one target, or use auto.' }
    }
    return @{ Targets = $targets.ToArray(); Note = $note }
}

function ConvertTo-PulseSeconds {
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

# ----------------------------------------------------------------------------
# Measuring
# ----------------------------------------------------------------------------

function Invoke-PulseRound {
    # Pings every target at the same time. Returns one result (ms or -1) per target.
    param($Targets, [int]$Timeout)

    $pings = @()
    $tasks = @()
    foreach ($t in $Targets) {
        $ping = New-Object System.Net.NetworkInformation.Ping
        $pings += $ping
        try {
            $tasks += $ping.SendPingAsync($t.Address, $Timeout)
        } catch {
            $tasks += $null   # name that cannot even be looked up
        }
    }
    $real = @($tasks | Where-Object { $null -ne $_ })
    if ($real.Count -gt 0) {
        try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]$real, $Timeout + 500) } catch { }
    }
    $results = @()
    for ($i = 0; $i -lt $Targets.Count; $i++) {
        $ms = -1
        $task = $tasks[$i]
        if ($null -ne $task -and $task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
            $reply = $task.Result
            if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $ms = [int]$reply.RoundtripTime }
        }
        $results += $ms
        try { $pings[$i].Dispose() } catch { }
    }
    return , $results
}

function Get-PulseTarget {
    param($Targets, [int]$Layer)
    foreach ($t in $Targets) { if ($t.Layer -eq $Layer) { return $t } }
    return $null
}

function Get-PulseDiagnosis {
    # Where does it break? Only for the automatic targets (layers 1-4).
    param($Target, $Targets)
    $gateway = Get-PulseTarget $Targets 1
    $internet = Get-PulseTarget $Targets 3
    $gwUp = ($null -ne $gateway -and -not $gateway.Down)
    switch ($Target.Layer) {
        1 { return 'your own network (cable, Wi-Fi, switch or the gateway)' }
        2 {
            if ($null -ne $gateway -and $gateway.Down) { return 'because the gateway is down' }
            return 'the DNS server stopped answering'
        }
        3 {
            if ($null -ne $gateway -and $gateway.Down) { return 'because the gateway is down' }
            if ($gwUp) { return 'beyond your network (firewall, modem or provider)' }
            return 'no answer from the internet'
        }
        4 {
            if ($null -ne $internet -and $internet.Down) { return 'because the internet is down' }
            if ($null -ne $internet) { return 'internet works, the name does not: DNS problem' }
            return 'the name does not answer'
        }
    }
    return ''
}

function Add-PulseEvent {
    param($Events, [string]$Kind, [string]$Text, [datetime]$Time)
    $Events.Add(@{ Time = $Time; Kind = $Kind; Text = $Text })
}

function Update-PulseTarget {
    # Processes one result, records outages. Returns the new outage record or $null.
    param($Target, [int]$Ms, $Targets, $Events, $Outages, [datetime]$Now, [int]$Keep)

    $t = $Target
    $t.Sent++
    $t.History.Add($Ms)
    while ($t.History.Count -gt $Keep) { $t.History.RemoveAt(0) }
    $t.Last = $Ms

    if ($Ms -ge 0) {
        $t.Received++
        $t.Total += $Ms
        if ($Ms -lt $t.Min) { $t.Min = $Ms }
        if ($Ms -gt $t.Max) { $t.Max = $Ms }
        if ($t.Down) {
            $seconds = ($Now - $t.DownSince).TotalSeconds
            $t.DownTotal += $seconds
            $t.Down = $false
            $record = $Outages | Where-Object { $_.Target -eq $t -and $null -eq $_.Up } | Select-Object -Last 1
            if ($record) { $record.Up = $Now; $record.Seconds = $seconds }
            Add-PulseEvent $Events 'up' ("{0} {1} back after {2}" -f $t.Label, $t.Address, (Format-PulseDuration $seconds)) -Time $Now
        } elseif (-not $t.EverUp -and $t.Silent) {
            Add-PulseEvent $Events 'up' ("{0} {1} answers now" -f $t.Label, $t.Address) -Time $Now
        }
        $t.EverUp = $true
        $t.LostRun = 0
        $t.FirstLost = $null
        return
    }

    $t.LostRun++
    if ($t.LostRun -eq 1) { $t.FirstLost = $Now }
    if ($t.LostRun -lt $script:DownAfter -or $t.Down) { return }

    if (-not $t.EverUp) {
        # Never answered: no outage, but say it once (many devices block ping).
        if (-not $t.Silent) {
            $t.Silent = $true
            Add-PulseEvent $Events 'warn' ("{0} {1} has not answered yet: down, or it blocks ping" -f $t.Label, $t.Address) -Time $Now
        }
        return
    }

    $t.Down = $true
    $t.DownSince = $t.FirstLost
    $t.Outages++
    $why = Get-PulseDiagnosis $t $Targets
    $Outages.Add([pscustomobject]@{ Target = $t; Label = $t.Label; Address = $t.Address; Down = $t.FirstLost; Up = $null; Seconds = 0.0; Diagnosis = $why })
    $text = "{0} {1} down" -f $t.Label, $t.Address
    if ($why) { $text += ": $why" }
    Add-PulseEvent $Events 'down' $text -Time $Now
}

# ----------------------------------------------------------------------------
# Drawing
# ----------------------------------------------------------------------------

function Format-PulseDuration {
    param([double]$Seconds)
    $s = [int][math]::Round($Seconds)
    if ($s -lt 60) { return "$s s" }
    if ($s -lt 3600) { return ("{0} min {1} s" -f [int][math]::Floor($s / 60), ($s % 60)) }
    return ("{0} h {1} min" -f [int][math]::Floor($s / 3600), [int][math]::Floor(($s % 3600) / 60))
}

function Get-PulseBlock {
    param([int]$Ms)
    for ($i = 0; $i -lt $script:Steps.Count; $i++) {
        if ($Ms -le $script:Steps[$i]) { return $script:Blocks[$i] }
    }
    return $script:Blocks[3]
}

function Get-PulseColor {
    param([int]$Ms)
    if ($Ms -lt 0) { return $script:Theme.Fire }
    if ($Ms -lt 30) { return $script:Theme.Fast }
    if ($Ms -lt 100) { return $script:Theme.Mid }
    return $script:Theme.Slow
}

function Get-PulseWidth {
    $width = 100
    try { $width = [Console]::WindowWidth } catch { }
    if ($width -lt 40) { $width = 40 }
    return $width
}

function Write-PulseLine {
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

function Get-PulseTargetSegments {
    param($Target, [int]$GraphWidth)

    $t = $Target
    $segments = @()
    $dot = $script:Sym.Ring
    $dotColor = $script:Theme.Dim
    if ($t.Down) { $dot = $script:Sym.Cross; $dotColor = $script:Theme.Fire }
    elseif ($t.Last -ge 0) { $dot = $script:Sym.Dot; $dotColor = $script:Theme.Ok }
    elseif ($t.Last -eq -1) { $dot = $script:Sym.Cross; $dotColor = $script:Theme.Warn }
    $segments += , @(("  {0} " -f $dot), $dotColor)
    $segments += , @(("{0,-11}" -f $t.Label), $script:Theme.Text)
    $address = $t.Address
    if ($address.Length -gt 16) { $address = $address.Substring(0, 15) + '~' }
    $segments += , @(("{0,-17}" -f $address), $script:Theme.Muted)

    # The graph: newest value on the right, grouped per color.
    $history = @($t.History)
    $start = [math]::Max(0, $history.Count - $GraphWidth)
    $pad = $GraphWidth - ($history.Count - $start)
    if ($pad -gt 0) { $segments += , @(($script:Sym.Mid * $pad), $script:Theme.Dim) }
    $run = ''
    $runColor = ''
    for ($i = $start; $i -lt $history.Count; $i++) {
        $ms = $history[$i]
        if ($ms -lt 0) { $char = $script:Sym.Cross } else { $char = Get-PulseBlock $ms }
        $color = Get-PulseColor $ms
        if ($color -ne $runColor -and $run) { $segments += , @($run, $runColor); $run = '' }
        $run += $char
        $runColor = $color
    }
    if ($run) { $segments += , @($run, $runColor) }

    # Last value and the share of answered pings.
    $last = '   ---'
    $lastColor = $script:Theme.Dim
    if ($t.Last -eq -1) { $last = '  lost'; $lastColor = $script:Theme.Fire }
    elseif ($t.Last -eq 0) { $last = '  <1 ms'; $lastColor = $script:Theme.Fast }
    elseif ($t.Last -gt 0) { $last = ("{0,4} ms" -f $t.Last); $lastColor = Get-PulseColor $t.Last }
    $segments += , @(("  {0,7}" -f $last.Trim()), $lastColor)
    $share = '    -'
    $shareColor = $script:Theme.Dim
    if ($t.Sent -gt 0) {
        $pct = 100.0 * $t.Received / $t.Sent
        $share = ("{0,5:0.#}%" -f $pct)
        $shareColor = $script:Theme.Ok
        if ($pct -lt 99) { $shareColor = $script:Theme.Warn }
        if ($pct -lt 90) { $shareColor = $script:Theme.Fire }
    }
    $segments += , @(("  {0}" -f $share), $shareColor)
    return , $segments
}

function Get-PulseGraphWidth {
    param([int]$Width)
    # 2+2 dot, 11 label, 17 address, 9 last, 8 share = 49 fixed columns
    return [math]::Max(10, [math]::Min(60, $Width - 52))
}

function Write-PulseScreen {
    # Draws the whole live block. Returns the number of lines written.
    param($Targets, $Events, [datetime]$Started, [string]$Note, [int]$Width, [string]$Limit)

    $lines = 0
    $s = $script:Sym
    $running = Format-PulseDuration ((Get-Date) - $Started).TotalSeconds
    $head = @(, @('  Pulse', $script:Theme.Key))
    $head += , @(("   running {0}" -f $running), $script:Theme.Muted)
    if ($Limit) { $head += , @(("  of {0}" -f $Limit), $script:Theme.Muted) }
    $head += , @('   q = stop', $script:Theme.Dim)
    Write-PulseLine $head $Width; $lines++
    Write-PulseLine @(, @(("  {0}" -f ($s.H * 5)), $script:Theme.Title)) $Width; $lines++
    if ($Note) { Write-PulseLine @(, @(("  {0}" -f $Note), $script:Theme.Dim)) $Width } else { Write-PulseLine @() $Width }
    $lines++

    $graph = Get-PulseGraphWidth $Width
    foreach ($t in $Targets) {
        Write-PulseLine (Get-PulseTargetSegments $t $graph) $Width
        $lines++
    }
    Write-PulseLine @() $Width; $lines++

    $legend = @(, @('  ', $script:Theme.Dim))
    $legend += , @(($script:Blocks[0] + ' '), $script:Theme.Fast)
    $legend += , @('< 10 ms  ', $script:Theme.Dim)
    $legend += , @(($script:Blocks[1] + ' '), $script:Theme.Fast)
    $legend += , @('10-29  ', $script:Theme.Dim)
    $legend += , @(($script:Blocks[2] + ' '), $script:Theme.Mid)
    $legend += , @('30-99  ', $script:Theme.Dim)
    $legend += , @(($script:Blocks[3] + ' '), $script:Theme.Slow)
    $legend += , @('100+ ms  ', $script:Theme.Dim)
    $legend += , @(($s.Cross + ' '), $script:Theme.Fire)
    $legend += , @(("no answer   outage = {0} lost in a row" -f $script:DownAfter), $script:Theme.Dim)
    Write-PulseLine $legend $Width; $lines++
    Write-PulseLine @() $Width; $lines++

    $title = 'Events'
    if ($Events.Count -gt $script:EventLines) { $title = "Events (last {0} of {1})" -f $script:EventLines, $Events.Count }
    Write-PulseLine @(, @(("  {0}" -f $title), $script:Theme.Title)) $Width; $lines++
    $shown = @($Events | Select-Object -Last $script:EventLines)
    for ($i = 0; $i -lt $script:EventLines; $i++) {
        if ($i -lt $shown.Count) {
            $e = $shown[$i]
            $mark = '[*]'; $color = $script:Theme.Ok
            if ($e.Kind -eq 'down') { $mark = '[!]'; $color = $script:Theme.Fire }
            elseif ($e.Kind -eq 'warn') { $mark = '[?]'; $color = $script:Theme.Warn }
            Write-PulseLine @(@(("   {0:HH:mm:ss}  " -f $e.Time), $script:Theme.Dim), @(("{0} {1}" -f $mark, $e.Text), $color)) $Width
        } elseif ($i -eq 0) {
            Write-PulseLine @(, @('   nothing happened yet', $script:Theme.Dim)) $Width
        } else {
            Write-PulseLine @() $Width
        }
        $lines++
    }
    return $lines
}

function Get-PulseTargetStats {
    # Numbers for one target, shared by the summary and the CSV.
    param($Target, [datetime]$Now)
    $t = $Target
    $lost = $t.Sent - $t.Received
    $loss = 0.0
    if ($t.Sent -gt 0) { $loss = 100.0 * $lost / $t.Sent }
    $min = $null; $avg = $null; $max = $null
    if ($t.Received -gt 0) {
        $min = $t.Min
        $avg = [int][math]::Round($t.Total / $t.Received)
        $max = $t.Max
    }
    $down = $t.DownTotal
    if ($t.Down) { $down += ($Now - $t.DownSince).TotalSeconds }
    return @{ Lost = $lost; Loss = $loss; Min = $min; Avg = $avg; Max = $max; Down = $down }
}

function Write-PulseSummary {
    param($Targets, $Outages, [datetime]$Started)

    $s = $script:Sym
    $total = ((Get-Date) - $Started).TotalSeconds
    Write-Host ''
    Write-Host ("  Summary   {0}, every target pinged in parallel" -f (Format-PulseDuration $total)) -ForegroundColor $script:Theme.Title
    Write-Host ("  {0}" -f ($s.H * 7)) -ForegroundColor $script:Theme.Title
    Write-Host ("   {0,-11}{1,-17}{2,6}{3,6}{4,7}{5,6}{6,6}{7,6}{8,9}  {9}" -f 'Target', 'Address', 'Sent', 'Lost', 'Loss', 'Min', 'Avg', 'Max', 'Outages', 'Down') -ForegroundColor $script:Theme.Muted
    $now = Get-Date
    foreach ($t in $Targets) {
        $st = Get-PulseTargetStats $t $now
        $lost = $st.Lost; $loss = $st.Loss; $down = $st.Down
        $min = '-'; $avg = '-'; $max = '-'
        if ($null -ne $st.Min) { $min = [string]$st.Min; $avg = [string]$st.Avg; $max = [string]$st.Max }
        $downText = '-'
        if ($down -gt 0) { $downText = Format-PulseDuration $down }
        $color = $script:Theme.Text
        if ($loss -gt 0) { $color = $script:Theme.Warn }
        if ($t.Outages -gt 0 -or ($t.Sent -gt 0 -and $t.Received -eq 0)) { $color = $script:Theme.Fire }
        $address = $t.Address
        if ($address.Length -gt 16) { $address = $address.Substring(0, 15) + '~' }
        Write-Host ("   {0,-11}{1,-17}{2,6}{3,6}{4,6:0.#}%{5,6}{6,6}{7,6}{8,9}  {9}" -f $t.Label, $address, $t.Sent, $lost, $loss, $min, $avg, $max, $t.Outages, $downText) -ForegroundColor $color
    }
    Write-Host '   Min, Avg and Max in ms.' -ForegroundColor $script:Theme.Dim

    Write-Host ''
    if ($Outages.Count -eq 0) {
        Write-Host '  No outages. ' -ForegroundColor $script:Theme.Ok -NoNewline
        Write-Host ("(An outage = {0} or more pings in a row without answer.)" -f $script:DownAfter) -ForegroundColor $script:Theme.Dim
        return
    }
    Write-Host ("  Outages ({0})" -f $Outages.Count) -ForegroundColor $script:Theme.Title
    foreach ($o in $Outages) {
        $until = 'still down'
        $length = Format-PulseDuration ((Get-Date) - $o.Down).TotalSeconds
        if ($null -ne $o.Up) { $until = "{0:HH:mm:ss}" -f $o.Up; $length = Format-PulseDuration $o.Seconds }
        Write-Host ("   {0:HH:mm:ss} - {1,-10}{2,-10}" -f $o.Down, $until, $length) -ForegroundColor $script:Theme.Fire -NoNewline
        Write-Host ("{0} {1}" -f $o.Label, $o.Address) -ForegroundColor $script:Theme.Text -NoNewline
        if ($o.Diagnosis) { Write-Host ("   {0}" -f $o.Diagnosis) -ForegroundColor $script:Theme.Dim } else { Write-Host '' }
    }
}

function Write-PulseTimeline {
    # The whole run squeezed into one bar per target. Each column is a slice
    # of time: the shade and color show the average answer time in that slice,
    # ! means some pings were lost, a cross means none answered.
    param($Targets, $Log, [int]$Width)

    $rounds = $Log.Count
    if ($rounds -lt 2) { return }
    $columns = [math]::Min($rounds, [math]::Min(100, $Width - 24))
    if ($columns -lt 10) { return }
    $first = $Log[0].Time
    $last = $Log[$rounds - 1].Time
    $span = ($last - $first).TotalSeconds
    $pad = ' ' * 14

    Write-Host ''
    Write-Host '  Timeline' -ForegroundColor $script:Theme.Title -NoNewline
    $slice = $span / $columns
    if ($rounds -gt $columns) {
        $sliceText = Format-PulseDuration $slice
        if ($slice -lt 1) { $sliceText = "{0:0.0} s" -f $slice }
        Write-Host ("    1 column = {0}" -f $sliceText) -ForegroundColor $script:Theme.Dim
    } else {
        Write-Host '    1 column = 1 round' -ForegroundColor $script:Theme.Dim
    }

    # Time axis: start left, end right, the middle when there is room.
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
    Write-Host ($pad + (New-Object string (,$axis))) -ForegroundColor $script:Theme.Dim

    for ($ti = 0; $ti -lt $Targets.Count; $ti++) {
        $t = $Targets[$ti]
        $label = $t.Label
        if ($label.Length -gt 10) { $label = $label.Substring(0, 10) }
        Write-Host ("   {0,-11}" -f $label) -ForegroundColor $script:Theme.Text -NoNewline
        $sent = 0; $ok = 0
        for ($c = 0; $c -lt $columns; $c++) {
            $from = [int][math]::Floor($c * $rounds / $columns)
            $to = [int][math]::Floor(($c + 1) * $rounds / $columns)
            if ($to -le $from) { $to = $from + 1 }
            $sum = 0; $got = 0; $lost = 0
            for ($r = $from; $r -lt $to; $r++) {
                $ms = $Log[$r].Ms[$ti]
                if ($ms -ge 0) { $sum += $ms; $got++ } else { $lost++ }
            }
            $sent += $got + $lost; $ok += $got
            if ($got -eq 0) {
                Write-Host $script:Sym.Cross -ForegroundColor $script:Theme.Fire -NoNewline
            } elseif ($lost -gt 0) {
                Write-Host '!' -ForegroundColor $script:Theme.Warn -NoNewline
            } else {
                $avg = [int][math]::Round($sum / $got)
                Write-Host (Get-PulseBlock $avg) -ForegroundColor (Get-PulseColor $avg) -NoNewline
            }
        }
        $pct = 0.0
        if ($sent -gt 0) { $pct = 100.0 * $ok / $sent }
        $color = $script:Theme.Ok
        if ($pct -lt 100) { $color = $script:Theme.Warn }
        if ($pct -lt 90) { $color = $script:Theme.Fire }
        Write-Host ("  {0,5:0.#}%" -f $pct) -ForegroundColor $color
    }
    $b = $script:Blocks
    Write-Host ("{0}{1} < 10 ms  {2} 10-29  {3} 30-99  {4} 100+ ms  ! some lost  {5} none answered" -f $pad, $b[0], $b[1], $b[2], $b[3], $script:Sym.Cross) -ForegroundColor $script:Theme.Dim
}

# ----------------------------------------------------------------------------
# Export
# ----------------------------------------------------------------------------

function Get-PulseExportPath {
    $docs = ''
    try { $docs = [Environment]::GetFolderPath('MyDocuments') } catch { }
    if (-not $docs) { $docs = $HOME }
    return (Join-Path (Join-Path $docs 'NetRing') ("pulse-{0:yyyyMMdd-HHmmss}.csv" -f (Get-Date)))
}

function Get-PulseOutagePath {
    # pulse-20261201-142000.csv -> pulse-20261201-142000-outages.csv
    param([string]$Path)
    return ($Path -replace '\.csv$', '') + '-outages.csv'
}

function Get-PulseLogPath {
    # pulse-20261201-142000.csv -> pulse-20261201-142000-log.csv
    param([string]$Path)
    return ($Path -replace '\.csv$', '') + '-log.csv'
}

function Write-PulseLog {
    # One row per round, one column per target (ms, empty = lost), so Excel
    # can draw it as a line chart right away. Written with a StreamWriter:
    # an 8 hour run has tens of thousands of rows.
    param($Targets, $Log, [string]$Path)
    $sep = (Get-Culture).TextInfo.ListSeparator   # same separator as -UseCulture
    $folder = Split-Path -Parent $Path
    if ($folder -and -not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    $full = $Path
    try { $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path) } catch { }
    $writer = New-Object System.IO.StreamWriter($full, $false, (New-Object System.Text.UTF8Encoding($true)))
    try {
        $head = @('"Time"')
        foreach ($t in $Targets) { $head += ('"{0} ({1})"' -f ($t.Address -replace '"', ''), $t.Label) }
        $head += '"Lost"'
        $writer.WriteLine($head -join $sep)
        $sb = New-Object System.Text.StringBuilder
        foreach ($round in $Log) {
            [void]$sb.Clear()
            [void]$sb.Append('"').Append($round.Time.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)).Append('"')
            $lost = 0
            foreach ($ms in $round.Ms) {
                [void]$sb.Append($sep)
                if ($ms -ge 0) { [void]$sb.Append($ms) } else { $lost++ }
            }
            [void]$sb.Append($sep).Append($lost)
            $writer.WriteLine($sb.ToString())
        }
    } finally {
        $writer.Dispose()
    }
}

function Write-PulseCsv {
    param($Rows, [string]$Path)
    $folder = Split-Path -Parent $Path
    if ($folder -and -not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    $encoding = 'UTF8'
    if ($PSVersionTable.PSVersion.Major -ge 6) { $encoding = 'utf8BOM' }   # BOM: Excel reads it correctly
    $Rows | Export-Csv -LiteralPath $Path -NoTypeInformation -UseCulture -Encoding $encoding
}

function Export-PulseResults {
    # Always writes the summary (one row per target) and the full log (one row
    # per round). Writes the outages to a third file when there were any.
    # Returns @{ Outages; Log } with the extra file paths ('' when not written).
    param($Targets, $Outages, [datetime]$Started, [int]$Interval, [string]$Path, $Log)

    $now = Get-Date
    $summary = foreach ($t in $Targets) {
        $st = Get-PulseTargetStats $t $now
        $status = 'ok'
        if ($t.Down) { $status = 'down at the end' }
        elseif ($t.Sent -gt 0 -and $t.Received -eq 0) { $status = 'never answered' }
        elseif ($t.Outages -gt 0) { $status = 'had outages' }
        elseif ($st.Lost -gt 0) { $status = 'some loss' }
        [pscustomobject]@{
            Start       = "{0:yyyy-MM-dd HH:mm:ss}" -f $Started
            End         = "{0:yyyy-MM-dd HH:mm:ss}" -f $now
            DurationSec = [int][math]::Round(($now - $Started).TotalSeconds)
            IntervalMs  = $Interval
            Target      = $t.Label
            Address     = $t.Address
            Sent        = $t.Sent
            Lost        = $st.Lost
            LossPct     = [math]::Round($st.Loss, 1)
            MinMs       = $st.Min
            AvgMs       = $st.Avg
            MaxMs       = $st.Max
            Outages     = $t.Outages
            DownSec     = [int][math]::Round($st.Down)
            Status      = $status
        }
    }
    Write-PulseCsv -Rows $summary -Path $Path

    $logPath = ''
    if ($null -ne $Log -and $Log.Count -gt 0) {
        $logPath = Get-PulseLogPath $Path
        Write-PulseLog -Targets $Targets -Log $Log -Path $logPath
    }

    if ($Outages.Count -eq 0) { return @{ Outages = ''; Log = $logPath } }
    $rows = foreach ($o in $Outages) {
        $up = ''
        $seconds = [math]::Round(($now - $o.Down).TotalSeconds)
        if ($null -ne $o.Up) { $up = "{0:yyyy-MM-dd HH:mm:ss}" -f $o.Up; $seconds = [math]::Round($o.Seconds) }
        [pscustomobject]@{
            Target    = $o.Label
            Address   = $o.Address
            Down      = "{0:yyyy-MM-dd HH:mm:ss}" -f $o.Down
            Up        = $up
            Seconds   = $seconds
            Diagnosis = $o.Diagnosis
        }
    }
    $outagePath = Get-PulseOutagePath $Path
    Write-PulseCsv -Rows $rows -Path $outagePath
    return @{ Outages = $outagePath; Log = $logPath }
}

function Read-PulseExportPath {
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
                $default = Get-PulseExportPath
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

# ----------------------------------------------------------------------------
# Keyboard
# ----------------------------------------------------------------------------

function Test-PulseStopKey {
    # True when q or Ctrl+C was pressed. Never blocks. (Not Esc: some
    # terminals send escape sequences of their own.)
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

function Invoke-NRPulse {
    <#
    .SYNOPSIS
        Live heartbeat of several targets, with outage log.
    .EXAMPLE
        Invoke-NRPulse -Targets auto -Duration 10m
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Targets = 'auto',

        [Parameter(Position = 1)]
        [ValidateRange(250, 60000)]
        [int]$Interval = 1000,

        [Parameter(Position = 2)]
        [string]$Duration = '0',

        [Parameter(Position = 3)]
        [ValidateRange(100, 10000)]
        [int]$Timeout = 1000,

        [Parameter(Position = 4)]
        [string]$Export = 'ask'
    )

    $limit = ConvertTo-PulseSeconds $Duration
    if ($Timeout -gt $Interval - 50) { $Timeout = [math]::Max(100, $Interval - 50) }
    $found = Get-PulseTargets $Targets
    $list = @($found.Targets)
    $limitText = ''
    if ($limit -gt 0) { $limitText = Format-PulseDuration $limit }

    # Live drawing needs a real console; otherwise print one line per round.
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

    $events = New-Object System.Collections.Generic.List[object]
    $outages = New-Object System.Collections.Generic.List[object]
    $log = New-Object System.Collections.Generic.List[object]   # per round: @{ Time; Ms = int[] }
    $started = Get-Date
    $keep = 60
    $oldCtrlC = $false
    $oldCursor = $true
    $top = 0
    $blockLines = 0

    Write-Host ''
    if (-not $live) {
        Write-Host ("  Pulse: {0}" -f (($list | ForEach-Object { "$($_.Label) $($_.Address)" }) -join ', ')) -ForegroundColor $script:Theme.Key
        if ($found.Note) { Write-Host ("  {0}" -f $found.Note) -ForegroundColor $script:Theme.Dim }
    }

    try {
        if ($keys) {
            try { $oldCtrlC = [Console]::TreatControlCAsInput; [Console]::TreatControlCAsInput = $true } catch { }
        }
        if ($live) {
            try { $oldCursor = [Console]::CursorVisible; [Console]::CursorVisible = $false } catch { }
            # Reserve room for the whole block first, so scrolling cannot move it.
            $blockLines = 3 + $list.Count + 3 + 1 + $script:EventLines
            for ($i = 0; $i -lt $blockLines; $i++) { Write-Host '' }
            $top = [math]::Max(0, [Console]::CursorTop - $blockLines)
        }

        $stop = $false
        while (-not $stop) {
            $roundStart = Get-Date
            $results = Invoke-PulseRound -Targets $list -Timeout $Timeout
            $now = Get-Date
            $log.Add(@{ Time = $now; Ms = [int[]]@($results) })
            $width = Get-PulseWidth
            $keep = Get-PulseGraphWidth $width
            for ($i = 0; $i -lt $list.Count; $i++) {
                Update-PulseTarget -Target $list[$i] -Ms $results[$i] -Targets $list -Events $events -Outages $outages -Now $now -Keep $keep
            }

            if ($live) {
                try {
                    [Console]::SetCursorPosition(0, $top)
                    [void](Write-PulseScreen -Targets $list -Events $events -Started $started -Note $found.Note -Width $width -Limit $limitText)
                } catch {
                    $live = $false   # console went away (resized very small, redirected)
                }
            } else {
                $parts = for ($i = 0; $i -lt $list.Count; $i++) {
                    $value = 'lost'
                    if ($results[$i] -eq 0) { $value = '<1 ms' }
                    elseif ($results[$i] -gt 0) { $value = "$($results[$i]) ms" }
                    "{0} {1}" -f $list[$i].Label, $value
                }
                Write-Host ("  {0:HH:mm:ss}  {1}" -f $now, ($parts -join '   ')) -ForegroundColor $script:Theme.Muted
                foreach ($e in @($events | Where-Object { $_.Time -ge $roundStart })) {
                    Write-Host ("  {0:HH:mm:ss}  {1}" -f $e.Time, $e.Text) -ForegroundColor $script:Theme.Warn
                }
            }

            if ($limit -gt 0 -and ((Get-Date) - $started).TotalSeconds -ge $limit) { break }
            # Wait for the next round, but react to q at once.
            while (((Get-Date) - $roundStart).TotalMilliseconds -lt $Interval) {
                if ($keys -and (Test-PulseStopKey)) { $stop = $true; break }
                Start-Sleep -Milliseconds 50
            }
        }
    } finally {
        if ($keys) { try { [Console]::TreatControlCAsInput = $oldCtrlC } catch { } }
        if ($live) { try { [Console]::CursorVisible = $oldCursor } catch { } }
    }

    Write-PulseSummary -Targets $list -Outages $outages -Started $started
    Write-PulseTimeline -Targets $list -Log $log -Width (Get-PulseWidth)

    # --- export -------------------------------------------------------------
    $exportValue = "$Export".Trim()
    $path = Read-PulseExportPath -Export $exportValue -Keys $keys
    if ($path) {
        if ($path -notmatch '\.csv$') { $path = "$path.csv" }
        try {
            $files = Export-PulseResults -Targets $list -Outages $outages -Started $started -Interval $Interval -Path $path -Log $log
            $full = $path
            try { $full = (Resolve-Path -LiteralPath $path).Path } catch { }
            Write-Host ("  [*] Summary ({0} targets)  {1}" -f $list.Count, $full) -ForegroundColor $script:Theme.Ok
            if ($files.Log) {
                $fullLog = $files.Log
                try { $fullLog = (Resolve-Path -LiteralPath $files.Log).Path } catch { }
                Write-Host ("  [*] Full log ({0} rounds)  {1}" -f $log.Count, $fullLog) -ForegroundColor $script:Theme.Ok
            }
            if ($files.Outages) {
                $fullOut = $files.Outages
                try { $fullOut = (Resolve-Path -LiteralPath $files.Outages).Path } catch { }
                Write-Host ("  [*] Outages ({0})  {1}" -f $outages.Count, $fullOut) -ForegroundColor $script:Theme.Ok
            }
        } catch {
            Write-Host ("  [x] Could not write the CSV: {0}" -f $_.Exception.Message) -ForegroundColor $script:Theme.Fire
        }
    }
    Write-Host ''
}

Export-ModuleMember -Function 'Invoke-NRPulse'
