# NetRing module: Dig
# dig for Windows, with the whole path of a DNS request made visible:
#
#   stub resolver   this PC: hosts file, DNS cache, which server it asks
#   forwarder       your DNS server, when it passes questions on (router, firewall)
#   resolver        the server that really walks the DNS tree for you
#   root            one of the 13 root servers: "ask the .be servers"
#   TLD             the servers of .be, .com, ...: "ask google.be's servers"
#   authoritative   the name server that owns the name and gives the answer
#
# NetRing speaks the DNS protocol itself (UDP, TCP when the answer is too big),
# so it can ask every server on the way exactly what a resolver would ask.
#
# Works on Windows PowerShell 5.1 and PowerShell 7.
# This file only contains ASCII characters: symbols are built with [char].

Set-StrictMode -Version 2.0

$script:Sym = @{
    H     = [string][char]0x2500   # horizontal line
    Arrow = [string][char]0x2192   # arrow right
    Dot   = [string][char]0x00B7   # middle dot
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
    Data  = 'Cyan'
}

$script:Timeout = 2500        # ms per question
$script:MaxSteps = 20         # questions in one walk, protects against loops
$script:MaxCnames = 6         # CNAMEs followed in one walk

# The 13 root servers (IPv4) and who runs them. Tests may replace this list.
$script:RootHints = @(
    @{ Name = 'a.root-servers.net'; Ip = '198.41.0.4';     Operator = 'Verisign' }
    @{ Name = 'b.root-servers.net'; Ip = '170.247.170.2';  Operator = 'USC-ISI' }
    @{ Name = 'c.root-servers.net'; Ip = '192.33.4.12';    Operator = 'Cogent' }
    @{ Name = 'd.root-servers.net'; Ip = '199.7.91.13';    Operator = 'University of Maryland' }
    @{ Name = 'e.root-servers.net'; Ip = '192.203.230.10'; Operator = 'NASA' }
    @{ Name = 'f.root-servers.net'; Ip = '192.5.5.241';    Operator = 'ISC' }
    @{ Name = 'g.root-servers.net'; Ip = '192.112.36.4';   Operator = 'US DoD' }
    @{ Name = 'h.root-servers.net'; Ip = '198.97.190.53';  Operator = 'US Army Research Lab' }
    @{ Name = 'i.root-servers.net'; Ip = '192.36.148.17';  Operator = 'Netnod' }
    @{ Name = 'j.root-servers.net'; Ip = '192.58.128.30';  Operator = 'Verisign' }
    @{ Name = 'k.root-servers.net'; Ip = '193.0.14.129';   Operator = 'RIPE NCC' }
    @{ Name = 'l.root-servers.net'; Ip = '199.7.83.42';    Operator = 'ICANN' }
    @{ Name = 'm.root-servers.net'; Ip = '202.12.27.33';   Operator = 'WIDE Project' }
)

# Google's name server answers "o-o.myaddr.l.google.com TXT" with the address
# of whoever asks. Asked through your DNS server, that reveals the resolver
# that really goes out to the internet; asked directly, your own public address.
$script:Whoami = @{ Name = 'o-o.myaddr.l.google.com'; Server = '216.239.32.10' }

$script:Types = [ordered]@{
    A = 1; NS = 2; CNAME = 5; SOA = 6; PTR = 12; MX = 15; TXT = 16; AAAA = 28; SRV = 33
    DS = 43; RRSIG = 46; NSEC = 47; DNSKEY = 48; NSEC3 = 50; HTTPS = 65; CAA = 257; OPT = 41; ANY = 255
}
$script:Rcodes = @{ 0 = 'NOERROR'; 1 = 'FORMERR'; 2 = 'SERVFAIL'; 3 = 'NXDOMAIN'; 4 = 'NOTIMP'; 5 = 'REFUSED' }

# Who runs a resolver, by the end of its reverse name or by its address range.
$script:ResolverOwners = [ordered]@{
    'Cloudflare' = @('cloudflare.com', 'cloudflare.net', 'one.one.one.one')
    'Google'     = @('google.com', '1e100.net', 'dns.google')
    'Quad9'      = @('quad9.net', 'pch.net')
    'Cisco OpenDNS' = @('opendns.com', 'umbrella.com')
    'Telenet'    = @('telenet.be', 'telenet-ops.be')
    'Proximus'   = @('proximus.be', 'skynet.be', 'belgacom.be')
    'Orange'     = @('orange.be', 'mobistar.be')
    'Fortinet'   = @('fortinet.net', 'fortinet.com', 'fortiguard.com')
}
$script:ResolverRanges = @(
    @('Cloudflare', '172.64.0.0', 13), @('Cloudflare', '162.158.0.0', 15), @('Cloudflare', '104.16.0.0', 13)
    @('Cloudflare', '108.162.192.0', 18), @('Cloudflare', '141.101.64.0', 18), @('Cloudflare', '1.1.1.0', 24), @('Cloudflare', '1.0.0.0', 24)
    @('Google', '172.217.0.0', 16), @('Google', '172.253.0.0', 16), @('Google', '74.125.0.0', 16), @('Google', '173.194.0.0', 16), @('Google', '8.8.8.0', 24), @('Google', '8.8.4.0', 24)
    @('Quad9', '9.9.9.0', 24), @('Quad9', '149.112.112.0', 24)
    , @('Cisco OpenDNS', '208.67.216.0', 21)   # leading comma: a single row must stay one array
)

# ----------------------------------------------------------------------------
# DNS wire format
# ----------------------------------------------------------------------------

function ConvertTo-DigAsciiName {
    # Names with accents (IDN) become their xn-- form, like browsers do.
    param([string]$Name)
    $Name = $Name.Trim().TrimEnd('.')
    if (-not $Name) { return '.' }
    if ($Name -match '[^\x00-\x7F]') {
        try { $Name = (New-Object System.Globalization.IdnMapping).GetAscii($Name) } catch { }
    }
    return $Name.ToLowerInvariant() + '.'
}

function Get-DigTypeNumber {
    param([string]$Type)
    $t = $Type.ToUpperInvariant()
    if ($script:Types.Contains($t)) { return [int]$script:Types[$t] }
    if ($t -match '^TYPE(\d+)$') { return [int]$Matches[1] }
    throw "Unknown record type '$Type'. Use for example A, AAAA, MX, NS, TXT, CNAME, SOA, PTR, SRV, CAA."
}

function Get-DigTypeName {
    param([int]$Number)
    foreach ($k in $script:Types.Keys) { if ($script:Types[$k] -eq $Number) { return $k } }
    return "TYPE$Number"
}

function New-DigQuery {
    # Builds a DNS question. $Recurse = RD flag ("please find it for me").
    # With EDNS the packet says it accepts answers up to 1232 bytes over UDP.
    param([string]$Name, [int]$Type, [bool]$Recurse, [bool]$Edns, [int]$Id)
    $b = New-Object System.Collections.Generic.List[byte]
    $b.Add([byte](($Id -shr 8) -band 0xFF)); $b.Add([byte]($Id -band 0xFF))
    $flags = 0
    if ($Recurse) { $flags = 0x0100 }
    $b.Add([byte](($flags -shr 8) -band 0xFF)); $b.Add([byte]($flags -band 0xFF))
    $arcount = 0
    if ($Edns) { $arcount = 1 }
    foreach ($v in @(1, 0, 0, $arcount)) { $b.Add([byte](($v -shr 8) -band 0xFF)); $b.Add([byte]($v -band 0xFF)) }
    foreach ($label in ($Name.TrimEnd('.').Split('.'))) {
        if (-not $label) { continue }
        $bytes = [System.Text.Encoding]::ASCII.GetBytes($label)
        if ($bytes.Length -gt 63) { throw "The label '$label' is longer than 63 characters." }
        $b.Add([byte]$bytes.Length); $b.AddRange([byte[]]$bytes)
    }
    $b.Add([byte]0)
    foreach ($v in @($Type, 1)) { $b.Add([byte](($v -shr 8) -band 0xFF)); $b.Add([byte]($v -band 0xFF)) }
    if ($Edns) {
        # OPT record: root name, type 41, class = UDP size 1232, TTL 0, no data
        $b.AddRange([byte[]]@(0, 0, 41, 0x04, 0xD0, 0, 0, 0, 0, 0, 0))
    }
    return , $b.ToArray()
}

function Read-DigU16 { param([byte[]]$B, [int]$O) return ([int]$B[$O] * 256 + [int]$B[$O + 1]) }
function Read-DigU32 { param([byte[]]$B, [int]$O) return ([long]$B[$O] * 16777216 + [long]$B[$O + 1] * 65536 + [long]$B[$O + 2] * 256 + [long]$B[$O + 3]) }

function Read-DigName {
    # Reads a (possibly compressed) name. Returns @(name, next offset).
    param([byte[]]$B, [int]$O)
    $labels = New-Object System.Collections.Generic.List[string]
    $next = -1
    $jumps = 0
    while ($true) {
        if ($O -ge $B.Length) { throw 'Name runs past the end of the packet.' }
        $len = [int]$B[$O]
        if ($len -eq 0) { $O++; break }
        if (($len -band 0xC0) -eq 0xC0) {
            if ($next -lt 0) { $next = $O + 2 }
            $O = (($len -band 0x3F) * 256) + [int]$B[$O + 1]
            $jumps++
            if ($jumps -gt 64) { throw 'Name compression loop.' }
            continue
        }
        $labels.Add([System.Text.Encoding]::ASCII.GetString($B, $O + 1, $len))
        $O += 1 + $len
    }
    if ($next -lt 0) { $next = $O }
    $name = ($labels -join '.') + '.'
    if ($labels.Count -eq 0) { $name = '.' }
    return @($name, $next)
}

