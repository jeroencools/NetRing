@{
    Name         = 'Pulse'
    Version      = '0.1.0'
    Author       = 'NetRing'
    Description  = 'Live heartbeat of several targets at once, with outage log and a diagnosis of where the connection breaks.'
    Category     = 'monitoring'     # key from Core/Categories.psd1
    MinPSVersion = '5.1'

    Tools = @(
        @{
            Name        = 'Pulse: live heartbeat'
            Alias       = 'pulse'
            Command     = 'Invoke-NRPulse'
            Order       = 10
            Description = 'Pings your gateway, DNS server and the internet every second, draws it live and logs every outage. Stop with q.'
            Interactive = $true   # starts right away with the automatic targets
            Parameters  = @(
                @{ Name = 'Targets';  Required = $false; Default = 'auto'; Description = 'auto (gateway, DNS server, internet, a name) or your own list: 10.20.0.1,8.8.8.8,vibo.be' }
                @{ Name = 'Interval'; Required = $false; Default = 1000;   Description = 'Time between two rounds in ms (250-60000)' }
                @{ Name = 'Duration'; Required = $false; Default = '0';    Description = 'How long: 0 = until you press q, or for example 90, 30s, 10m, 2h' }
                @{ Name = 'Timeout';  Required = $false; Default = 1000;   Description = 'Wait per ping in ms (100-10000), at most the interval' }
                @{ Name = 'Export';   Required = $false; Default = 'ask';  Description = 'ask = ask at the end, off, or a path to a .csv file (the full log and the outages go to extra files next to it)' }
            )
            Examples    = @(
                'pulse'
                'pulse auto 1000 10m'
                'pulse 10.20.0.1,1.1.1.1,vibo.be'
                'pulse auto -Duration 8h -Export C:\Temp\pulse.csv'
            )
        }
    )
}
