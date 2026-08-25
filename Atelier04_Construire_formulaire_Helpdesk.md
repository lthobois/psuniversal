---
title: "Atelier 4 — Construire le formulaire Helpdesk"
subtitle: "PowerShell Universal — fil rouge Helpdesk Hub"
lang: fr-FR
---

# Situation professionnelle

Le formulaire généré depuis le bloc `param()` ne suffit plus : l'opérateur doit comprendre les données attendues, corriger ses erreurs avant l'exécution et recevoir une référence exploitable. Vous construisez la page **New Request** de Helpdesk Hub.

**Rôle :** concepteur d'application PowerShell Universal.
**Objectif opérationnel :** collecter, valider et transmettre une demande sans exposer de paramètre technique.
**Livrable observable :** page fonctionnelle, reçu JSON et compte AD désactivé corrélés par un même `RequestId`.

# Préparation
L'atelier 3 doit être validé. Remplacez `NN` et vérifiez les commandes Universal Apps ainsi que le fichier de données :

```powershell
$trainee = 'NN'
$repo = 'C:\Lab\PSU-Helpdesk'
$dataDirectory = "$repo\data"
$dataFile = "$dataDirectory\helpdesk-requests.json"

$null = New-Item -ItemType Directory -Path $dataDirectory -Force
if (-not (Test-Path $dataFile)) { '[]' | Set-Content $dataFile -Encoding utf8 }
icacls.exe $dataDirectory /grant "AVAEDOS\svc-psu-ad-${trainee}:(OI)(CI)M"

Get-Command New-UDApp, New-UDPage, New-UDForm, New-UDValidationResult, `
    Invoke-PSUScript, Wait-PSUJob, Get-PSUJob, Get-PSUJobPipelineOutput
```

Dans PSU, créez la variable `HelpdeskRequestDataPath` avec `C:\Lab\PSU-Helpdesk\data\helpdesk-requests.json`. Elle doit être disponible au script publié.

# Étape 1 — Étendre le contrat du script
Ajoutez aux paramètres de `Invoke-HelpdeskOperation.ps1` :

```powershell
[Parameter(Mandatory)]
[ValidateScript({
    $_.Date -ge (Get-Date).Date -and
    $_.Date -le (Get-Date).Date.AddDays(90)
})]
[datetime]$EffectiveDate,

[AllowEmptyString()]
[ValidateLength(0, 500)]
[string]$Comment = ''
```

Après la lecture de la variable de domaine, lisez le chemin de données :

```powershell
$dataPath = Get-Variable -Name 'HelpdeskRequestDataPath' `
    -ValueOnly -ErrorAction Stop
```

Ajoutez cette fonction complète avant l'appel au module :

```powershell
function Write-HelpdeskRequestRecord {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][psobject]$Record
    )

    $directory = Split-Path -Parent $Path
    if (-not (Test-Path $directory)) {
        $null = New-Item -ItemType Directory -Path $directory -Force -ErrorAction Stop
    }

    $records = @()
    if (Test-Path $Path) {
        $raw = Get-Content $Path -Raw -ErrorAction Stop
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $records = @($raw | ConvertFrom-Json -ErrorAction Stop)
        }
    }

    $records = @($records | Where-Object RequestId -ne $Record.RequestId)
    $records += $Record
    ConvertTo-Json -InputObject @($records) -Depth 6 |
        Set-Content $Path -Encoding utf8 -ErrorAction Stop
}
```

Après l'appel réussi à `Invoke-HelpdeskOperation`, construisez et persistez le reçu :

```powershell
$receipt = [pscustomobject]@{
    PSTypeName        = 'PSUHelpdesk.RequestReceipt'
    RequestId         = $RequestId
    Operation         = $Operation
    SamAccountName    = $operationResult.SamAccountName
    DisplayName       = $DisplayName
    Department        = $Department
    EffectiveDate     = $EffectiveDate.ToString('yyyy-MM-dd')
    Comment           = $Comment
    Status            = $operationResult.Status
    Message           = $operationResult.Message
    RequestedAtUtc    = $requestedAt.ToString('o')
    OccurredAtUtc     = ([DateTimeOffset]$operationResult.OccurredAtUtc).ToString('o')
    ExecutionIdentity = $operationResult.ExecutionIdentity
}
Write-HelpdeskRequestRecord -Path $dataPath -Record $receipt
$receipt
```

