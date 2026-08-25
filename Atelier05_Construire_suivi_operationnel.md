---
title: "Atelier 5 — Construire le suivi opérationnel"
subtitle: "PowerShell Universal — fil rouge Helpdesk Hub"
lang: fr-FR
---

# Situation professionnelle

Les demandes sont maintenant enregistrées mais l'équipe ne dispose d'aucune vue synthétique. Vous construisez un dashboard dont les cartes, le tableau et le graphique proviennent du même instantané validé.

**Rôle :** développeur de dashboard.
**Objectif opérationnel :** présenter des indicateurs concordants et des états de source explicites.
**Livrable observable :** pages Home et Operations, navigation et preuve numérique `SourceTotal = ChartTotal`.

# Préparation
```powershell
$repo = 'C:\Lab\PSU-Helpdesk'
$dataPath = "$repo\data\helpdesk-requests.json"
Test-Path $dataPath -PathType Leaf
$records = @(Get-Content $dataPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop)
$records.Count
$records | Group-Object Status | Select-Object Name, Count
```

Vous devez disposer d'au moins un reçu de l'atelier 4. Si le fichier est vide, créez une demande valide depuis Helpdesk Hub.

# Étape 1 — Créer le module d'instantané
Créez `src\modules\Helpdesk.Dashboard\Helpdesk.Dashboard.psm1` :

```powershell
Set-StrictMode -Version 3.0

function New-HelpdeskDashboardSnapshot {
    param(
        [ValidateSet('Available','Empty','Missing','Invalid')][string]$SourceState,
        [string]$SourceMessage, [string]$SourcePath,
        [object[]]$Records=@(), [object[]]$StatusBreakdown=@(),
        [int]$Succeeded=0, [int]$Pending=0, [int]$NeedsAttention=0,
        [AllowNull()][Nullable[datetime]]$SourceLastWriteUtc=$null
    )
    [pscustomobject]@{
        PSTypeName='PSUHelpdesk.DashboardSnapshot'; SourceState=$SourceState
        SourceMessage=$SourceMessage; SourcePath=$SourcePath
        SourceLastWriteUtc=$SourceLastWriteUtc; LoadedAtUtc=[datetime]::UtcNow
        Records=@($Records); StatusBreakdown=@($StatusBreakdown)
        Total=@($Records).Count; Succeeded=$Succeeded; Pending=$Pending
        NeedsAttention=$NeedsAttention
    }
}

function Get-HelpdeskDashboardSnapshot {
    [CmdletBinding()][OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path $Path -PathType Leaf)) {
        return New-HelpdeskDashboardSnapshot -SourceState Missing `
            -SourceMessage 'La source de suivi est introuvable.' -SourcePath $Path
    }
    try {
        $file = Get-Item $Path -ErrorAction Stop
        $raw = Get-Content $Path -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return New-HelpdeskDashboardSnapshot -SourceState Empty `
                -SourceMessage "Aucune demande n'est encore enregistrée." `
                -SourcePath $Path -SourceLastWriteUtc $file.LastWriteTimeUtc
        }
        $sourceRecords = @($raw | ConvertFrom-Json -ErrorAction Stop)
        if ($sourceRecords.Count -eq 0) {
            return New-HelpdeskDashboardSnapshot -SourceState Empty `
                -SourceMessage "Aucune demande n'est encore enregistrée." `
                -SourcePath $Path -SourceLastWriteUtc $file.LastWriteTimeUtc
        }

        $normalized = foreach ($record in $sourceRecords) {
            foreach ($name in 'RequestId','SamAccountName','Status','RequestedAtUtc') {
                if ($name -notin $record.PSObject.Properties.Name) {
                    throw "Propriété obligatoire absente : $name"
                }
            }
            $date = [DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParse([string]$record.RequestedAtUtc,[ref]$date)) {
                throw 'Date RequestedAtUtc invalide.'
            }
            [pscustomobject]@{
                RequestId=[string]$record.RequestId
                SamAccountName=[string]$record.SamAccountName
                DisplayName=[string]$record.DisplayName
                Department=[string]$record.Department
                EffectiveDate=[string]$record.EffectiveDate
                Status=[string]$record.Status
                Message=[string]$record.Message
                RequestedAtUtc=$date
            }
        }
        if (@($normalized | Group-Object RequestId | Where-Object Count -gt 1).Count) {
            throw 'Plusieurs reçus possèdent le même RequestId.'
        }
        $normalized = @($normalized | Sort-Object RequestedAtUtc -Descending)
        $breakdown = @($normalized | Group-Object Status | Sort-Object Name |
            ForEach-Object { [pscustomobject]@{Status=$_.Name;Count=$_.Count} })
        $succeeded = @($normalized | Where-Object Status -eq Succeeded).Count
        $pending = @($normalized | Where-Object Status -eq Pending).Count

        New-HelpdeskDashboardSnapshot -SourceState Available `
            -SourceMessage 'La source de suivi est disponible.' -SourcePath $Path `
            -SourceLastWriteUtc $file.LastWriteTimeUtc -Records $normalized `
            -StatusBreakdown $breakdown -Succeeded $succeeded -Pending $pending `
            -NeedsAttention ($normalized.Count-$succeeded-$pending)
    }
    catch {
        Write-Warning "Dashboard source validation failed: $($_.Exception.Message)"
        New-HelpdeskDashboardSnapshot -SourceState Invalid `
            -SourceMessage "La source existe mais ses données ne sont pas exploitables." `
            -SourcePath $Path
    }
}
Export-ModuleMember -Function Get-HelpdeskDashboardSnapshot
```

Testez le module avant l'interface :

```powershell
$module = "$repo\src\modules\Helpdesk.Dashboard\Helpdesk.Dashboard.psm1"
Import-Module $module -Force -ErrorAction Stop
$snapshot = Get-HelpdeskDashboardSnapshot -Path $dataPath
$snapshot | Select-Object SourceState,Total,Succeeded,Pending,NeedsAttention
$snapshot.StatusBreakdown
```

**Résultat attendu :** `Available`, total égal au nombre de reçus et répartition dont la somme vaut le total.

# Étape 2 — Construire Home
Créez `src\apps\pages\Home.ps1` :

```powershell
$dashboardModule = Join-Path $UDScriptRoot '..\modules\Helpdesk.Dashboard\Helpdesk.Dashboard.psm1'
New-UDTypography -Text "Vue d'ensemble Helpdesk" -Variant h4
New-UDButton -Text 'Actualiser' -OnClick { Sync-UDElement -Id 'home-dashboard' }