function ConvertFrom-DigRdata {
    # Record data as text in dig's notation. Also returns a useful raw value
    # (the address for A/AAAA, the target name for NS/CNAME/PTR/MX).
    param([byte[]]$B, [int]$O, [int]$Length, [int]$Type)
    $end = $O + $Length
    $text = ''; $value = ''
    switch ($Type) {
        1 { $value = '{0}.{1}.{2}.{3}' -f $B[$O], $B[$O + 1], $B[$O + 2], $B[$O + 3]; $text = $value }
        28 {
            $bytes = New-Object byte[] 16
            [Array]::Copy($B, $O, $bytes, 0, 16)
            $value = (New-Object System.Net.IPAddress (, $bytes)).ToString(); $text = $value
        }
        { $_ -in @(2, 5, 12) } { $value = (Read-DigName $B $O)[0]; $text = $value }
        15 { $value = (Read-DigName $B ($O + 2))[0]; $text = '{0} {1}' -f (Read-DigU16 $B $O), $value }
        16 {
            $parts = @()
            $p = $O
            while ($p -lt $end) {
                $l = [int]$B[$p]
                $parts += ('"{0}"' -f ([System.Text.Encoding]::UTF8.GetString($B, $p + 1, $l) -replace '"', '\"'))
                $p += 1 + $l
            }
            $text = $parts -join ' '
            $value = ($parts | ForEach-Object { $_.Trim('"') }) -join ''
        }
        6 {
            $m = Read-DigName $B $O
            $r = Read-DigName $B $m[1]
            $p = $r[1]
            $text = '{0} {1} {2} {3} {4} {5} {6}' -f $m[0], $r[0], (Read-DigU32 $B $p), (Read-DigU32 $B ($p + 4)), (Read-DigU32 $B ($p + 8)), (Read-DigU32 $B ($p + 12)), (Read-DigU32 $B ($p + 16))
            $value = $m[0]
        }
        33 {
            $value = (Read-DigName $B ($O + 6))[0]
            $text = '{0} {1} {2} {3}' -f (Read-DigU16 $B $O), (Read-DigU16 $B ($O + 2)), (Read-DigU16 $B ($O + 4)), $value
        }
        257 {
            $tagLen = [int]$B[$O + 1]
            $tag = [System.Text.Encoding]::ASCII.GetString($B, $O + 2, $tagLen)
            $val = [System.Text.Encoding]::UTF8.GetString($B, $O + 2 + $tagLen, $Length - 2 - $tagLen)
            $text = '{0} {1} "{2}"' -f $B[$O], $tag, $val
        }
        43 {
            $digest = -join ($B[($O + 4)..($end - 1)] | ForEach-Object { $_.ToString('X2') })
            $text = '{0} {1} {2} {3}' -f (Read-DigU16 $B $O), $B[$O + 2], $B[$O + 3], $digest
        }
        48 {
            $key = [Convert]::ToBase64String($B, $O + 4, $Length - 4)
            if ($key.Length -gt 40) { $key = $key.Substring(0, 40) + '...' }
            $text = '{0} {1} {2} {3}' -f (Read-DigU16 $B $O), $B[$O + 2], $B[$O + 3], $key
        }
        default {
            $hex = ''
            if ($Length -gt 0) { $hex = -join ($B[$O..($end - 1)] | ForEach-Object { $_.ToString('X2') }) }
            if ($hex.Length -gt 60) { $hex = $hex.Substring(0, 60) + '...' }
            $text = '\# {0} {1}' -f $Length, $hex
        }
    }
    return @($text, $value)
}

function ConvertFrom-DigPacket {
    # Parses a DNS answer into header flags and the four sections.
    param([byte[]]$B)
    if ($B.Length -lt 12) { throw 'Answer is shorter than a DNS header.' }
    $flags = Read-DigU16 $B 2
    $msg = @{
        Id = Read-DigU16 $B 0
        Qr = [bool]($flags -band 0x8000); Aa = [bool]($flags -band 0x0400); Tc = [bool]($flags -band 0x0200)
        Rd = [bool]($flags -band 0x0100); Ra = [bool]($flags -band 0x0080); Ad = [bool]($flags -band 0x0020); Cd = [bool]($flags -band 0x0010)
        Rcode = $flags -band 0x000F
        Question = @(); Answer = @(); Authority = @(); Additional = @()
        Size = $B.Length; Edns = $false; Ede = @()
    }
    $qd = Read-DigU16 $B 4; $an = Read-DigU16 $B 6; $ns = Read-DigU16 $B 8; $ar = Read-DigU16 $B 10
    $o = 12
    for ($i = 0; $i -lt $qd; $i++) {
        $n = Read-DigName $B $o
        $o = $n[1]
        $msg.Question += , @{ Name = $n[0]; Type = Get-DigTypeName (Read-DigU16 $B $o) }
        $o += 4
    }
    foreach ($section in @(@('Answer', $an), @('Authority', $ns), @('Additional', $ar))) {
        $list = @()
        for ($i = 0; $i -lt $section[1]; $i++) {
            $n = Read-DigName $B $o
            $o = $n[1]
            $type = Read-DigU16 $B $o
            $class = Read-DigU16 $B ($o + 2)
            $ttl = Read-DigU32 $B ($o + 4)
            $len = Read-DigU16 $B ($o + 8)
            $o += 10
            if ($o + $len -gt $B.Length) { throw 'Record runs past the end of the packet.' }
            if ($type -eq 41) {
                # OPT: not a real record. Its options may hold an Extended DNS Error (code 15).
                $msg.Edns = $true
                $p = $o
                while ($p + 4 -le $o + $len) {
                    $code = Read-DigU16 $B $p
                    $olen = Read-DigU16 $B ($p + 2)
                    if ($code -eq 15 -and $olen -ge 2 -and $p + 4 + $olen -le $o + $len) {
                        $etext = ''
                        if ($olen -gt 2) { $etext = [System.Text.Encoding]::UTF8.GetString($B, $p + 6, $olen - 2) }
                        $msg.Ede += , @{ Code = (Read-DigU16 $B ($p + 4)); Text = $etext }
                    }
                    $p += 4 + $olen
                }
                $o += $len
                continue
            }
            $data = ConvertFrom-DigRdata $B $o $len $type
            $o += $len
            $list += , @{ Name = $n[0]; Type = Get-DigTypeName $type; Class = $class; Ttl = $ttl; Data = $data[0]; Value = $data[1] }
        }
        $msg[$section[0]] = $list
    }
    return $msg
}

# ----------------------------------------------------------------------------
# Asking a server
# ----------------------------------------------------------------------------

function Invoke-DigTransport {
    # Sends one packet over UDP or TCP and returns the raw answer bytes.
    param([string]$Server, [byte[]]$Packet, [bool]$Tcp, [int]$Timeout, [int]$Port = 53)
    $ip = [System.Net.IPAddress]::Parse($Server)
    if (-not $Tcp) {
        $udp = New-Object System.Net.Sockets.UdpClient($ip.AddressFamily)
        try {
            $udp.Client.ReceiveTimeout = $Timeout
            $udp.Connect($ip, $Port)
            [void]$udp.Send($Packet, $Packet.Length)
            $ep = New-Object System.Net.IPEndPoint($ip, 0)
            $want = [int]$Packet[0] * 256 + [int]$Packet[1]
            $deadline = (Get-Date).AddMilliseconds($Timeout)
            while ($true) {
                $answer = $udp.Receive([ref]$ep)
                # Ignore stray packets with another ID (late answers to an earlier question).
                if ($answer.Length -ge 2 -and ([int]$answer[0] * 256 + [int]$answer[1]) -eq $want) { return , $answer }
                if ((Get-Date) -gt $deadline) { throw 'timeout' }
            }
        } finally {
            $udp.Dispose()
        }
    }
    $client = New-Object System.Net.Sockets.TcpClient($ip.AddressFamily)
    try {
        $connect = $client.BeginConnect($ip, $Port, $null, $null)
        if (-not $connect.AsyncWaitHandle.WaitOne($Timeout)) { throw 'timeout' }
        $client.EndConnect($connect)
        $stream = $client.GetStream()
        $stream.ReadTimeout = $Timeout
        $prefix = [byte[]]@([byte](($Packet.Length -shr 8) -band 0xFF), [byte]($Packet.Length -band 0xFF))
        $stream.Write($prefix, 0, 2)
        $stream.Write($Packet, 0, $Packet.Length)
        $head = New-Object byte[] 2
        $got = 0
        while ($got -lt 2) { $n = $stream.Read($head, $got, 2 - $got); if ($n -le 0) { throw 'connection closed' }; $got += $n }
        $len = [int]$head[0] * 256 + [int]$head[1]
        $answer = New-Object byte[] $len
        $got = 0
        while ($got -lt $len) { $n = $stream.Read($answer, $got, $len - $got); if ($n -le 0) { throw 'connection closed' }; $got += $n }
        return , $answer
    } finally {
        $client.Dispose()
    }
}

function Send-DigQuery {
    # Asks one server one question. Never throws: returns
    # @{ Ok; Error; Ms; Msg; Transport; Server; Name; Type }.
    param([string]$Server, [string]$Name, [string]$Type, [bool]$Recurse, [int]$Timeout = $script:Timeout)

    $result = @{ Ok = $false; Error = ''; Ms = 0; Msg = $null; Transport = 'UDP'; Server = $Server; Name = $Name; Type = $Type; Sent = 0 }
    $typeNumber = Get-DigTypeNumber $Type
    $edns = $true
    $tcp = $false
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        $id = Get-Random -Minimum 1 -Maximum 65535
        $packet = New-DigQuery -Name $Name -Type $typeNumber -Recurse $Recurse -Edns $edns -Id $id
        $result.Sent = $packet.Length
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $bytes = Invoke-DigTransport -Server $Server -Packet $packet -Tcp $tcp -Timeout $Timeout
            $watch.Stop()
            $msg = ConvertFrom-DigPacket $bytes
        } catch {
            $watch.Stop()
            $text = $_.Exception.Message
            if ($_.Exception.InnerException) { $text = $_.Exception.InnerException.Message }
            if ($text -match 'timeout|timed out|did not properly respond|period of time') { $text = 'no answer (timeout)' }
            elseif ($text -match 'refused|forcibly closed|actively refused') { $text = 'connection refused' }
            $result.Error = $text
            $result.Ms = [int]$watch.ElapsedMilliseconds
            return $result
        }
        $result.Ms = [int]$watch.ElapsedMilliseconds
        if ($msg.Tc -and -not $tcp) { $tcp = $true; $result.Transport = 'TCP'; continue }   # too big for UDP
        if ($msg.Rcode -eq 1 -and $edns) { $edns = $false; continue }                   # old server: no EDNS
        $result.Ok = $true
        $result.Msg = $msg
        return $result
    }
    $result.Error = 'no usable answer'
    return $result
}

# ----------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------

function Test-DigIp {
    param([string]$Text)
    $ip = $null
    return [System.Net.IPAddress]::TryParse($Text, [ref]$ip)
}

function Get-DigReverseName {
    # 8.8.4.4 -> 4.4.8.8.in-addr.arpa.   2001:db8::1 -> 1.0.0...ip6.arpa.
    param([string]$Address)
    $ip = [System.Net.IPAddress]::Parse($Address)
    $bytes = $ip.GetAddressBytes()
    if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
        [Array]::Reverse($bytes)
        return (($bytes | ForEach-Object { $_.ToString() }) -join '.') + '.in-addr.arpa.'
    }
    $nibbles = foreach ($b in $bytes) { '{0:x}' -f ($b -shr 4); '{0:x}' -f ($b -band 0x0F) }
    [Array]::Reverse($nibbles)
    return ($nibbles -join '.') + '.ip6.arpa.'
}

