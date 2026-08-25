---
title: "Atelier 6 — Intégrer, auditer et préparer la mise en production"
subtitle: "PowerShell Universal — fil rouge Helpdesk Hub"
lang: fr-FR
---

# Situation professionnelle

Helpdesk Hub fonctionne, mais une application fonctionnelle n'est pas encore une application exploitable en production. Vous devez séparer les capacités, tester les accès directs, corréler l'appelant, le job, le reçu et l'objet AD, puis figer une version sans secret.

**Rôle :** administrateur sécurité et responsable de promotion.
**Objectif opérationnel :** démontrer la défense en profondeur et produire un dossier de promotion réversible.
**Livrable observable :** matrice RBAC, preuve d'audit de bout en bout, commit Git propre, checklist et plan de retour arrière.

# Préparation
Remplacez `NN`. Les ateliers 1 à 5 doivent être validés.

```powershell
$trainee = 'NN'
$repo = 'C:\Lab\PSU-Helpdesk'
$targetOU = "OU=ManagedUsers,OU=Stagiaire$trainee,OU=PSU-Lab,DC=avaedos,DC=lan"
$evidencePath = "$repo\evidence"

Get-Service PowerShellUniversal
git -C $repo status --short
Get-ChildItem $evidencePath -Filter 'atelier0*.json' | Sort-Object Name
```

Comptes requis :

- `AVAEDOS\stagiaireNN`, administrateur PSU ;
- `AVAEDOS\hd-operator-NN`, opérateur ;
- un compte affecté au rôle auditeur par le formateur ;
- `AVAEDOS\svc-psu-NN`, service de plateforme ;
- `AVAEDOS\svc-psu-ad-NN`, identité d'exécution AD.

# Étape 1 — Séparer les capacités
Dans PSU, créez ou vérifiez trois rôles :

- `PSU-Admin` : administration de l'instance ;
- `Helpdesk-Operator` : création d'une demande ;
- `Helpdesk-Auditor` : consultation des indicateurs et des opérations.

L'opérateur reçoit `Helpdesk-Operator` **et** `Helpdesk-Auditor`. L'auditeur ne reçoit que `Helpdesk-Auditor`. L'administrateur conserve les deux rôles applicatifs en plus de son rôle d'administration.

Remplacez l'assemblage des pages dans `HelpdeskHub.ps1` :

```powershell
$pages = @()
$pages += New-UDPage -Name 'Home' -Url '/' -DefaultHomePage `
    -Role 'Helpdesk-Auditor' -Content {
        . (Join-Path $UDScriptRoot 'pages\Home.ps1')
    }
$pages += New-UDPage -Name 'New Request' -Url '/new-request' `
    -Role 'Helpdesk-Operator' -Content {
        . (Join-Path $UDScriptRoot 'pages\NewRequest.ps1')
    }
$pages += New-UDPage -Name 'Operations' -Url '/operations' `
    -Role 'Helpdesk-Auditor' -Content {
        . (Join-Path $UDScriptRoot 'pages\Operations.ps1')
    }

