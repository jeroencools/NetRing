@{
    Name         = 'Traffic'
    Version      = '0.1.0'
    Author       = 'NetRing'
    Description  = 'Live download and upload graph of a network adapter, with peak, average and total, a timeline and CSV export.'
    Category     = 'monitoring'     # key from Core/Categories.psd1
    MinPSVersion = '5.1'

    Tools = @(
        @{
            Name        = 'Traffic: live bandwidth'
            Alias       = 'traffic'
            Command     = 'Invoke-NRTraffic'
            Order       = 20
            Description = 'Draws the download and upload speed of your adapter live, from the counters of the adapter itself. Stop with q.'
            Interactive = $true   # starts right away with the adapter you use for the internet
            Parameters  = @(
                @{ Name = 'Adapter';  Required = $false; Default = 'auto'; Description = 'auto (the adapter you use for the internet) or (part of) a name: wi-fi, ethernet' }
                @{ Name = 'Interval'; Required = $false; Default = 1000;   Description = 'Time between two measurements in ms (250-10000)' }
                @{ Name = 'Duration'; Required = $false; Default = '0';    Description = 'How long: 0 = until you press q, or for example 90, 30s, 10m, 2h' }
                @{ Name = 'Export';   Required = $false; Default = 'ask';  Description = 'ask = ask at the end, off, or a path to a .csv file (the full log goes to a second file next to it)' }
            )
            Examples    = @(
                'traffic'
                'traffic wi-fi'
                'traffic ethernet 500 5m'
                'traffic auto -Duration 1h -Export C:\Temp\traffic.csv'
            )
        }
    )
}