function Test-DigPrivate {
    param([string]$Address)
    $ip = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$ip)) { return $false }
    if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
        $t = $ip.ToString().ToLowerInvariant()
        return ($t.StartsWith('fe80') -or $t.StartsWith('fc') -or $t.StartsWith('fd') -or $t -eq '::1')
    }
    $b = $ip.GetAddressBytes()
    return ($b[0] -eq 10 -or $b[0] -eq 127 -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168) -or ($b[0] -eq 169 -and $b[1] -eq 254) -or ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127))
}

function Test-DigInRange {
    param([string]$Address, [string]$Network, [int]$Bits)
    $a = $null; $n = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$a)) { return $false }
    if ($a.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { return $false }
    $n = [System.Net.IPAddress]::Parse($Network)
    $ab = $a.GetAddressBytes(); $nb = $n.GetAddressBytes()
    $av = ([long]$ab[0] -shl 24) + ([long]$ab[1] -shl 16) + ([long]$ab[2] -shl 8) + [long]$ab[3]
    $nv = ([long]$nb[0] -shl 24) + ([long]$nb[1] -shl 16) + ([long]$nb[2] -shl 8) + [long]$nb[3]
    $mask = ([long]0xFFFFFFFF -shl (32 - $Bits)) -band 0xFFFFFFFF
    return (($av -band $mask) -eq ($nv -band $mask))
}

function Get-DigResolverOwner {
    # Who runs a resolver: from its reverse name, else from known ranges.
    param([string]$Address, [string]$ReverseName)
    if ($ReverseName) {
        $n = $ReverseName.ToLowerInvariant().TrimEnd('.')
        foreach ($owner in $script:ResolverOwners.Keys) {
            foreach ($suffix in $script:ResolverOwners[$owner]) {
                if ($n -eq $suffix -or $n.EndsWith('.' + $suffix)) { return $owner }
            }
        }
    }
    foreach ($r in $script:ResolverRanges) {
        if (Test-DigInRange $Address $r[1] $r[2]) { return $r[0] }
    }
    if ($ReverseName) {
        $parts = $ReverseName.TrimEnd('.').Split('.')
        if ($parts.Count -ge 2) { return ($parts[$parts.Count - 2] + '.' + $parts[$parts.Count - 1]) }
    }
    return ''
}

function Get-DigZoneLabel {
    # '.' -> Root, 'be.' -> TLD .be, 'google.be.' -> Domain google.be
    param([string]$Zone)
    if ($Zone -eq '.') { return 'Root' }
    $labels = $Zone.TrimEnd('.').Split('.')
    if ($labels.Count -eq 1) { return ('TLD .{0}' -f $labels[0]) }
    return ('Zone {0}' -f $Zone.TrimEnd('.'))
}

function Format-DigTtl {
    # 14400 -> '14400 s (4 h)'   300 -> '300 s (5 min)'   86400 -> '86400 s (1 day)'
    param([long]$Seconds)
    $human = ''
    if ($Seconds -ge 86400 -and $Seconds % 86400 -eq 0) { $d = $Seconds / 86400; $human = '{0} day' -f $d; if ($d -ne 1) { $human += 's' } }
    elseif ($Seconds -ge 3600 -and $Seconds % 3600 -eq 0) { $human = '{0} h' -f ($Seconds / 3600) }
    elseif ($Seconds -ge 3600) { $human = '{0} h {1} min' -f [math]::Floor($Seconds / 3600), [math]::Floor(($Seconds % 3600) / 60) }
    elseif ($Seconds -ge 60 -and $Seconds % 60 -eq 0) { $human = '{0} min' -f ($Seconds / 60) }
    elseif ($Seconds -ge 60) { $human = '{0} min {1} s' -f [math]::Floor($Seconds / 60), ($Seconds % 60) }
    if ($human) { return ('{0} s ({1})' -f $Seconds, $human) }
    return ('{0} s' -f $Seconds)
}

function Format-DigAnswer {
    # One answer in the path: 'name  TYPE  data   TTL 14400 s (4 h)'
    param($R)
    return ('{0}  {1}  {2}   TTL {3}' -f $R.Name, $R.Type, $R.Data, (Format-DigTtl $R.Ttl))
}

function Format-DigRecord {
    # One record in dig's column layout.
    param($R, [int]$NameWidth = 24)
    $cls = 'IN'
    if ($R.Class -ne 1) { $cls = "CLASS$($R.Class)" }
    return ('{0} {1,7}  {2,-3} {3,-6} {4}' -f $R.Name.PadRight($NameWidth), $R.Ttl, $cls, $R.Type, $R.Data)
}

function Get-DigLocalAdapter {
    # The adapter that carries the internet traffic, with its DNS servers.
    # A UDP "connect" to 8.8.8.8 sends no packet but makes the OS pick the route.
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
    $fallback = $null
    foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($nic.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
        if ($nic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
        try {
            $props = $nic.GetIPProperties()
            $dns = @($props.DnsAddresses | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.ToString() })
            $dns6 = @($props.DnsAddresses | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6 -and -not $_.IsIPv6SiteLocal } | ForEach-Object { $_.ToString() })
            $info = @{ Name = $nic.Name; Dns = @($dns + $dns6); Local = $local }
            foreach ($u in $props.UnicastAddresses) {
                if ($local -and $u.Address.ToString() -eq $local) { return $info }
            }
            if (-not $fallback -and $info.Dns.Count -gt 0) { $fallback = $info }
        } catch { }
    }
    if ($fallback) { return $fallback }
    return @{ Name = ''; Dns = @(); Local = $local }
}

# ----------------------------------------------------------------------------
# The steps of the path
# ----------------------------------------------------------------------------