$navigation = {
    New-UDListItem -Label 'Accueil' -Href '/'
    if ('Helpdesk-Operator' -in $Roles -or 'PSU-Admin' -in $Roles) {
        New-UDListItem -Label 'Nouvelle demande' -Href '/new-request'
    }
    New-UDListItem -Label 'Opérations' -Href '/operations'
}
```

La navigation améliore l'ergonomie ; elle ne remplace pas le rôle porté par chaque page.

# Étape 2 — Tester les accès positifs et négatifs
Ouvrez une session privée pour chaque identité et renseignez la matrice :

| Identité | `/` | `/new-request` | `/operations` | Administration PSU |
|---|---:|---:|---:|---:|
| auditeur | autorisé | refusé | autorisé | refusé |
| opérateur | autorisé | autorisé | autorisé | refusé |
| administrateur | autorisé | autorisé | autorisé | autorisé |

Testez chaque URL en la saisissant directement, même si le lien est masqué. Capturez pour chaque refus le code HTTP ou l'écran d'interdiction, sans capturer de mot de passe.

Créez `evidence\atelier06-rbac.csv` :

```powershell
$rbac = @(
    [pscustomobject]@{Identity='Auditor';Url='/';Expected='Allow';Observed='<à compléter>'},
    [pscustomobject]@{Identity='Auditor';Url='/new-request';Expected='Deny';Observed='<à compléter>'},
    [pscustomobject]@{Identity='Auditor';Url='/operations';Expected='Allow';Observed='<à compléter>'},
    [pscustomobject]@{Identity='Operator';Url='/new-request';Expected='Allow';Observed='<à compléter>'},
    [pscustomobject]@{Identity='Operator';Url='/admin';Expected='Deny';Observed='<à compléter>'}
)
$rbac | Export-Csv "$evidencePath\atelier06-rbac.csv" -NoTypeInformation -Encoding utf8
```

Un seul accès inattendu invalide l'étape. Corrigez la règle de rôle, republiez, déconnectez la session et retestez l'URL directe.

# Étape 3 — Enrichir le reçu à la source
Dans `Invoke-HelpdeskOperation.ps1`, lisez le contexte du job après les variables de plateforme :

```powershell
$jobContext = Get-Variable -Name 'UAJob' -ValueOnly -ErrorAction Stop
$requestedBy = [string]$jobContext.Identity.Name
$jobId = [long]$jobContext.Id
$jobRunId = if ($null -eq $jobContext.RunId) {
    $null
} else {
    ([guid]$jobContext.RunId).ToString()
}
if ([string]::IsNullOrWhiteSpace($requestedBy)) {
    throw [InvalidOperationException]::new("L'identité de l'appelant PSU est absente.")
}
```

Ajoutez au reçu de succès et au reçu d'échec :

```powershell
JobId       = $jobId
JobRunId    = $jobRunId
RequestedBy = $requestedBy
```

Écrivez également une trace structurée, sans commentaire ni secret :

```powershell
$auditMessage = ('RequestId={0}; JobId={1}; RequestedBy={2}; ' +
    'Status={3}; SamAccountName={4}') -f `
    $RequestId, $jobId, $requestedBy, $receipt.Status, $receipt.SamAccountName

Write-PSULog -Feature 'Helpdesk' -Resource 'Invoke-HelpdeskOperation.ps1' `
    -Level Information -Message $auditMessage
```

**Résultat attendu :** le reçu distingue `RequestedBy` de `ExecutionIdentity`. Le premier est l'opérateur authentifié ; le second reste `AVAEDOS\svc-psu-ad-NN`.

# Étape 4 — Publier le contrôle d'audit
Créez `src\scripts\Get-HelpdeskAuditEvidence.ps1` :

```powershell
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateRange(1,[long]::MaxValue)][long]$JobId,
    [Parameter(Mandatory)][ValidatePattern('^HD-[A-Za-z0-9-]{3,48}$')][string]$RequestId
)
Set-StrictMode -Version 3.0

$dataPath = Get-Variable HelpdeskRequestDataPath -ValueOnly -ErrorAction Stop
$targetOU = Get-Variable HelpdeskManagedUsersOU -ValueOnly -ErrorAction Stop
$domainDns = Get-Variable HelpdeskDomainDnsName -ValueOnly -ErrorAction Stop
Import-Module ActiveDirectory -ErrorAction Stop

$job = Get-PSUJob -Id $JobId -Integrated -ErrorAction Stop
$pipeline = @(Get-PSUJobPipelineOutput -JobId $JobId -Integrated -ErrorAction Stop)
$pipelineReceipt = @($pipeline | Where-Object RequestId -eq $RequestId) |
    Select-Object -Last 1
if (-not $pipelineReceipt) { throw "Aucun reçu dans le job pour $RequestId." }

$records = @(Get-Content $dataPath -Raw -ErrorAction Stop |
    ConvertFrom-Json -ErrorAction Stop)
$fileRecords = @($records | Where-Object RequestId -eq $RequestId)
if ($fileRecords.Count -ne 1) { throw "Le fichier doit contenir un seul reçu." }
$fileReceipt = $fileRecords[0]