Initialisez `$requestedAt = [DateTimeOffset]::UtcNow` avant le `try`. Dans le `catch`, conservez une erreur terminante et enregistrez, si possible, un reçu `Failed` sans recopier le détail technique dans `Message`.

**Vérification :** analysez le fichier avec `Parser.ParseFile`. Puis republiez/synchronisez le script dans PSU et confirmez que les deux nouveaux paramètres apparaissent.

# Étape 2 — Créer la page New Request
Créez `C:\Lab\PSU-Helpdesk\src\apps\pages\NewRequest.ps1` :

```powershell
New-UDTypography -Text 'Nouvelle demande Helpdesk' -Variant h4
New-UDAlert -Severity info -Text (
    "Le compte créé restera désactivé. La date d'effet ne l'active pas automatiquement."
)

New-UDCard -Title 'Informations de la demande' -Content {
    New-UDForm -Id 'helpdesk-request-form' -SubmitText 'Envoyer la demande' -Content {
        New-UDSelect -Id 'Operation' -Label 'Type de demande' `
            -DefaultValue 'CreateUser' -FullWidth -Option {
                New-UDSelectOption -Name "Création d'un compte utilisateur" -Value 'CreateUser'
            }
        New-UDTextbox -Id 'SamAccountName' -Label 'Identifiant utilisateur' `
            -Placeholder 'ex. psu-user-NN-04' -FullWidth
        New-UDTextbox -Id 'DisplayName' -Label 'Nom affiché' -FullWidth
        New-UDSelect -Id 'Department' -Label 'Service' -DefaultValue 'IT' `
            -FullWidth -Option {
                New-UDSelectOption -Name 'Informatique' -Value 'IT'
                New-UDSelectOption -Name 'Finance' -Value 'Finance'
                New-UDSelectOption -Name 'Ressources humaines' -Value 'HR'
                New-UDSelectOption -Name 'Opérations' -Value 'Operations'
            }
        New-UDDatePicker -Id 'EffectiveDate' -Label "Date d'effet" `
            -Value (Get-Date).Date.AddDays(1) -MinimumDate (Get-Date).Date `
            -MaximumDate (Get-Date).Date.AddDays(90) -Format 'dd/MM/yyyy' -Locale fr
        New-UDTextbox -Id 'Comment' -Label 'Commentaire' `
            -Placeholder 'Contexte utile, sans donnée sensible' -Multiline -Rows 3 -FullWidth
    } -OnValidate {
        $errors = [Collections.Generic.List[string]]::new()
        $sam = ([string]$EventData.SamAccountName).Trim().ToLowerInvariant()
        if ($sam -notmatch '^[a-z][a-z0-9.-]{2,19}$') {
            $errors.Add('Identifiant : 3 à 20 caractères, avec une lettre au début.')
        }
        $displayName = ([string]$EventData.DisplayName).Trim()
        if ($displayName.Length -lt 3 -or $displayName.Length -gt 80) {
            $errors.Add('Nom affiché : entre 3 et 80 caractères.')
        }
        if ([string]$EventData.Department -notin @('IT','Finance','HR','Operations')) {
            $errors.Add('Service non reconnu.')
        }
        $date = [datetime]::MinValue
        $isDate = [datetime]::TryParse([string]$EventData.EffectiveDate, [ref]$date)
        if (-not $isDate -or $date.Date -lt (Get-Date).Date -or
            $date.Date -gt (Get-Date).Date.AddDays(90)) {
            $errors.Add("Date d'effet : entre aujourd'hui et J+90.")
        }
        if (([string]$EventData.Comment).Length -gt 500) {
            $errors.Add('Commentaire : 500 caractères au maximum.')
        }
        if ($errors.Count) {
            New-UDValidationResult -ValidationError ($errors -join ' ')
        } else {
            New-UDValidationResult -Valid
        }
    } -OnProcessing {
        New-UDAlert -Severity info -Title 'Traitement en cours' -Content { New-UDProgress }
    } -OnSubmit {
        $requestId = 'HD-{0:yyyyMMddHHmmssfff}-{1}' -f `
            [DateTimeOffset]::UtcNow, (Get-Random -Minimum 1000 -Maximum 9999)
        $jobId = $null
        try {
            $parameters = @{
                Operation='CreateUser'
                SamAccountName=([string]$EventData.SamAccountName).Trim().ToLowerInvariant()
                DisplayName=([string]$EventData.DisplayName).Trim()
                Department=[string]$EventData.Department
                EffectiveDate=[datetime]$EventData.EffectiveDate
                Comment=([string]$EventData.Comment).Trim()
                RequestId=$requestId
            }
            $job = Invoke-PSUScript -Name 'Invoke-HelpdeskOperation.ps1' `
                -Parameters $parameters -Integrated -ErrorAction Stop
            $jobId = $job.Id
            $null = Wait-PSUJob -JobId $jobId -Timeout 60 -Silent -Integrated -ErrorAction Stop
            $completed = Get-PSUJob -Id $jobId -Integrated -ErrorAction Stop
            if ([string]$completed.Status -ne 'Completed') {
                throw "Le job $jobId n'est pas terminé avec succès."
            }
            $receipt = @(Get-PSUJobPipelineOutput -JobId $jobId -Integrated `
                -ErrorAction Stop) | Select-Object -Last 1
            if (-not $receipt.RequestId) { throw 'Reçu inexploitable.' }

            Set-UDElement -Id 'request-result' -Content {
                New-UDAlert -Severity success -Title "Demande $($receipt.RequestId)" `
                    -Text "Job $jobId — $($receipt.Status) — $($receipt.Message)"
            }
            Show-UDToast -Title 'Demande traitée' `
                -Message "Reçu $requestId — job $jobId" -Duration 6000
        }
        catch {
            $reference = if ($jobId) { "job $jobId" } else { 'aucun job créé' }
            Set-UDElement -Id 'request-result' -Content {
                New-UDAlert -Severity error -Title "Demande $requestId non aboutie" `
                    -Text "Communiquez au support : $reference."
            }
        }
    }
}
New-UDElement -Id 'request-result' -Tag div
```

Créez `C:\Lab\PSU-Helpdesk\src\apps\HelpdeskHub.ps1` :

```powershell
$UDScriptRoot = $PSScriptRoot
$newRequestPage = New-UDPage -Name 'New Request' -Url '/new-request' `
    -Role 'Helpdesk-Operator' -Content {
        . (Join-Path $UDScriptRoot 'pages\NewRequest.ps1')
    }
New-UDApp -Title 'Helpdesk Hub' -Pages @($newRequestPage)
```

Publiez l'application avec l'environnement intégré de PSU et autorisez `Helpdesk-Operator`.

# Étape 3 — Tester les deux barrières
1. Saisissez `A!`, un nom de deux caractères et une date au-delà de J+90.
2. Soumettez.

**Résultat attendu :** messages de validation et aucun nouveau job PSU.

3. Saisissez `psu-user-NN-04`, `Camille Durand`, `IT`, demain et un commentaire sans donnée sensible.
4. Soumettez et relevez `RequestId` et JobId.

**Résultat attendu :** alerte de succès, job `Completed`, reçu JSON et compte AD désactivé.

# Étape 4 — Corréler les preuves
```powershell
$requestId = '<RequestId affiché>'
$records = @(Get-Content $dataFile -Raw | ConvertFrom-Json)
$record = $records | Where-Object RequestId -eq $requestId
$adUser = Get-ADUser -Identity $record.SamAccountName `
    -Properties Department, Description -Server 'avaedos.lan'

[pscustomobject]@{
    Atelier=4; RequestId=$requestId; ReceiptCount=@($record).Count
    ReceiptStatus=$record.Status; ADDisabled=(-not $adUser.Enabled)
    ADRequestMatch=($adUser.Description -like "*$requestId*")
    ExecutionIdentity=$record.ExecutionIdentity
} | ConvertTo-Json | Set-Content "$repo\evidence\atelier04.json" -Encoding utf8
```

# Diagnostic rapide

| Symptôme | Cause probable | Correction |
|---|---|---|
| validation ignorée | identifiants des contrôles différents de `$EventData` | aligner exactement les noms |
| job créé mais reçu absent | sortie pipeline supprimée ou script en erreur | inspecter statut, Error et Pipeline Output du job |
| écriture JSON refusée | ACL du dossier `data` | accorder `Modify` au compte Run As, pas à tous les utilisateurs |
| doublon de reçu | mise à jour non idempotente | remplacer l'enregistrement portant le même `RequestId` |
| détails techniques visibles | exception affichée directement | montrer seulement RequestId et JobId, conserver l'erreur dans le job |

# Validation finale et point compétences

L'atelier est réussi si une saisie invalide ne lance aucun job et si une saisie valide produit un reçu, un job et un objet AD portant le même `RequestId`. Vous avez séparé validation ergonomique, contrat du script et autorisation de la cible.
