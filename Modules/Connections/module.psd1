@{
    Name         = 'Connections'
    Version      = '0.1.0'
    Author       = 'NetRing'
    Description  = 'Live list of which programs on this computer talk to which servers, with the name and owner of every server, a summary and CSV export.'
    Category     = 'monitoring'     # key from Core/Categories.psd1
    MinPSVersion = '5.1'

    Tools = @(
        @{
            Name        = 'Connections: who talks to whom'
            Alias       = 'conns'
            Command     = 'Invoke-NRConnections'
            Order       = 30
            Description = 'Shows the open TCP connections per program live, with the server name and its owner (Microsoft, Google, ...). New connections light up, closed ones fade. Stop with q.'
            Interactive = $true   # starts right away with all programs
            Parameters  = @(
                @{ Name = 'Program';  Required = $false; Default = 'all';         Description = 'all, or (part of) a program name or a PID: chrome, teams, 8412' }
                @{ Name = 'Interval'; Required = $false; Default = 2000;          Description = 'Time between two refreshes in ms (1000-30000)' }
                @{ Name = 'Duration'; Required = $false; Default = '0';           Description = 'How long: 0 = until you press q, or for example 90, 30s, 10m, 2h' }
                @{ Name = 'State';    Required = $false; Default = 'established'; Description = 'established = only open connections, all = also the ones being set up or closed' }
                @{ Name = 'Resolve';  Required = $false; Default = 'on';          Description = 'on = look up the name of every server, off = only addresses' }
                @{ Name = 'Export';   Required = $false; Default = 'ask';         Description = 'ask = ask at the end, off, or a path to a .csv file (the full log goes to a second file next to it)' }
            )
            Examples    = @(
                'conns'
                'conns chrome'
                'conns all 5000 10m'
                'conns teams -State all -Export C:\Temp\teams.csv'
            )
        }
    )
}