$adUser = Get-ADUser -Identity ([string]$fileReceipt.SamAccountName) `
    -Server $domainDns -Properties Description,Enabled -ErrorAction Stop
$expectedDescription = "Created by PSU request $RequestId"
$expectedCaller = [string]$job.Identity.Name

[pscustomobject]@{
    PSTypeName='PSUHelpdesk.AuditEvidence'; RequestId=$RequestId; JobId=$JobId
    JobStatus=[string]$job.Status; RequestedBy=$expectedCaller
    ExecutionIdentity=[string]$fileReceipt.ExecutionIdentity
    SamAccountName=[string]$fileReceipt.SamAccountName
    DistinguishedName=$adUser.DistinguishedName
    JobCompleted=([string]$job.Status -eq 'Completed')
    PipelineRequestMatch=([string]$pipelineReceipt.RequestId -eq $RequestId)
    FileRequestMatch=([string]$fileReceipt.RequestId -eq $RequestId)
    FileJobMatch=([long]$fileReceipt.JobId -eq $JobId)
    CallerMatch=([string]$fileReceipt.RequestedBy -eq $expectedCaller)
    ResultMatch=([string]$fileReceipt.Status -eq [string]$pipelineReceipt.Status)
    ADDescriptionMatch=([string]$adUser.Description -eq $expectedDescription)
    ADTargetMatch=($adUser.DistinguishedName -like "*,$targetOU")
    ADAccountDisabled=(-not [bool]$adUser.Enabled)
    VerifiedAtUtc=[DateTimeOffset]::UtcNow.ToString('o')
}
```

Publiez ce script avec un accès réservé à `PSU-Admin`. Il utilise les fonctions de gestion intégrées, mais l'accès AD de lecture doit être disponible dans son environnement.

# Étape 5 — Produire une chaîne de preuves
Connectez-vous comme opérateur et créez `psu-user-NN-06`. Relevez le RequestId et le JobId. Connectez-vous ensuite comme administrateur :

```powershell
$requestId = '<RequestId relevé>'
$jobId = [long]'<JobId relevé>'
$audit = Invoke-PSUScript -Name 'Get-HelpdeskAuditEvidence.ps1' `
    -Parameters @{RequestId=$requestId;JobId=$jobId} `
    -Integrated -Wait -ErrorAction Stop
$audit
$audit | ConvertTo-Json -Depth 4 |
    Set-Content "$evidencePath\atelier06-audit.json" -Encoding utf8
```

**Résultat attendu :** toutes les propriétés se terminant par `Match`, `Completed` ou `Disabled` valent `True`. Contrôlez aussi que `RequestedBy` est l'opérateur et `ExecutionIdentity` le compte technique AD.

Une discordance doit être diagnostiquée par la première rupture de chaîne : job, pipeline, fichier, identité, OU ou description AD.

# Étape 6 — Exclure les secrets et figer la version
Créez `.gitignore` à la racine :

```gitignore
/data/helpdesk-requests.json
/evidence/*
!/evidence/.gitkeep
/appsettings.json
/.universal/licenses.ps1
*.db
*.db-shm
*.db-wal
*.log
*.pfx
*.key
*.pem
.env
.env.*
```

Créez le fichier vide `evidence\.gitkeep`, puis examinez avant d'indexer :

```powershell
Set-Location $repo
git status --short
git diff --check
git grep -n -I -E `
    'ConvertTo-SecureString.+AsPlainText|BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY'
git add -- '.universal' 'src' 'ops' '.gitignore' 'evidence/.gitkeep'
git diff --cached --check
git diff --cached --stat
git diff --cached
```

Si une donnée sensible ou locale apparaît, retirez le fichier de l'index avec `git restore --staged -- <fichier>`, corrigez `.gitignore` et recommencez la revue. Lorsque la revue est propre :

```powershell
git commit -m 'Secure Helpdesk Hub and prepare promotion'
$commitId = git rev-parse HEAD
git status --short
$commitId | Set-Content "$evidencePath\atelier06-commit.txt" -Encoding ascii
```

**Résultat attendu :** identifiant de commit non vide et arbre de travail propre, hors données explicitement ignorées.

# Étape 7 — Construire la checklist et le retour arrière
Créez `ops\promotion-checklist.md` et cochez uniquement les éléments prouvés :

```markdown
# Promotion Helpdesk Hub

