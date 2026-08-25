---
title: "Atelier 1 — Fiabiliser un traitement PowerShell"
subtitle: "PowerShell Universal — fil rouge Helpdesk Hub"
lang: fr-FR
---

# Situation professionnelle

Vous êtes l'administrateur chargé de préparer le traitement qui sera ensuite publié dans PowerShell Universal. Le prototype actuel lit au clavier, écrit uniquement du texte et dépend d'un état global. Vous devez le transformer en composant appelable sans interaction.

**Rôle :** développeur PowerShell.
**Objectif opérationnel :** obtenir une commande paramétrée, testable et capable de retourner un objet structuré.
**Livrable observable :** deux fichiers sous `C:\Lab\PSU-Helpdesk\src`, trois résultats de test et une preuve JSON.

# Préparation
Vous devez disposer de PowerShell 7 et d'un accès en écriture à `C:\Lab`. Cet atelier ne contacte pas Active Directory : les opérations sont simulées.

Ouvrez PowerShell 7 et vérifiez l'environnement :

```powershell
$PSVersionTable.PSVersion
$PSVersionTable.PSEdition
Get-Command pwsh -ErrorAction Stop
```

**Résultat attendu :** `PSEdition` vaut `Core` et la commande `pwsh` est trouvée. Si ce n'est pas le cas, utilisez le poste ou la VM indiqué par le formateur.

# Étape 1 — Préparer l'arborescence
Pourquoi : séparer le script d'entrée du module métier évite de dupliquer la logique lors de la publication dans PSU.

```powershell
$labRoot = 'C:\Lab\PSU-Helpdesk'
$paths = @(
    "$labRoot\src\scripts",
    "$labRoot\src\modules\Helpdesk.Automation",
    "$labRoot\evidence"
)
$null = New-Item -ItemType Directory -Path $paths -Force
$paths | ForEach-Object { Test-Path -LiteralPath $_ -PathType Container }
```

**Résultat attendu :** trois valeurs `True`. Une valeur `False` indique généralement un chemin mal saisi ou un droit d'écriture insuffisant.

# Étape 2 — Créer le module métier
Pourquoi : la fonction avancée porte le contrat d'entrée, la gestion des erreurs et le contrat de sortie.

Créez `C:\Lab\PSU-Helpdesk\src\modules\Helpdesk.Automation\Helpdesk.Automation.psm1` avec ce contenu :

```powershell
Set-StrictMode -Version 3.0

function Invoke-HelpdeskOperation {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('CreateUser', 'ResetPassword')]
        [string]$Operation,

        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z][a-z0-9.-]{2,19}$')]
        [string]$SamAccountName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,

        [ValidateSet('IT', 'Finance', 'HR', 'Operations')]
        [string]$Department = 'IT',

        [ValidateNotNullOrEmpty()]
        [string]$RequestId = ('HD-{0:yyyyMMddHHmmss}-{1}' -f
            (Get-Date), (Get-Random -Minimum 100 -Maximum 999)),

        [switch]$SimulateFailure
    )

    $startedAt = [DateTimeOffset]::UtcNow
    Write-Verbose "Début de $Operation pour $SamAccountName."

    try {
        if ($SimulateFailure) {
            throw [InvalidOperationException]::new(
                "Échec Helpdesk simulé pour $SamAccountName."
            )
        }

        $message = switch ($Operation) {
            'CreateUser' { "La création de $SamAccountName a été simulée." }
            'ResetPassword' { "La réinitialisation de $SamAccountName a été simulée." }
        }

        $resultData = [ordered]@{
            PSTypeName     = 'PSUHelpdesk.OperationResult'
            RequestId      = $RequestId
            Operation      = $Operation
            SamAccountName = $SamAccountName
            DisplayName    = $DisplayName
            Department     = $Department
            Status         = 'Succeeded'
            Message        = $message
            ErrorType      = $null
            OccurredAtUtc  = [DateTimeOffset]::UtcNow
            DurationMs     = 0
        }
    }
    catch [InvalidOperationException] {
        $resultData = [ordered]@{
            PSTypeName     = 'PSUHelpdesk.OperationResult'
            RequestId      = $RequestId
            Operation      = $Operation
            SamAccountName = $SamAccountName
            DisplayName    = $DisplayName
            Department     = $Department
            Status         = 'Failed'
            Message        = $_.Exception.Message
            ErrorType      = $_.Exception.GetType().FullName
            OccurredAtUtc  = [DateTimeOffset]::UtcNow
            DurationMs     = 0
        }
    }
    catch {
        throw
    }
    finally {
        Write-Verbose "Fin de $Operation pour $SamAccountName."
    }

    $resultData['DurationMs'] = [Math]::Round(
        ([DateTimeOffset]::UtcNow - $startedAt).TotalMilliseconds, 2
    )
    [pscustomobject]$resultData
}

Export-ModuleMember -Function Invoke-HelpdeskOperation
```