New-UDDynamic -Id 'home-dashboard' -AutoRefresh -AutoRefreshInterval 15 `
    -LoadingComponent { New-UDProgress -Circular } -Content {
        Import-Module $dashboardModule -Force -ErrorAction Stop
        $snapshot = Get-HelpdeskDashboardSnapshot -Path $helpdeskDataPath
        if ($snapshot.SourceState -ne 'Available') {
            $severity = if ($snapshot.SourceState -eq 'Empty') {'info'} else {'error'}
            New-UDAlert -Severity $severity -Title $snapshot.SourceState `
                -Text $snapshot.SourceMessage
            return
        }
        New-UDGrid -Container -Spacing 2 -Children {
            foreach ($metric in @(
                @{Title='Total';Value=$snapshot.Total},
                @{Title='Réussies';Value=$snapshot.Succeeded},
                @{Title='En attente';Value=$snapshot.Pending},
                @{Title='À examiner';Value=$snapshot.NeedsAttention}
            )) {
                New-UDGrid -Item -ExtraSmallSize 12 -LargeSize 3 -Children {
                    New-UDCard -Title $metric.Title -Content {
                        New-UDTypography -Text ([string]$metric.Value) -Variant h3
                    }
                }
            }
        }
        New-UDCard -Title 'Répartition par statut' -Content {
            New-UDChartJS -Id 'status-chart' -Type doughnut `
                -Data $snapshot.StatusBreakdown -DataProperty Count -LabelProperty Status
        }
    }
```

# Étape 3 — Construire Operations
Créez `src\apps\pages\Operations.ps1` :

```powershell
$dashboardModule = Join-Path $UDScriptRoot '..\modules\Helpdesk.Dashboard\Helpdesk.Dashboard.psm1'
New-UDTypography -Text 'Suivi des opérations' -Variant h4
New-UDButton -Text 'Actualiser' -OnClick { Sync-UDElement -Id 'operations-dashboard' }

New-UDDynamic -Id 'operations-dashboard' -AutoRefresh -AutoRefreshInterval 15 `
    -LoadingComponent { New-UDProgress -Circular } -Content {
        Import-Module $dashboardModule -Force -ErrorAction Stop
        $snapshot = Get-HelpdeskDashboardSnapshot -Path $helpdeskDataPath
        if ($snapshot.SourceState -ne 'Available') {
            New-UDAlert -Severity error -Title $snapshot.SourceState `
                -Text $snapshot.SourceMessage
            return
        }
        $columns = @(
            New-UDTableColumn -Property RequestId -Title Demande -ShowSort -IncludeInSearch
            New-UDTableColumn -Property SamAccountName -Title Identifiant -ShowSort -IncludeInSearch
            New-UDTableColumn -Property DisplayName -Title 'Nom affiché' -IncludeInSearch
            New-UDTableColumn -Property Department -Title Service -ShowSort
            New-UDTableColumn -Property EffectiveDate -Title "Date d'effet" -ShowSort
            New-UDTableColumn -Property Status -Title Statut -ShowSort
            New-UDTableColumn -Property RequestedAtUtc -Title 'Demandée le' -ShowSort `
                -OnRender { ([DateTimeOffset]$EventData.RequestedAtUtc).ToLocalTime().ToString('dd/MM/yyyy HH:mm:ss') }
        )
        New-UDTable -Id requests-table -Title "Demandes — total : $($snapshot.Total)" `
            -Data @($snapshot.Records) -Columns $columns -ShowSearch -ShowSort `
            -ShowPagination -PageSize 10 -PageSizeOptions @(5,10,25) `
            -DisablePageSizeAll -Dense
    }
```

# Étape 4 — Assembler et publier
Dans `HelpdeskHub.ps1`, lisez `HelpdeskRequestDataPath`, puis ajoutez les pages `/`, `/new-request` et `/operations`. Les trois utilisent provisoirement `Helpdesk-Operator`; le module 6 séparera consultation et action.

```powershell
$UDScriptRoot = $PSScriptRoot
$helpdeskDataPath = Get-Variable HelpdeskRequestDataPath -ValueOnly -ErrorAction Stop
$pages = @(
    New-UDPage -Name Home -Url / -DefaultHomePage -Role Helpdesk-Operator `
        -Content { . (Join-Path $UDScriptRoot 'pages\Home.ps1') }
    New-UDPage -Name 'New Request' -Url /new-request -Role Helpdesk-Operator `
        -Content { . (Join-Path $UDScriptRoot 'pages\NewRequest.ps1') }
    New-UDPage -Name Operations -Url /operations -Role Helpdesk-Operator `
        -Content { . (Join-Path $UDScriptRoot 'pages\Operations.ps1') }
)
$navigation = @(
    New-UDListItem -Label Accueil -Href /
    New-UDListItem -Label 'Nouvelle demande' -Href /new-request
    New-UDListItem -Label Opérations -Href /operations
)
New-UDApp -Title 'Helpdesk Hub' -Pages $pages `
    -NavigationLayout permanent -Navigation $navigation
```

Republiez l'application et ouvrez les trois liens. Le bouton Actualiser et l'actualisation automatique doivent cibler la même région dynamique.

# Étape 5 — Prouver la concordance
```powershell
Import-Module "$repo\src\modules\Helpdesk.Dashboard\Helpdesk.Dashboard.psm1" -Force
$snapshot = Get-HelpdeskDashboardSnapshot -Path $dataPath
$chartTotal = ($snapshot.StatusBreakdown | Measure-Object Count -Sum).Sum
$proof = [pscustomobject]@{
    Atelier=5; SourceState=$snapshot.SourceState; SourceTotal=$snapshot.Total
    TableTotal=@($snapshot.Records).Count; ChartTotal=$chartTotal
    Concordant=($snapshot.Total -eq $chartTotal -and
        $snapshot.Total -eq @($snapshot.Records).Count)
    VerifiedAtUtc=[DateTimeOffset]::UtcNow.ToString('o')
}
$proof | ConvertTo-Json | Set-Content "$repo\evidence\atelier05.json" -Encoding utf8
$proof
```

# Diagnostic rapide

| Symptôme | Cause probable | Correction |
|---|---|---|
| `Invalid` | JSON mal formé, doublon ou propriété absente | tester `ConvertFrom-Json`, rechercher les RequestId dupliqués |
| cartes différentes du graphique | calculs sur plusieurs lectures | alimenter toutes les vues depuis le même `$snapshot` |
| tri chronologique incorrect | date convertie en texte trop tôt | conserver `DateTimeOffset`, formater seulement dans `OnRender` |
| actualisation sans effet | mauvais identifiant dynamique | aligner `Sync-UDElement` et `New-UDDynamic -Id` |
| commentaire exposé | colonne ajoutée par défaut | limiter les colonnes aux données nécessaires au suivi |

# Validation finale et point compétences

L'atelier est réussi si les trois pages fonctionnent, si les états `Missing`, `Empty`, `Invalid` et `Available` sont interprétables, et si `Concordant=True`. Vous savez désormais séparer lecture, normalisation, agrégation et rendu.