function Get-DigStub {
    # What this PC does before any packet leaves: hosts file and DNS cache.
    param([string]$Name, [string]$Type)
    $plain = $Name.TrimEnd('.')
    $stub = @{ Hosts = @(); Cache = @(); CacheChecked = $false; HostsFile = '' }

    $hostsFile = '/etc/hosts'
    if ($env:SystemRoot) { $hostsFile = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts' }
    $stub.HostsFile = $hostsFile
    if ($Type -in @('A', 'AAAA') -and (Test-Path -LiteralPath $hostsFile)) {
        try {
            foreach ($line in (Get-Content -LiteralPath $hostsFile -ErrorAction Stop)) {
                $l = ($line -replace '#.*$', '').Trim()
                if (-not $l) { continue }
                $parts = @($l -split '\s+')
                if ($parts.Count -lt 2) { continue }
                for ($i = 1; $i -lt $parts.Count; $i++) {
                    if ($parts[$i] -ieq $plain) { $stub.Hosts += $parts[0] }
                }
            }
        } catch { }
    }

    if (Get-Command -Name Get-DnsClientCache -ErrorAction SilentlyContinue) {
        $stub.CacheChecked = $true
        try {
            foreach ($e in @(Get-DnsClientCache -Entry $plain -ErrorAction SilentlyContinue)) {
                $t = Get-DigTypeName ([int]$e.Type)
                if ($t -ne $Type -and $t -ne 'CNAME') { continue }
                $stub.Cache += , @{ Type = $t; Data = [string]$e.Data; Ttl = [int]$e.TimeToLive }
            }
        } catch { }
    }
    return $stub
}

function Get-DigPublicAddress {
    # Your public IPv4 address, asked over HTTPS. Empty when it fails.
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    foreach ($url in @('https://api.ipify.org', 'https://ipv4.icanhazip.com')) {
        try {
            $text = [string](Invoke-RestMethod -Uri $url -TimeoutSec 4 -UseBasicParsing -ErrorAction Stop)
            $text = $text.Trim()
            if (Test-DigIp $text) { return $text }
        } catch { }
    }
    return ''
}

function Get-DigResolverRole {
    # Finds out what your DNS server is: a forwarder (passes questions on),
    # a resolver that walks the tree itself, or a public resolver.
    # Uses Google's "whoami" name: asked through your DNS server it shows the
    # address that really went out; asked directly it shows your own address.
    param([string]$Server)

    $role = @{ Egress = ''; Public = ''; PublicVia = ''; Subnet = ''; Kind = 'unknown'; Owner = ''; Reverse = ''; Note = '' }
    $via = Send-DigQuery -Server $Server -Name $script:Whoami.Name -Type 'TXT' -Recurse $true -Timeout 3000
    if ($via.Ok -and $via.Msg.Answer.Count -gt 0) {
        foreach ($r in $via.Msg.Answer) {
            if ($r.Type -ne 'TXT') { continue }
            if ($r.Value -match '^edns0-client-subnet\s+(\S+)') { $role.Subnet = $Matches[1] }
            elseif (Test-DigIp $r.Value) { if (-not $role.Egress) { $role.Egress = $r.Value } }
        }
    }
    $direct = Send-DigQuery -Server $script:Whoami.Server -Name $script:Whoami.Name -Type 'TXT' -Recurse $false -Timeout 3000
    if ($direct.Ok) {
        foreach ($r in $direct.Msg.Answer) { if ($r.Type -eq 'TXT' -and (Test-DigIp $r.Value)) { $role.Public = $r.Value; $role.PublicVia = 'DNS'; break } }
    }
    if (-not $role.Public) {
        # A firewall often only lets DNS through to your own DNS server. Then
        # ask your public address over HTTPS, which is usually allowed.
        $role.Public = Get-DigPublicAddress
        if ($role.Public) { $role.PublicVia = 'HTTPS' }
    }

    if (-not $role.Egress) {
        $role.Note = 'Could not find out where your DNS server sends its questions (the whoami question got no answer).'
        if (-not (Test-DigPrivate $Server)) { $role.Kind = 'resolver' }
        return $role
    }
    $ptr = Send-DigQuery -Server $Server -Name (Get-DigReverseName $role.Egress) -Type 'PTR' -Recurse $true -Timeout 2000
    if ($ptr.Ok) { foreach ($r in $ptr.Msg.Answer) { if ($r.Type -eq 'PTR') { $role.Reverse = $r.Value; break } } }
    $role.Owner = Get-DigResolverOwner $role.Egress $role.Reverse

    if (-not (Test-DigPrivate $Server)) {
        $role.Kind = 'resolver'          # a public resolver such as 1.1.1.1; Egress = its outgoing address
    } elseif ($role.Public -and $role.Egress -eq $role.Public) {
        $role.Kind = 'self'              # your own DNS server walks the tree itself
    } elseif ($role.Public) {
        $role.Kind = 'forwarder'         # your DNS server passes the question to the resolver at Egress
    } else {
        $role.Kind = 'egress'            # we know where it goes out, but not if that is your own address
    }
    return $role
}

function Get-DigGlue {
    # Addresses of the name servers from the additional section ("glue").
    param($Msg)
    $glue = @{}
    foreach ($r in $Msg.Additional) {
        if ($r.Type -eq 'A') {
            $k = $r.Name.ToLowerInvariant()
            if (-not $glue.ContainsKey($k)) { $glue[$k] = @() }
            $glue[$k] += $r.Value
        }
    }
    return $glue
}

function Resolve-DigServerName {
    # Address of a name server without glue, asked through your own DNS server.
    param([string]$Name, [string]$Helper)
    if (-not $Helper) { return '' }
    $q = Send-DigQuery -Server $Helper -Name $Name -Type 'A' -Recurse $true -Timeout 3000
    if ($q.Ok) { foreach ($r in $q.Msg.Answer) { if ($r.Type -eq 'A') { return $r.Value } } }
    return ''
}

function Invoke-DigWalk {
    # Does what a resolver does: start at a root server and follow the
    # referrals down to the authoritative server. Follows CNAMEs by starting
    # again at the root. Returns @{ Steps; Final; Error; Intercepted }.
    param([string]$Name, [string]$Type, [string]$Helper)

    $walk = @{ Steps = @(); Final = $null; Error = ''; Intercepted = $false; Answer = @(); Cnames = @() }
    $target = $Name
    $cnames = 0
    $count = 0
    $roots = @($script:RootHints | Sort-Object { Get-Random })

    :restart while ($true) {
        $zone = '.'
        $servers = @($roots | ForEach-Object { @{ Name = $_.Name; Ip = $_.Ip; Operator = $_.Operator } })
        while ($true) {
            if ($count -ge $script:MaxSteps) { $walk.Error = 'Too many steps: the walk stopped to avoid a loop.'; return $walk }
            # Ask the servers of this zone one by one until one answers.
            $q = $null; $server = $null; $failed = @()
            foreach ($s in ($servers | Select-Object -First 4)) {
                if (-not $s.Ip) { $s.Ip = Resolve-DigServerName $s.Name $Helper; $s.NoGlue = $true }
                if (-not $s.Ip) { $failed += ('{0}: no address found' -f $s.Name); continue }
                $count++
                $q = Send-DigQuery -Server $s.Ip -Name $target -Type $Type -Recurse $false
                $server = $s
                if ($q.Ok -and $q.Msg.Rcode -notin @(2, 5)) { break }
                $why = $q.Error
                if ($q.Ok) { $why = $script:Rcodes[[int]$q.Msg.Rcode] }
                $failed += ('{0} ({1}): {2}' -f $s.Name, $s.Ip, $why)
                $q = $null
            }
            $step = @{ Zone = $zone; Label = Get-DigZoneLabel $zone; Server = $server; Query = $q; Target = $target; Failed = $failed; Kind = ''; Referral = $null; Glue = 0 }
            if (-not $q) {
                $step.Kind = 'error'
                $walk.Steps += , $step
                $walk.Error = ('No server for {0} answered.' -f $step.Label)
                if ($zone -eq '.') { $walk.Error = 'No root server answered. A firewall probably only lets DNS through to your own DNS server.' }
                return $walk
            }
            $m = $q.Msg

            # A root server never does recursion and never answers for a normal
            # name itself. If it does, something on the network answers in its place.
            if ($zone -eq '.' -and $target -ne '.' -and ($m.Ra -or ($m.Answer.Count -gt 0 -and $Type -notin @('NS', 'SOA')) -or ($m.Rcode -eq 3 -and -not $m.Aa))) {
                $step.Kind = 'intercepted'
                $walk.Steps += , $step
                $walk.Intercepted = $true
                $walk.Error = 'The answer did not come from the real root server: DNS traffic is intercepted on your network (firewall, router or provider).'
                return $walk
            }

            $answers = @($m.Answer | Where-Object { $_.Name -ieq $target })
            $wanted = @($answers | Where-Object { $_.Type -eq $Type })
            $cname = @($answers | Where-Object { $_.Type -eq 'CNAME' })
            # A referral: name servers for a zone deeper than this one, on the way to the name.
            $nsRecords = @($m.Authority | Where-Object { $_.Type -eq 'NS' -and $_.Name.Length -gt $zone.Length -and ($target.ToLowerInvariant().EndsWith('.' + $_.Name.ToLowerInvariant()) -or $target -ieq $_.Name) })
            if ($zone -eq '.') { $nsRecords = @($m.Authority | Where-Object { $_.Type -eq 'NS' -and $_.Name -ne '.' }) }
            if ($wanted.Count -gt 0 -or $m.Rcode -eq 3 -or ($cname.Count -eq 0 -and $nsRecords.Count -eq 0)) {
                # Final answer (or "does not exist" / "no such record") from the owner.
                $step.Kind = 'answer'
                $walk.Steps += , $step
                $walk.Final = $step
                $walk.Answer = @($m.Answer)
                return $walk
            }
            if ($cname.Count -gt 0 -and $Type -ne 'CNAME') {
                $step.Kind = 'cname'
                $walk.Steps += , $step
                $walk.Cnames += , $cname[0]
                $cnames++
                if ($cnames -gt $script:MaxCnames) { $walk.Error = 'Too many CNAMEs in a row.'; return $walk }
                $target = $cname[0].Value
                continue restart
            }

            # Referral: "I don't know, ask these servers".
            $next = $nsRecords[0].Name
            $glue = Get-DigGlue $m
            $list = @()
            foreach ($ns in $nsRecords) {
                $k = $ns.Value.ToLowerInvariant()
                $ip = ''
                if ($glue.ContainsKey($k)) { $ip = $glue[$k][0] }
                $list += , @{ Name = $ns.Value; Ip = $ip; Operator = '' }
            }
            # Servers with glue first: they need no extra lookup.
            $list = @($list | Sort-Object -Property @{ Expression = { -not $_.Ip } }, @{ Expression = { $_.Name } })
            $step.Kind = 'referral'
            $step.Referral = @{ Zone = $next; Servers = $list }
            $step.Glue = @($list | Where-Object { $_.Ip }).Count
            $walk.Steps += , $step
            $zone = $next
            $servers = $list
        }
    }
}

function Get-DigKnownPath {
    # Fallback when this PC may not ask the root servers itself (firewall):
    # rebuild the chain of zones through your own DNS server. For every level
    # of the name (., be., vibo.be., ...) it asks for the NS records; a level
    # with its own NS records is a zone cut, a step on the path.
    param([string]$Name, [string]$Helper)
    $path = @()
    $labels = @($Name.TrimEnd('.').Split('.') | Where-Object { $_ })
    $zones = @('.')
    for ($i = $labels.Count - 1; $i -ge 0; $i--) { $zones += (($labels[$i..($labels.Count - 1)]) -join '.') + '.' }
    foreach ($z in $zones) {
        if ($z -eq '.') {
            $roots = @($script:RootHints | ForEach-Object { @{ Name = $_.Name + '.'; Ip = $_.Ip; Operator = $_.Operator } })
            $path += , @{ Zone = '.'; Servers = $roots; Ms = 0 }
            continue
        }
        $q = Send-DigQuery -Server $Helper -Name $z -Type 'NS' -Recurse $true -Timeout 3000
        if (-not $q.Ok) { continue }
        $ns = @($q.Msg.Answer | Where-Object { $_.Type -eq 'NS' -and $_.Name -ieq $z })
        if ($ns.Count -eq 0) { continue }      # no zone of its own at this level
        $servers = @($ns | Sort-Object -Property Value | ForEach-Object { @{ Name = $_.Value; Ip = ''; Operator = '' } })
        $servers[0].Ip = Resolve-DigServerName $servers[0].Name $Helper
        $path += , @{ Zone = $z; Servers = $servers; Ms = $q.Ms }
    }
    return , $path
}

# ----------------------------------------------------------------------------
# Compare: the same question to several resolvers at once
# ----------------------------------------------------------------------------

# Public resolvers in the comparison. Add or remove rows here.
$script:PublicResolvers = @(
    @{ Name = 'Google';        Ip = '8.8.8.8' }
    @{ Name = 'Cloudflare';    Ip = '1.1.1.1' }
    @{ Name = 'Quad9';         Ip = '9.9.9.9' }
    @{ Name = 'Cisco OpenDNS'; Ip = '208.67.222.222' }
)

# Extended DNS Errors (RFC 8914): the reason a resolver gives with its answer.
$script:EdeNames = @{
    0 = 'Other'; 3 = 'Stale Answer'; 4 = 'Forged Answer'; 6 = 'DNSSEC Bogus'; 9 = 'DNSKEY Missing'
    13 = 'Cached Error'; 15 = 'Blocked'; 16 = 'Censored'; 17 = 'Filtered'; 18 = 'Prohibited'
    20 = 'Not Authoritative'; 22 = 'No Reachable Authority'; 23 = 'Network Error'
}

function Format-DigEde {
    param($Ede)
    $name = $script:EdeNames[[int]$Ede.Code]
    if (-not $name) { $name = 'code {0}' -f $Ede.Code }
    $text = 'EDE {0} {1}' -f $Ede.Code, $name
    if ($Ede.Text) { $text += (': {0}' -f $Ede.Text) }
    return $text
}

function Get-DigErrorText {
    # Short, readable text for a network error. 'refused' means someone
    # answered "no" (port closed or a firewall with Reject); 'timeout' means
    # nobody answered (a firewall with Drop, or the packet got lost).
    param($ErrorRecord)
    $text = $ErrorRecord.Exception.Message
    if ($ErrorRecord.Exception.InnerException) { $text = $ErrorRecord.Exception.InnerException.Message }
    if ($text -match 'timeout|timed out|did not properly respond|period of time') { return 'no answer (timeout)' }
    if ($text -match 'refused|forcibly closed|actively refused|reset') { return 'refused' }
    if ($text -match 'unreachable') { return 'network unreachable' }
    return $text
}

function Invoke-DigParallel {
    # Sends the same question to several servers at the same time over UDP
    # and collects the answers as they arrive. Results come back in the same
    # order as the targets, in the shape of Send-DigQuery.
    param($Targets, [string]$Name, [string]$Type, [int]$Timeout = $script:Timeout, [int]$Port = 53)

    $typeNumber = Get-DigTypeNumber $Type
    $jobs = @()
    foreach ($t in $Targets) {
        $r = @{ Ok = $false; Error = ''; Ms = 0; Msg = $null; Transport = 'UDP'; Server = $t.Server; Name = $Name; Type = $Type; Sent = 0 }
        $job = @{ Target = $t; Result = $r; Udp = $null; Watch = $null; Id = 0; Ip = $null; Done = $false }
        try {
            $ip = [System.Net.IPAddress]::Parse($t.Server)
            $id = Get-Random -Minimum 1 -Maximum 65535
            $packet = New-DigQuery -Name $Name -Type $typeNumber -Recurse ([bool]$t.Recurse) -Edns $true -Id $id
            $udp = New-Object System.Net.Sockets.UdpClient($ip.AddressFamily)
            $job.Udp = $udp; $job.Id = $id; $job.Ip = $ip
            $udp.Connect($ip, $Port)
            $job.Watch = [System.Diagnostics.Stopwatch]::StartNew()
            [void]$udp.Send($packet, $packet.Length)
            $r.Sent = $packet.Length
        } catch {
            $r.Error = Get-DigErrorText $_
            $job.Done = $true
        }
        $jobs += , $job
    }

    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    while ($clock.ElapsedMilliseconds -lt $Timeout) {
        $open = 0
        foreach ($j in $jobs) {
            if ($j.Done) { continue }
            $open++
            try {
                # Poll: is there something to read? An ICMP "port unreachable"
                # (Reject) also shows up here and makes Receive throw.
                if (-not $j.Udp.Client.Poll(0, [System.Net.Sockets.SelectMode]::SelectRead)) {
                    # Linux keeps an ICMP error as a pending socket error instead.
                    $soError = [int]$j.Udp.Client.GetSocketOption([System.Net.Sockets.SocketOptionLevel]::Socket, [System.Net.Sockets.SocketOptionName]::Error)
                    if ($soError -eq 0) { continue }
                    if ($soError -in @(111, 10054, 10061)) { throw 'refused' }   # port unreachable
                    throw ('unreachable (socket error {0})' -f $soError)          # host or network unreachable
                }
                $ep = New-Object System.Net.IPEndPoint($j.Ip, 0)
                $bytes = $j.Udp.Receive([ref]$ep)
                if ($bytes.Length -lt 2 -or ([int]$bytes[0] * 256 + [int]$bytes[1]) -ne $j.Id) { continue }
                $j.Result.Ms = [int]$j.Watch.ElapsedMilliseconds
                $j.Result.Msg = ConvertFrom-DigPacket $bytes
                $j.Result.Ok = $true
            } catch {
                $j.Result.Ms = [int]$j.Watch.ElapsedMilliseconds
                $j.Result.Error = Get-DigErrorText $_
            }
            $j.Done = $true
        }
        if ($open -eq 0) { break }
        Start-Sleep -Milliseconds 5
    }

    $results = @()
    foreach ($j in $jobs) {
        if (-not $j.Done) { $j.Result.Error = 'no answer (timeout)'; $j.Result.Ms = $Timeout }
        if ($j.Udp) { $j.Udp.Dispose() }
        # Too big for UDP or an old server without EDNS: ask that one again on its own.
        if ($j.Result.Ok -and ($j.Result.Msg.Tc -or $j.Result.Msg.Rcode -eq 1)) {
            $j.Result = Send-DigQuery -Server $j.Target.Server -Name $Name -Type $Type -Recurse ([bool]$j.Target.Recurse)
        }
        $results += , $j.Result
    }
    return , $results
}

function Get-DigVerdict {
    # Compares one answer with the reference answer.
    # Returns @(text, color, key) with key one of: ref same partly other blocked
    # nxdomain sinkhole nodata redirect error refused timeout.
    param($Result, $Reference, [string]$Type, [bool]$IsReference)

    if (-not $Result.Ok) {
        if ($Result.Error -match 'timeout') { return @('no answer: dropped on the way (firewall?)', $script:Theme.Fire, 'timeout') }
        if ($Result.Error -eq 'refused') { return @('refused (port closed or firewall Reject)', $script:Theme.Fire, 'refused') }
        return @($Result.Error, $script:Theme.Fire, 'error')
    }
    $m = $Result.Msg
    $ede = @()
    if ($m.ContainsKey('Ede')) { $ede = @($m.Ede | Where-Object { $_ }) }
    $block = @($ede | Where-Object { [int]$_.Code -in @(15, 16, 17, 18) })
    if ($block.Count -gt 0) { return @(('BLOCKED  {0}' -f (Format-DigEde $block[0])), $script:Theme.Fire, 'blocked') }
    if ($m.Rcode -notin @(0, 3)) {
        $t = $script:Rcodes[[int]$m.Rcode]
        if (-not $t) { $t = 'RCODE {0}' -f $m.Rcode }
        if ($ede.Count -gt 0) { $t += ('  {0}' -f (Format-DigEde $ede[0])) }
        return @($t, $script:Theme.Fire, 'error')
    }
    if ($IsReference) { return @('reference', $script:Theme.Ok, 'ref') }
    if (-not $Reference) { return @('', $script:Theme.Muted, 'same') }

    $refMsg = $Reference.Msg
    $mine = @($m.Answer | Where-Object { $_.Type -eq $Type } | ForEach-Object { $_.Data.ToLowerInvariant() })
    $theirs = @($refMsg.Answer | Where-Object { $_.Type -eq $Type } | ForEach-Object { $_.Data.ToLowerInvariant() })

    if ($m.Rcode -eq 3 -and $refMsg.Rcode -ne 3) { return @('NXDOMAIN while the name exists: hidden (blocked?)', $script:Theme.Fire, 'nxdomain') }
    if ($m.Rcode -ne 3 -and $refMsg.Rcode -eq 3 -and $mine.Count -gt 0) { return @('answer for a name that does not exist (redirect?)', $script:Theme.Warn, 'redirect') }
    if ($Type -in @('A', 'AAAA') -and $mine.Count -gt 0) {
        $sink = @($mine | Where-Object { $_ -in @('0.0.0.0', '::') -or ((Test-DigPrivate $_) -and ($theirs -notcontains $_)) })
        $refPrivate = @($theirs | Where-Object { Test-DigPrivate $_ })
        if ($sink.Count -gt 0 -and $refPrivate.Count -eq 0) { return @(('blocked: points to {0} (sinkhole)' -f $sink[0]), $script:Theme.Fire, 'sinkhole') }
    }
    $a = ($mine | Sort-Object) -join ' '
    $b = ($theirs | Sort-Object) -join ' '
    if ($a -eq $b) { return @('same', $script:Theme.Ok, 'same') }
    if ($mine.Count -eq 0) { return @(('no {0} record (NODATA)' -f $Type), $script:Theme.Warn, 'nodata') }
    $overlap = @($mine | Where-Object { $theirs -contains $_ })
    if ($overlap.Count -gt 0) { return @('partly the same', $script:Theme.Muted, 'partly') }
    return @('other addresses', $script:Theme.Warn, 'other')
}

function Format-DigAnswerShort {
    # The answer of one resolver in one short cell.
    param($Result, [string]$Type, [int]$Width)
    if (-not $Result.Ok) { return '-' }
    $m = $Result.Msg
    if ($m.Rcode -eq 3) { return 'NXDOMAIN' }
    if ($m.Rcode -ne 0) { return '-' }
    $data = @($m.Answer | Where-Object { $_.Type -eq $Type } | ForEach-Object { $_.Data } | Sort-Object)
    if ($data.Count -eq 0) {
        $cn = @($m.Answer | Where-Object { $_.Type -eq 'CNAME' })
        if ($cn.Count -gt 0) { return ('CNAME {0}' -f $cn[0].Data) }
        return '(no record)'
    }
    $text = $data[0]
    if ($data.Count -gt 1) { $text += (' +{0}' -f ($data.Count - 1)) }
    if ($text.Length -gt $Width) { $text = $text.Substring(0, $Width - 3) + '...' }
    return $text
}

function Invoke-DigCompare {
    # Asks your own DNS server(s), the public resolvers and the authoritative
    # name server the same question at the same time and shows the differences.
    param([string]$Name, [string]$Type, [string[]]$Own, [string]$OwnNote)

    $t = $script:Theme
    Write-Host ''
    Write-Host ('  Compare resolvers   {0} {1}' -f $Name, $Type) -ForegroundColor $t.Title
    Write-Host ('  {0}' -f ($script:Sym.H * 30)) -ForegroundColor $t.Title

    # Who to ask.
    $rows = @()
    $ownWord = 'your DNS'
    if ($OwnNote -match 'chosen by you') { $ownWord = 'chosen' }
    foreach ($o in $Own) { $rows += , @{ Label = ('{0} {1}' -f $ownWord, $o); Server = $o; Recurse = $true; Kind = 'own' } }
    foreach ($p in $script:PublicResolvers) {
        if ($Own -contains $p.Ip) { continue }
        $rows += , @{ Label = ('{0} {1}' -f $p.Name, $p.Ip); Server = $p.Ip; Recurse = $true; Kind = 'public' }
    }
    # The owner of the name: its zone and name servers, looked up through your DNS server.
    $authNote = ''
    $known = Get-DigKnownPath -Name $Name -Helper $Own[0]   # returns the array as one object: no @() around it
    if ($known.Count -gt 1) {
        $zone = $known[$known.Count - 1]
        $ns = @($zone.Servers | Where-Object { $_.Ip } | Select-Object -First 1)
        if ($ns.Count -gt 0) {
            $rows += , @{ Label = ('owner {0}' -f $ns[0].Name.TrimEnd('.')); Server = $ns[0].Ip; Recurse = $false; Kind = 'auth' }
        } else { $authNote = 'the name servers of the owner have no address' }
    } else { $authNote = 'could not find the name servers of the owner' }

    Write-Host ('  asking {0} servers at the same time ...' -f $rows.Count) -ForegroundColor $t.Dim
    $results = Invoke-DigParallel -Targets $rows -Name $Name -Type $Type

    # Reference: the owner when it answered, otherwise your own DNS server.
    $refIndex = -1
    for ($i = 0; $i -lt $rows.Count; $i++) {
        if ($rows[$i].Kind -eq 'auth' -and $results[$i].Ok -and $results[$i].Msg.Rcode -in @(0, 3)) { $refIndex = $i }
    }
    $refText = 'the owner of the name (authoritative server)'
    if ($refIndex -lt 0) {
        for ($i = 0; $i -lt $rows.Count; $i++) {
            if ($rows[$i].Kind -eq 'own' -and $results[$i].Ok -and $results[$i].Msg.Rcode -in @(0, 3)) { $refIndex = $i; break }
        }
        $refText = 'your own DNS server (the owner could not be asked)'
    }
    $reference = $null
    if ($refIndex -ge 0) { $reference = $results[$refIndex] }

    # Table.
    $w1 = 30; $w2 = 30
    foreach ($r in $rows) { if ($r.Label.Length + 2 -gt $w1) { $w1 = [math]::Min(44, $r.Label.Length + 2) } }
    Write-Host ''
    Write-Host ('  {0}{1}{2,8} {3,7}   {4}' -f 'Resolver'.PadRight($w1), 'Answer'.PadRight($w2), 'TTL', 'Time', 'Verdict') -ForegroundColor $t.Dim
    $seen = @{}
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $row = $rows[$i]; $res = $results[$i]
        $v = Get-DigVerdict -Result $res -Reference $reference -Type $Type -IsReference ($i -eq $refIndex)
        $seen[$v[2]] = $true
        $ttl = ''
        if ($res.Ok) {
            $tt = @($res.Msg.Answer | Where-Object { $_.Type -eq $Type } | ForEach-Object { $_.Ttl })
            if ($tt.Count -gt 0) { $ttl = '{0} s' -f ($tt | Measure-Object -Minimum).Minimum }
        }
        $ms = ''
        if ($res.Ok) { $ms = '{0} ms' -f $res.Ms }
        $label = $row.Label
        if ($label.Length -gt $w1 - 1) { $label = $label.Substring(0, $w1 - 4) + '...' }
        $labelColor = $t.Text
        if ($row.Kind -eq 'auth') { $labelColor = $t.Key }
        Write-Host ('  {0}' -f $label.PadRight($w1)) -ForegroundColor $labelColor -NoNewline
        Write-Host (Format-DigAnswerShort $res $Type ($w2 - 2)).PadRight($w2) -ForegroundColor $t.Data -NoNewline
        Write-Host ('{0,8} {1,7}   ' -f $ttl, $ms) -ForegroundColor $t.Muted -NoNewline
        Write-Host $v[0] -ForegroundColor $v[1]
    }

    # What it means.
    Write-Host ''
    Write-Host '  Result' -ForegroundColor $t.Title
    if ($reference) { Write-Host ('   Reference: {0}.' -f $refText) -ForegroundColor $t.Muted }
    else { Write-Host '   No server gave a usable answer to compare with.' -ForegroundColor $t.Fire }
    if ($authNote) { Write-Host ('   Owner: {0}.' -f $authNote) -ForegroundColor $t.Muted }
    if ($seen.ContainsKey('blocked') -or $seen.ContainsKey('nxdomain') -or $seen.ContainsKey('sinkhole')) {
        Write-Host '   At least one resolver hides this name: it is on a block list (court order, Kansspelcommissie,' -ForegroundColor $t.Fire
        Write-Host '   malware or content filter). The website itself still exists, only the signpost is gone.' -ForegroundColor $t.Fire
    }
    if ($seen.ContainsKey('redirect')) { Write-Host '   A resolver answers for a name that does not exist: it sends you to its own page (redirect).' -ForegroundColor $t.Warn }
    if ($seen.ContainsKey('other') -or $seen.ContainsKey('partly')) {
        Write-Host '   Other addresses are normal for big sites: a CDN gives every resolver the servers closest to it.' -ForegroundColor $t.Muted
    }
    if ($seen.ContainsKey('timeout')) {
        Write-Host '   No answer: the question or the answer was dropped. Usually a firewall that only lets DNS through' -ForegroundColor $t.Muted
        Write-Host '   to your own DNS server (Drop: silent, so you wait until the timeout).' -ForegroundColor $t.Muted
    }
    if ($seen.ContainsKey('refused')) { Write-Host '   Refused: something answered "no" (Reject): you know at once, no waiting.' -ForegroundColor $t.Muted }
    if ($reference -and -not ($seen.ContainsKey('blocked') -or $seen.ContainsKey('nxdomain') -or $seen.ContainsKey('sinkhole') -or $seen.ContainsKey('redirect'))) {
        Write-Host '   No resolver hides or changes this name.' -ForegroundColor $t.Ok
    }
    if ($refIndex -ge 0 -and $rows[$refIndex].Kind -eq 'auth') {
        Write-Host '   A lower TTL than the owner means that resolver answered from its cache.' -ForegroundColor $t.Dim
    }
    Write-Host ''
}

