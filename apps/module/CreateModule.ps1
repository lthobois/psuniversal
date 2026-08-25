$ModuleName    = 'MyCompany.Infrastructure'
$ModuleVersion = '1.0.0'

$ModulePath = Join-Path 'C:\Program Files\WindowsPowerShell\Modules' $ModuleName
$VersionPath = Join-Path $ModulePath $ModuleVersion

# Création de l'arborescence
New-Item -Path $VersionPath -ItemType Directory -Force | Out-Null

# Création du fichier PSM1
$Psm1Path = Join-Path $VersionPath "$ModuleName.psm1"

@'
function Get-CompanyServer {

    [CmdletBinding()]
    param()

    @(
        [PSCustomObject]@{
            Name   = 'SRV-DC01'
            Role   = 'Domain Controller'
            OS     = 'Windows Server 2025'
            Status = 'Online'
        }

        [PSCustomObject]@{
            Name   = 'SRV-SQL01'
            Role   = 'SQL Server'
            OS     = 'Windows Server 2025'
            Status = 'Online'
        }

        [PSCustomObject]@{
            Name   = 'SRV-FILE01'
            Role   = 'File Server'
            OS     = 'Windows Server 2022'
            Status = 'Offline'
        }
    )
}

Export-ModuleMember -Function Get-CompanyServer
'@ | Set-Content -Path $Psm1Path -Encoding UTF8

# Création du manifeste PSD1
$Psd1Path = Join-Path $VersionPath "$ModuleName.psd1"

New-ModuleManifest `
    -Path $Psd1Path `
    -RootModule "$ModuleName.psm1" `
    -ModuleVersion $ModuleVersion `
    -Author 'MyCompany' `
    -Description 'Module de services pour les applications PowerShell Universal' `
    -FunctionsToExport @('Get-CompanyServer')

Write-Host "Module créé : $VersionPath" -ForegroundColor Green

# Vérification
Get-ChildItem -Path $ModulePath -Recurse