## Avant la fenêtre
- [ ] version PSU cible et licence de production confirmées
- [ ] sauvegarde de la base et du dépôt testée
- [ ] variables, secrets et certificats créés dans la cible
- [ ] comptes de service et droits de session validés
- [ ] ACL AD limitées à l'OU cible
- [ ] commit candidat relu et identifié
- [ ] tests positifs et négatifs approuvés

## Pendant la promotion
- [ ] fenêtre de changement ouverte
- [ ] commit candidat déployé
- [ ] configuration spécifique à l'environnement appliquée
- [ ] service et URL de santé vérifiés

## Après la promotion
- [ ] authentification et RBAC contrôlés
- [ ] opération synthétique réussie
- [ ] chaîne RequestId/JobId/reçu/AD vérifiée
- [ ] journaux exempts de secret
- [ ] décision de clôture enregistrée
```

Créez `ops\rollback.md` :

```markdown
# Retour arrière Helpdesk Hub

1. arrêter les nouvelles soumissions ;
2. relever le commit et la configuration en échec ;
3. restaurer la sauvegarde de configuration et de base validée ;
4. redéployer le dernier commit approuvé ;
5. redémarrer et vérifier le service ;
6. exécuter les tests d'accès et une opération synthétique ;
7. consigner la décision et conserver les preuves.

Le retour arrière est déclenché en cas d'échec d'authentification, de droit excessif,
de perte de traçabilité, d'échec de migration ou d'indisponibilité persistante.
```

Dans le laboratoire Git uniquement, la commande de retour sur un commit déjà partagé serait :

```powershell
git log --oneline -5
git show --stat '<commit à annuler>'
# Exécuter seulement après décision de retour arrière :
# git revert --no-edit '<commit à annuler>'
```

Ne lancez pas `git revert` pendant l'atelier : la préparation du geste est la preuve attendue.

# Validation finale
```powershell
$auditChecks = $audit.PSObject.Properties |
    Where-Object Name -match '(Match|Completed|Disabled)$'
$proof = [pscustomobject]@{
    Atelier=6
    RBACRecorded=(Test-Path "$evidencePath\atelier06-rbac.csv")
    AuditAllTrue=(@($auditChecks | Where-Object Value -ne $true).Count -eq 0)
    CommitId=(Get-Content "$evidencePath\atelier06-commit.txt" -Raw).Trim()
    ChecklistExists=(Test-Path "$repo\ops\promotion-checklist.md")
    RollbackExists=(Test-Path "$repo\ops\rollback.md")
    VerifiedAtUtc=[DateTimeOffset]::UtcNow.ToString('o')
}
$proof | ConvertTo-Json | Set-Content "$evidencePath\atelier06.json" -Encoding utf8
$proof
```

# Diagnostic rapide

| Symptôme | Cause probable | Interprétation / correction |
|---|---|---|
| lien masqué mais URL accessible | navigation confondue avec autorisation | ajouter le rôle à la page et retester l'URL directe |
| `RequestedBy` égale le compte technique | identité du job mal lue | utiliser `UAJob.Identity.Name`, pas l'identité Windows du processus |
| `FileJobMatch=False` | ancien format de reçu ou mauvaise référence | republier le script enrichi et créer une nouvelle demande |
| `ADTargetMatch=False` | cible imposée incorrecte ou droit excessif | bloquer la promotion et corriger variable/ACL |
| secret dans `git diff --cached` | fichier sensible indexé | retirer de l'index, ignorer, renouveler le secret si exposé |
| retour arrière impraticable | sauvegarde ou commit de référence absent | ne pas promouvoir tant que restauration et version ne sont pas identifiées |

# Point compétences

Vous savez désormais distinguer l'appelant et l'identité d'exécution, contrôler les capacités par rôle, tester les accès directs, corréler une opération de bout en bout et préparer une promotion réversible. La checklist n'autorise pas à elle seule une production : l'édition Developer, SQLite et l'architecture locale restent des choix de laboratoire à remplacer ou valider pour la cible réelle.

