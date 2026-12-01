@{
    Name         = 'AdapterControl'
    Version      = '0.1.0'
    Author       = 'NetRing'
    Description  = 'Pick an adapter and manage it: static IP or DHCP, DNS servers, enable, disable, restart, release and renew the IP, flush DNS.'
    Category     = 'local'          # key from Core/Categories.psd1
    MinPSVersion = '5.1'

    Tools = @(
        @{
            Name        = 'Adapter manager'
            Alias       = 'nic'
            Command     = 'Invoke-NRAdapterManager'
            Description = 'Choose an adapter and get the actions that fit it. Most actions need administrator rights.'
            Interactive = $true   # asks for its own input in menu mode
            Parameters  = @(
                @{ Name = 'Adapter'; Required = $false; Description = 'Adapter name or part of it (empty = choose from a list)' }
                @{ Name = 'Action';  Required = $false; Description = 'renew, release, static, dhcp, dns, restart, off, on or flushdns (empty = choose from a menu)' }
                @{ Name = 'Address'; Required = $false; Description = 'static: IP with subnet, e.g. 192.168.1.50/24 (empty = asked). dns: the DNS servers or auto' }
                @{ Name = 'Gateway'; Required = $false; Description = 'static: default gateway, - = none (empty = asked)' }
                @{ Name = 'Dns';     Required = $false; Description = 'static: DNS servers, comma separated (empty = asked). dhcp: keep = keep the DNS servers' }
            )
            Examples    = @(
                'nic'
                'nic wifi'
                'nic wifi renew'
                'nic ethernet off'
                'nic ethernet static'
                'nic ethernet static 192.168.1.50/24 192.168.1.1 1.1.1.1,8.8.8.8'
                'nic ethernet dhcp'
                'nic wifi dns 1.1.1.1,9.9.9.9'
                'nic wifi dns auto'
                'nic flushdns'
            )
        }
    )
}
