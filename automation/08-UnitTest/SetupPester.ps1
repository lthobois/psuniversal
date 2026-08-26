Install-Module Pester -Force -SkipPublisherCheck -Scope AllUsers
Get-Module Pester -ListAvailable |
    Sort-Object Version -Descending |
    Select-Object Name, Version, Path
Restart-Service PowerShellUniversal