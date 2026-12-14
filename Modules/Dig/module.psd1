@{
    Name         = 'Dig'
    Version      = '0.2.0'
    Author       = 'NetRing'
    Description  = 'dig for Windows: asks DNS questions like the Linux dig command and shows the whole path of a DNS request: stub resolver, forwarder, resolver, root, TLD and authoritative name server.'
    Category     = 'web'     # key from Core/Categories.psd1 (DNS & Web)
    MinPSVersion = '5.1'

    Tools = @(
        @{
            Name        = 'Dig: follow a DNS request'
            Alias       = 'dig'
            Command     = 'Invoke-NRDig'
            Order       = 30
            Description = 'Asks a DNS question like dig and follows it all the way: your PC (stub), your DNS server (forwarder or resolver), a root server, the TLD servers and the authoritative name server. Accepts dig style input: dig google.be MX @1.1.1.1 +short'
            Parameters  = @(
                @{ Name = 'Name';   Required = $true;  Description = 'The name to look up (google.be), or an IP address for a reverse lookup (8.8.8.8)' }
                @{ Name = 'Type';   Required = $false; Default = 'A';    Description = 'Record type: A, AAAA, MX, NS, TXT, CNAME, SOA, PTR, SRV, CAA, DS, DNSKEY' }
                @{ Name = 'Server'; Required = $false; Default = 'auto'; Description = 'auto (the DNS server of your adapter) or an address, also as @1.1.1.1' }
                @{ Name = 'View';   Required = $false; Default = 'full'; Description = 'full = dig output and the whole path, dig = only the dig output, trace = only the path, short = only the answers (also +short, +trace)' }
            )
            Examples    = @(
                'dig google.be'
                'dig vibo.be MX'
                'dig www.microsoft.com A @1.1.1.1'
                'dig 8.8.8.8'
                'dig google.be AAAA +short'
            )
        }
    )
}