# ----------------------------------------------------------------------------
# Output
# ----------------------------------------------------------------------------

function Write-DigKV {
    # "      key            value" with the value in its own color.
    param([string]$Key, [string]$Value, [string]$Color = $script:Theme.Muted)
    Write-Host ('      {0,-16}' -f $Key) -ForegroundColor $script:Theme.Dim -NoNewline
    Write-Host $Value -ForegroundColor $Color
}

function Write-DigStepHead {
    param([int]$Number, [string]$Role, [string]$Who, [string]$Extra = '', [string]$Color = $script:Theme.Key)
    Write-Host ''
    Write-Host ('  [{0}] ' -f $Number) -ForegroundColor $script:Theme.Title -NoNewline
    Write-Host ('{0,-17}' -f $Role) -ForegroundColor $Color -NoNewline
    Write-Host $Who -ForegroundColor $script:Theme.Text -NoNewline
    if ($Extra) { Write-Host ('   {0}' -f $Extra) -ForegroundColor $script:Theme.Dim } else { Write-Host '' }
}

function Format-DigFlags {
    param($Msg)
    $f = @('qr')
    if ($Msg.Aa) { $f += 'aa' }
    if ($Msg.Tc) { $f += 'tc' }
    if ($Msg.Rd) { $f += 'rd' }
    if ($Msg.Ra) { $f += 'ra' }
    if ($Msg.Ad) { $f += 'ad' }
    if ($Msg.Cd) { $f += 'cd' }
    return ($f -join ' ')
}