Vérifiez la syntaxe et l'export :

```powershell
$modulePath = 'C:\Lab\PSU-Helpdesk\src\modules\Helpdesk.Automation\Helpdesk.Automation.psm1'
$tokens = $null; $errors = $null
$null = [Management.Automation.Language.Parser]::ParseFile(
    $modulePath, [ref]$tokens, [ref]$errors
)
$errors
Import-Module $modulePath -Force -ErrorAction Stop
Get-Command Invoke-HelpdeskOperation | Select-Object Name, CommandType, Source
```

**Résultat attendu :** aucune erreur de syntaxe et une commande de type `Function`. Une erreur de parse doit être corrigée à la ligne signalée avant de continuer.

# Étape 3 — Créer le script d'entrée
Créez `C:\Lab\PSU-Helpdesk\src\scripts\Invoke-HelpdeskOperation.ps1` :

```powershell
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('CreateUser', 'ResetPassword')]
    [string]$Operation,
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z][a-z0-9.-]{2,19}$')]
    [string]$SamAccountName,
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$DisplayName,
    [ValidateSet('IT', 'Finance', 'HR', 'Operations')]
    [string]$Department = 'IT',
    [ValidateNotNullOrEmpty()]
    [string]$RequestId,
    [switch]$SimulateFailure
)

$srcRoot = Split-Path -Parent $PSScriptRoot
$modulePath = Join-Path $srcRoot 'modules\Helpdesk.Automation\Helpdesk.Automation.psm1'
Import-Module $modulePath -Force -ErrorAction Stop
Invoke-HelpdeskOperation @PSBoundParameters
```

**Vérification :** analysez ce second fichier avec `Parser.ParseFile` comme précédemment. L'absence d'erreur prouve seulement la syntaxe ; les tests suivants valident le comportement.

# Étape 4 — Prouver les trois chemins
```powershell
Set-Location 'C:\Lab\PSU-Helpdesk'
$script = '.\src\scripts\Invoke-HelpdeskOperation.ps1'

$success = & $script -Operation CreateUser -SamAccountName 'psu-user-NN-01' `
    -DisplayName 'Alice Martin' -Department IT -RequestId 'HD-A1-NN-001' -Verbose

$controlledFailure = & $script -Operation CreateUser -SamAccountName 'psu-user-NN-02' `
    -DisplayName 'Bob Durand' -Department Finance -RequestId 'HD-A1-NN-002' `
    -SimulateFailure

try {
    & $script -Operation CreateUser -SamAccountName 'A!' `
        -DisplayName 'Entrée invalide' -RequestId 'HD-A1-NN-003'
}
catch {
    $validationError = $_.Exception.Message
}

$success | Format-List
$controlledFailure | Format-List RequestId, Status, Message, ErrorType
$validationError
```

**Résultats attendus :** le premier statut est `Succeeded`, le deuxième `Failed` avec un `ErrorType`, et le troisième appel est bloqué avant le traitement.

Créez la preuve :

```powershell
$proof = [pscustomobject]@{
    Atelier             = 1
    SuccessStructured   = ($success.PSTypeNames -contains 'PSUHelpdesk.OperationResult')
    SuccessStatus       = $success.Status
    FailureStatus       = $controlledFailure.Status
    ValidationBlocked   = -not [string]::IsNullOrWhiteSpace($validationError)
    VerifiedAtUtc       = [DateTimeOffset]::UtcNow.ToString('o')
}
$proof | ConvertTo-Json | Set-Content '.\evidence\atelier01.json' -Encoding utf8
$proof
```

# Validation finale

L'atelier est réussi si les quatre propriétés suivantes sont vraies : type structuré, succès métier, échec contrôlé et validation bloquante. Conservez les fichiers : ils seront publiés au module 3.

# Diagnostic rapide

| Symptôme | Cause probable | Correction |
|---|---|---|
| `Import-Module` échoue | chemin ou nom de dossier incorrect | comparer le chemin avec l'arborescence cible |
| `RequestId` est demandé malgré sa valeur par défaut | le script d'entrée transmet une valeur vide | omettre `-RequestId` ou fournir une valeur |
| aucune propriété exploitable | usage de `Write-Host` à la place d'un objet | laisser `[pscustomobject]$resultData` dans le pipeline |
| `A!` n'est pas rejeté | attribut `ValidatePattern` absent | restaurer le contrat du paramètre |

# Point compétences

Vous savez désormais expliciter les entrées, isoler la logique dans un module, distinguer erreur contrôlée et erreur inattendue, et produire un résultat consommable par PowerShell Universal.
