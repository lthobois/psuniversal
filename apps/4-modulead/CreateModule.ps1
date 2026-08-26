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

    Get-ADComputer `
        -Filter "OperatingSystem -like '*Server*'" `
        -Properties OperatingSystem, Description |
        Select-Object @{
            Name = 'Name'
            Expression = { $_.Name }
        }, @{
            Name = 'Role'
            Expression = { $_.Description }
        }, @{
            Name = 'OS'
            Expression = { $_.OperatingSystem }
        }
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