function Write-DigClassic {
    # The output of the real dig command.
    param($Query, [string]$Name, [string]$Type, [string]$ServerText)
    $m = $Query.Msg
    $dim = $script:Theme.Dim
    Write-Host ''
    Write-Host ('; <<>> NetRing dig <<>> {0} {1} @{2}' -f $Name.TrimEnd('.'), $Type, $Query.Server) -ForegroundColor $dim
    Write-Host (';; ->>HEADER<<- opcode: QUERY, status: {0}, id: {1}' -f $script:Rcodes[[int]$m.Rcode], $m.Id) -ForegroundColor $dim
    Write-Host (';; flags: {0}; QUERY: {1}, ANSWER: {2}, AUTHORITY: {3}, ADDITIONAL: {4}' -f (Format-DigFlags $m), $m.Question.Count, $m.Answer.Count, $m.Authority.Count, $m.Additional.Count) -ForegroundColor $dim
    $edeList = @()
    if ($m.ContainsKey('Ede')) { $edeList = @($m.Ede | Where-Object { $_ }) }
    foreach ($e in $edeList) { Write-Host ('; EDE: {0}' -f ((Format-DigEde $e) -replace '^EDE ', '')) -ForegroundColor $script:Theme.Warn }
    Write-Host ''
    Write-Host ';; QUESTION SECTION:' -ForegroundColor $script:Theme.Title
    foreach ($q in $m.Question) { Write-Host ('{0}            IN      {1}' -f (';' + $q.Name).PadRight(24), $q.Type) -ForegroundColor $script:Theme.Muted }
    $width = 24
    foreach ($r in @($m.Answer + $m.Authority + $m.Additional)) { if ($r.Name.Length + 1 -gt $width) { $width = [math]::Min(48, $r.Name.Length + 1) } }
    foreach ($section in @(@('ANSWER', $m.Answer, $script:Theme.Data), @('AUTHORITY', $m.Authority, $script:Theme.Muted), @('ADDITIONAL', $m.Additional, $script:Theme.Muted))) {
        if ($section[1].Count -eq 0) { continue }
        Write-Host ''
        Write-Host (';; {0} SECTION:' -f $section[0]) -ForegroundColor $script:Theme.Title
        Write-Host ('{0} {1,7}  {2,-3} {3,-6} {4}' -f ';; name'.PadRight($width), 'TTL', 'CL', 'TYPE', 'DATA') -ForegroundColor $dim
        foreach ($r in $section[1]) { Write-Host (Format-DigRecord $r $width) -ForegroundColor $section[2] }
        if ($section[0] -eq 'ANSWER') {
            $ttl = ($section[1] | ForEach-Object { $_.Ttl } | Measure-Object -Minimum).Minimum
            Write-Host (';; TTL {0}: how long a resolver may keep this answer in its cache' -f (Format-DigTtl $ttl)) -ForegroundColor $dim
        }
    }
    Write-Host ''
    Write-Host (';; Query time: {0} msec' -f $Query.Ms) -ForegroundColor $dim
    Write-Host (';; SERVER: {0}#53({1}) ({2})' -f $Query.Server, $ServerText, $Query.Transport) -ForegroundColor $dim
    Write-Host (';; WHEN: {0}' -f (Get-Date).ToString('ddd MMM dd HH:mm:ss yyyy', [Globalization.CultureInfo]::InvariantCulture)) -ForegroundColor $dim
    Write-Host (';; MSG SIZE  rcvd: {0}' -f $m.Size) -ForegroundColor $dim
}

function Write-DigPathLine {
    # PC -> 10.20.0.1 -> resolver -> . -> be. -> google.be.  with roles underneath.
    # Wraps to a new pair of lines when the window is too narrow.
    param($Hops)
    $width = 100
    try { $width = [Console]::WindowWidth } catch { }
    if ($width -lt 40) { $width = 100 }
    $top = '  '; $bottom = '  '
    for ($i = 0; $i -lt $Hops.Count; $i++) {
        $h = $Hops[$i]
        $w = [math]::Max($h[0].Length, $h[1].Length)
        $arrow = ''
        if ($i -lt $Hops.Count - 1) { $arrow = ' {0} ' -f $script:Sym.Arrow }
        if ($top.Length + $w + $arrow.Length -gt $width - 1 -and $top.Trim()) {
            Write-Host $top.TrimEnd() -ForegroundColor $script:Theme.Key
            Write-Host $bottom.TrimEnd() -ForegroundColor $script:Theme.Dim
            $top = '    '; $bottom = '    '
        }
        $top += $h[0].PadRight($w) + $arrow
        $bottom += $h[1].PadRight($w) + (' ' * $arrow.Length)
    }
    Write-Host $top.TrimEnd() -ForegroundColor $script:Theme.Key
    Write-Host $bottom.TrimEnd() -ForegroundColor $script:Theme.Dim
}

function Get-DigAnswerSet {
    # The answers for the asked type, as sorted text, to compare two servers.
    param($Records, [string]$Type)
    return (@($Records | Where-Object { $_.Type -eq $Type } | ForEach-Object { $_.Data.ToLowerInvariant() } | Sort-Object) -join ' | ')
}

# ----------------------------------------------------------------------------
# Exported tool
# ----------------------------------------------------------------------------

