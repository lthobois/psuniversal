function Get-CompanyServer {

    [CmdletBinding()]
    param()

    # Pour l'exemple, les données sont statiques.
    # Ici pourrait se trouver :
    # - Get-ADComputer
    # - Invoke-SqlCmd
    # - Invoke-RestMethod
    # - etc.

    @(
        [PSCustomObject]@{
            Name      = 'SRV-DC01'
            Role      = 'Domain Controller'
            OS        = 'Windows Server 2025'
            Status    = 'Online'
        }

        [PSCustomObject]@{
            Name      = 'SRV-SQL01'
            Role      = 'SQL Server'
            OS        = 'Windows Server 2025'
            Status    = 'Online'
        }

        [PSCustomObject]@{
            Name      = 'SRV-FILE01'
            Role      = 'File Server'
            OS        = 'Windows Server 2022'
            Status    = 'Offline'
        }
    )
}

Export-ModuleMember -Function Get-CompanyServer