function Invoke-NRDig {
    <#
    .SYNOPSIS
        dig for Windows that shows the whole path of a DNS request.
    .EXAMPLE
        Invoke-NRDig google.be MX @1.1.1.1
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)] [string]$Name,
        [Parameter(Position = 1)] [string]$Type = 'A',
        [Parameter(Position = 2)] [string]$Server = 'auto',
        [Parameter(Position = 3)] [string]$View = 'full'
    )

    # dig style input: the words may come in any order (@server, +short, MX).
    $words = @($Name, $Type, $Server, $View) | Where-Object { $_ -and "$_".Trim() } | ForEach-Object { "$_".Trim() }
    $qname = ''; $qtype = ''; $srv = ''; $mode = ''
    foreach ($w in $words) {
        $lw = $w.ToLowerInvariant()
        if ($lw.StartsWith('@')) { $srv = $w.Substring(1); continue }
        if ($lw -in @('+short', 'short')) { $mode = 'short'; continue }
        if ($lw -in @('+trace', 'trace')) { $mode = 'trace'; continue }
        if ($lw -in @('+compare', 'compare', 'cmp')) { $mode = 'compare'; continue }
        if ($lw -in @('+dig', 'dig', 'classic')) { $mode = 'dig'; continue }
        if ($lw -in @('full', '+full')) { if (-not $mode) { $mode = 'full' }; continue }
        if ($lw -eq 'auto') { continue }
        if ($lw -eq '-x') { continue }
        if (-not $qtype -and ($script:Types.Contains($w.ToUpperInvariant()) -or $lw -match '^type\d+$') -and $qname) { $qtype = $w.ToUpperInvariant(); continue }
        if (-not $qname) { $qname = $w; continue }
        if (-not $srv -and (Test-DigIp $w)) { $srv = $w; continue }
        if (-not $qtype) { $qtype = $w.ToUpperInvariant(); continue }
        throw "I don't know what to do with '$w'. Example: dig google.be MX @1.1.1.1 +short"
    }
    if (-not $qname) { throw 'Give a name to look up, for example: dig google.be' }
    if (-not $qtype) { $qtype = 'A' }
    if (-not $mode) { $mode = 'full' }
    [void](Get-DigTypeNumber $qtype)   # throws a clear message for an unknown type

    # An IP address means a reverse lookup, like dig -x.
    $reverse = $false
    if (Test-DigIp $qname) { $qname = Get-DigReverseName $qname; $qtype = 'PTR'; $reverse = $true }
    else { $qname = ConvertTo-DigAsciiName $qname }

    $adapter = Get-DigLocalAdapter
    $serverNote = 'chosen by you'
    if (-not $srv) {
        if ($adapter.Dns.Count -eq 0) { throw 'Your adapter has no DNS server. Give one: dig google.be @1.1.1.1' }
        $srv = $adapter.Dns[0]
        $serverNote = 'the DNS server of your adapter'
        if ($adapter.Name) { $serverNote = "the DNS server of {0}" -f $adapter.Name }
    }
    if (-not (Test-DigIp $srv)) {
        # A server given by name: look it up first.
        $ip = ''
        try { $ip = @([System.Net.Dns]::GetHostAddresses($srv) | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork })[0].ToString() } catch { }
        if (-not $ip) { throw "Could not find the address of DNS server '$srv'." }
        $serverNote = "{0} ({1})" -f $srv, $serverNote
        $srv = $ip
    }

    if ($mode -eq 'compare') {
        $own = @($srv)
        if ($serverNote -notmatch 'chosen by you') {
            $own = @($adapter.Dns | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -First 2)
            if ($own.Count -eq 0) { $own = @($srv) }
        }
        Invoke-DigCompare -Name $qname -Type $qtype -Own $own -OwnNote $serverNote
        return
    }

    # 1. Ask your DNS server, the way your PC does (recursion desired).
    $main = Send-DigQuery -Server $srv -Name $qname -Type $qtype -Recurse $true

    if ($mode -eq 'short') {
        if (-not $main.Ok) { Write-Host (';; {0}: {1}' -f $srv, $main.Error) -ForegroundColor $script:Theme.Fire; return }
        foreach ($r in $main.Msg.Answer) { Write-Host $r.Data -ForegroundColor $script:Theme.Data }
        return
    }

    if ($mode -in @('full', 'dig')) {
        if ($main.Ok) {
            Write-DigClassic -Query $main -Name $qname -Type $qtype -ServerText $srv
        } else {
            Write-Host ''
            Write-Host (';; communications error to {0}#53: {1}' -f $srv, $main.Error) -ForegroundColor $script:Theme.Fire
        }
        if ($mode -eq 'dig') { Write-Host ''; return }
    }

    # 2. The path, step by step.
    Write-Host ''
    Write-Host ('  The path of this DNS request   {0} {1}' -f $qname, $qtype) -ForegroundColor $script:Theme.Title
    Write-Host ('  {0}' -f ($script:Sym.H * 30)) -ForegroundColor $script:Theme.Title
    $n = 1
    $hops = @(, @('this PC', 'stub'))

    # [1] Stub resolver
    $stub = Get-DigStub -Name $qname -Type $qtype
    Write-DigStepHead $n 'Stub resolver' 'this PC' 'the DNS client of your operating system'
    if ($stub.Hosts.Count -gt 0) {
        Write-DigKV 'hosts file' ('{0} {1} this name is fixed in the hosts file: your PC uses it and asks NO DNS server.' -f ($stub.Hosts -join ', '), $script:Sym.Arrow) $script:Theme.Warn
    } elseif ($qtype -in @('A', 'AAAA')) {
        Write-DigKV 'hosts file' 'no entry for this name'
    }
    if ($stub.CacheChecked) {
        if ($stub.Cache.Count -gt 0) {
            $c = $stub.Cache | ForEach-Object { '{0} {1} (TTL {2} s)' -f $_.Type, $_.Data, $_.Ttl }
            Write-DigKV 'DNS cache' (($c -join ', ') + '  ' + $script:Sym.Arrow + ' Windows answers from its cache until the TTL runs out') $script:Theme.Data
        } else {
            Write-DigKV 'DNS cache' 'not in the cache, so the question goes out to the network'
        }
    }
    Write-DigKV 'asks' ('{0}  ({1})' -f $srv, $serverNote) $script:Theme.Text
    $n++

    # [2] Your DNS server: forwarder or resolver?
    $role = Get-DigResolverRole -Server $srv
    $roleName = 'DNS server'
    switch ($role.Kind) {
        'forwarder' { $roleName = 'Forwarder' }
        'self'      { $roleName = 'Resolver' }
        'resolver'  { $roleName = 'Resolver' }
    }
    $extra = ''
    if ($main.Ok) { $extra = '{0} ms   {1}   {2}' -f $main.Ms, $script:Rcodes[[int]$main.Msg.Rcode], (Format-DigFlags $main.Msg) }
    Write-DigStepHead $n $roleName $srv $extra
    if (-not $main.Ok) {
        Write-DigKV 'no answer' $main.Error $script:Theme.Fire
    } else {
        $m = $main.Msg
        if ($m.Answer.Count -eq 0) { Write-DigKV 'answer' ('none ({0})' -f $script:Rcodes[[int]$m.Rcode]) $script:Theme.Warn }
        foreach ($r in $m.Answer) { Write-DigKV 'answer' (Format-DigAnswer $r) $script:Theme.Data }
        if (-not $m.Ra) { Write-DigKV 'note' 'this server does not offer recursion (no ra flag): it only answers for its own zones' $script:Theme.Warn }
    }
    $ownerText = ''
    if ($role.Owner) { $ownerText = ' ({0})' -f $role.Owner }
    switch ($role.Kind) {
        'forwarder' {
            Write-DigKV 'passes it on to' ('{0}{1}' -f $role.Egress, $ownerText) $script:Theme.Text
            Write-DigKV 'what it does' 'it does not walk the tree itself, it forwards your question to a resolver'
            $hops += , @($srv, 'forwarder')
            $n++
            Write-DigStepHead $n 'Resolver' ('{0}{1}' -f $role.Egress, $ownerText) 'seen from the outside, found with a whoami question'
            Write-DigKV 'what it does' 'this server walks the DNS tree for you: root, TLD, authoritative (see below)'
            if ($role.Subnet) { Write-DigKV 'ECS' ('it tells name servers that you are in {0} (EDNS Client Subnet)' -f $role.Subnet) }
            $hops += , @($role.Egress, 'resolver')
        }
        'self' {
            $lineText = ''
            if ($role.Owner) { $lineText = ', internet line of {0}' -f $role.Owner }
            Write-DigKV 'goes out as' ('{0} (your own public address{1})' -f $role.Egress, $lineText) $script:Theme.Text
            Write-DigKV 'what it does' 'it walks the DNS tree itself (like Unbound or a Windows DNS server with root hints): no forwarder in between'
            if ($role.PublicVia -eq 'HTTPS') { Write-DigKV 'how we know' 'its outgoing address is the same as your public address (asked over HTTPS)' }
            $hops += , @($srv, 'resolver')
        }
        'egress' {
            Write-DigKV 'goes out as' ('{0}{1}' -f $role.Egress, $ownerText) $script:Theme.Text
            Write-DigKV 'what it does' 'either it walks the tree itself and this is your own public address, or it forwards to this resolver'
            Write-DigKV 'note' 'NetRing could not find your public address to tell the two apart' $script:Theme.Warn
            $hops += , @($srv, 'DNS server')
            $hops += , @($role.Egress, 'goes out as')
        }
        'resolver' {
            if ($role.Egress -and $role.Egress -ne $srv) { Write-DigKV 'goes out as' ('{0}{1}' -f $role.Egress, $ownerText) }
            elseif ($role.Owner) { Write-DigKV 'run by' $role.Owner }
            Write-DigKV 'what it does' 'this resolver walks the DNS tree for you: root, TLD, authoritative (see below)'
            if ($role.Subnet) { Write-DigKV 'ECS' ('it tells name servers that you are in {0} (EDNS Client Subnet)' -f $role.Subnet) }
            $hops += , @($srv, 'resolver')
        }
        default { $hops += , @($srv, 'DNS server') }
    }
    if ($role.Note) { Write-DigKV 'note' $role.Note $script:Theme.Warn }
    $n++

    # [3..] The walk from the root, as the resolver does it.
    Write-Host ''
    Write-Host '      NetRing now walks the tree itself, the way a resolver does it:' -ForegroundColor $script:Theme.Dim
    $walk = Invoke-DigWalk -Name $qname -Type $qtype -Helper $srv
    $lastZone = ''
    foreach ($step in $walk.Steps) {
        $s = $step.Server
        $who = '-'
        if ($s) {
            $who = '{0} {1}' -f $s.Name.TrimEnd('.'), $s.Ip
            if ($s.ContainsKey('Operator') -and $s.Operator) { $who += (' ({0})' -f $s.Operator) }
        }
        if ($step.Kind -eq 'error') {
            # Nobody answered: do not name the last server tried as if it did.
            $who = '{0} tried, none answered' -f @($step.Failed).Count
            if ($step.Zone -eq '.') { $who = '{0} of the 13 root servers tried, none answered' -f @($step.Failed).Count }
        }
        $label = $step.Label
        if (($step.Kind -eq 'answer' -or $step.Kind -eq 'cname') -and $step.Zone.TrimEnd('.').Contains('.')) { $label = 'Authoritative' }
        $extra = ''
        if ($step.Query) { $extra = '{0} ms   {1}' -f $step.Query.Ms, (Format-DigFlags $step.Query.Msg) }
        $color = $script:Theme.Key
        if ($step.Kind -in @('error', 'intercepted')) { $color = $script:Theme.Fire }
        Write-DigStepHead $n $label $who $extra $color
        if ($step.Zone -eq '.' -and $step.Kind -notin @('intercepted', 'error')) { Write-DigKV 'why this one' ('1 of the 13 root servers, picked at random (names: a to m.root-servers.net)') }
        if ($s -and $s.ContainsKey('NoGlue') -and $s.NoGlue) { Write-DigKV 'address' ('no glue: looked up {0} through {1} first' -f $s.Name, $srv) $script:Theme.Warn }
        foreach ($f in $step.Failed) { Write-DigKV 'tried' $f $script:Theme.Warn }
        switch ($step.Kind) {
            'referral' {
                $r = $step.Referral
                $names = @($r.Servers | ForEach-Object { $_.Name.TrimEnd('.') })
                $shown = ($names | Select-Object -First 4) -join ', '
                if ($names.Count -gt 4) { $shown += (', ... ({0} in total)' -f $names.Count) }
                Write-DigKV 'referral' ('I do not know {0}. Ask the servers of {1}:' -f $step.Target.TrimEnd('.'), $r.Zone) $script:Theme.Text
                Write-DigKV '' $shown $script:Theme.Muted
                $glueText = 'with their addresses (glue), so no extra lookup is needed'
                if ($step.Glue -eq 0) { $glueText = 'without addresses (no glue): their addresses must be looked up first' }
                elseif ($step.Glue -lt $names.Count) { $glueText = '{0} of them with their address (glue)' -f $step.Glue }
                Write-DigKV 'glue' $glueText
                if ($step.Zone -eq '.') { $hops += , @('.', 'root') } else { $hops += , @($step.Zone, ($step.Label -replace '^Zone .*', 'zone' -replace '^TLD .*', 'TLD')) }
            }
            'cname' {
                $c = $walk.Cnames | Where-Object { $_.Name -ieq $step.Target } | Select-Object -First 1
                Write-DigKV 'answer' ('{0} is an alias (CNAME) for {1}' -f $step.Target, $c.Value) $script:Theme.Data
                Write-DigKV 'next' 'a resolver starts again at the root for that name' $script:Theme.Muted
                $hops += , @($step.Zone, 'authoritative')
                $hops += , @('CNAME', $c.Value.TrimEnd('.'))
            }
            'answer' {
                $m = $step.Query.Msg
                if ($m.Rcode -eq 3) { Write-DigKV 'answer' ('{0} does not exist (NXDOMAIN)' -f $step.Target) $script:Theme.Warn }
                elseif (@($m.Answer).Count -eq 0) { Write-DigKV 'answer' ('{0} exists, but has no {1} record (NODATA)' -f $step.Target, $qtype) $script:Theme.Warn }
                foreach ($rec in $m.Answer) { Write-DigKV 'answer' (Format-DigAnswer $rec) $script:Theme.Data }
                if ($m.Aa) { Write-DigKV 'aa' 'authoritative answer: this server owns the name' }
                $hops += , @($step.Zone, 'authoritative')
            }
            'intercepted' {
                Write-DigKV 'answer' ('{0}, flags: {1}' -f $script:Rcodes[[int]$step.Query.Msg.Rcode], (Format-DigFlags $step.Query.Msg)) $script:Theme.Fire
                Write-DigKV 'why suspicious' 'a root server never does recursion (ra) and never answers for a normal name' $script:Theme.Fire
            }
        }
        $n++
    }

    # Fallback: the path as known by your DNS server.
    $known = @()
    if ($walk.Error -and -not $walk.Final -and $main.Ok) {
        Write-Host ''
        Write-Host ('      NetRing may not ask these servers itself. The path as known by your DNS server ({0}):' -f $srv) -ForegroundColor $script:Theme.Dim
        $known = Get-DigKnownPath -Name $qname -Helper $srv
        for ($i = 0; $i -lt $known.Count; $i++) {
            $k = $known[$i]
            $last = ($i -eq $known.Count - 1)
            $label = Get-DigZoneLabel $k.Zone
            if ($last -and $k.Zone -ne '.') { $label = 'Authoritative' }
            $first = $k.Servers[0]
            $who = $first.Name.TrimEnd('.')
            if ($first.Ip) { $who += ' ' + $first.Ip }
            if ($first.Operator) { $who += (' ({0})' -f $first.Operator) }
            if ($k.Zone -eq '.') { $who = 'one of the 13 root servers' }
            Write-DigStepHead $n $label $who 'known by your DNS server, not asked by NetRing'
            $names = @($k.Servers | ForEach-Object { $_.Name.TrimEnd('.') })
            if ($k.Zone -eq '.') {
                Write-DigKV 'servers' 'a to m.root-servers.net, built into every resolver as root hints'
                Write-DigKV 'which one' 'your DNS server picks one itself (usually the fastest); NetRing cannot see which'
            } else {
                $shown = ($names | Select-Object -First 4) -join ', '
                if ($names.Count -gt 4) { $shown += (', ... ({0} in total)' -f $names.Count) }
                Write-DigKV 'name servers' ('of the zone {0}: {1}' -f $k.Zone, $shown) $script:Theme.Muted
                $ownerNs = Get-DigResolverOwner -Address $first.Ip -ReverseName $first.Name
                if ($ownerNs -and $ownerNs -notmatch '\.') { Write-DigKV 'run by' $ownerNs }
            }
            if (-not $last) {
                Write-DigKV 'referral' ('does not know {0}: refers to the servers of {1}' -f $qname.TrimEnd('.'), $known[$i + 1].Zone) $script:Theme.Text
            } else {
                foreach ($r in @($main.Msg.Answer)) { Write-DigKV 'answer' (Format-DigAnswer $r) $script:Theme.Data }
                $cn = @($main.Msg.Answer | Where-Object { $_.Type -eq 'CNAME' })
                if ($cn.Count -gt 0) { Write-DigKV 'CNAME' ('{0} is an alias: the resolver walks the tree again for {1}' -f $cn[0].Name, $cn[0].Value) $script:Theme.Muted }
            }
            if ($k.Zone -eq '.') { $hops += , @('.', 'root') }
            elseif ($last) { $hops += , @($k.Zone, 'authoritative') }
            else { $hops += , @($k.Zone, ($label -replace '^Zone .*', 'zone' -replace '^TLD .*', 'TLD')) }
            $n++
        }
    }

    # Conclusion
    Write-Host ''
    Write-Host '  Result' -ForegroundColor $script:Theme.Title
    if ($walk.Error) {
        Write-Host ('   {0}' -f $walk.Error) -ForegroundColor $script:Theme.Fire
        if ($walk.Intercepted) {
            Write-Host '   Every DNS question from your PC to the internet is answered by a device on the way, so NetRing' -ForegroundColor $script:Theme.Muted
            Write-Host '   cannot ask the real servers. Common on school and company networks (DNS filtering).' -ForegroundColor $script:Theme.Muted
        } elseif ($main.Ok) {
            Write-Host '   Your DNS server did answer: it may go out to the internet, your PC may not.' -ForegroundColor $script:Theme.Muted
        }
        if ($known.Count -gt 1) {
            Write-Host '   The path above comes from your DNS server: the same servers, but no time per step and no referrals seen first hand.' -ForegroundColor $script:Theme.Muted
        }
    }
    if ($walk.Final -and $main.Ok) {
        $mine = Get-DigAnswerSet $main.Msg.Answer $qtype
        $owner = Get-DigAnswerSet $walk.Answer $qtype
        if ($mine -eq $owner) {
            Write-Host '   Your DNS server gives the same answer as the authoritative server.' -ForegroundColor $script:Theme.Ok
        } elseif ($mine -and $owner) {
            Write-Host '   Your DNS server gives a DIFFERENT answer than the authoritative server.' -ForegroundColor $script:Theme.Warn
            Write-Host '   Normal for big sites (CDN, answers per region). For other names: DNS filtering or a stale cache.' -ForegroundColor $script:Theme.Muted
        } elseif ($mine -and -not $owner) {
            Write-Host '   Your DNS server answers, but the authoritative server says there is no such record: DNS filtering or a local zone.' -ForegroundColor $script:Theme.Warn
        }
        # TTL: lower than at the owner = the answer came from a cache.
        $ownTtl = @($walk.Answer | Where-Object { $_.Type -eq $qtype } | ForEach-Object { $_.Ttl })
        $myTtl = @($main.Msg.Answer | Where-Object { $_.Type -eq $qtype } | ForEach-Object { $_.Ttl })
        if ($ownTtl.Count -gt 0 -and $myTtl.Count -gt 0) {
            $o = ($ownTtl | Measure-Object -Maximum).Maximum
            $y = ($myTtl | Measure-Object -Maximum).Maximum
            if ($y -lt $o) {
                Write-Host ('   TTL {0} of {1} s: your DNS server answered from its cache (looked up about {2} s ago).' -f $y, $o, ($o - $y)) -ForegroundColor $script:Theme.Muted
            } else {
                Write-Host ('   TTL {0} s, the full TTL: your DNS server just looked it up (or did not have it cached yet).' -f $y) -ForegroundColor $script:Theme.Muted
            }
        }
        $steps = @($walk.Steps | Where-Object { $_.Query })
        $total = ($steps | ForEach-Object { $_.Query.Ms } | Measure-Object -Sum).Sum
        Write-Host ('   The walk took {0} questions and {1} ms; your DNS server answered in {2} ms.' -f $steps.Count, $total, $main.Ms) -ForegroundColor $script:Theme.Muted
    }
    Write-Host ''
    Write-DigPathLine $hops
    Write-Host ''
}

Export-ModuleMember -Function 'Invoke-NRDig'
