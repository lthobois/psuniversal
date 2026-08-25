---
title: "Atelier 3 — Publier et déléguer un script protégé"
subtitle: "PowerShell Universal — fil rouge Helpdesk Hub"
lang: fr-FR
---

# Situation professionnelle

L'équipe Helpdesk doit créer des comptes de test désactivés sans recevoir de droits directs dans Active Directory. Vous publiez le traitement du module 1, l'exécutez sous une identité technique distincte et limitez cette identité à votre OU `ManagedUsers`.

**Rôle :** administrateur d'automatisation.
**Objectif opérationnel :** déléguer une opération AD bornée, sans exposer le secret.
**Livrable observable :** script publié, job réussi, compte AD désactivé dans la bonne OU et test de refus hors périmètre.

# Préparation
Remplacez `NN` partout. Les artefacts des ateliers 1 et 2 doivent exister. Le formateur fournit `AVAEDOS\svc-psu-ad-NN`. Comme tous les comptes Windows et Active Directory du laboratoire, ce compte utilise le mot de passe `P@ssw0rd`.

```powershell
$trainee = 'NN'
$repo = 'C:\Lab\PSU-Helpdesk'
$targetOU = "OU=ManagedUsers,OU=Stagiaire$trainee,OU=PSU-Lab,DC=avaedos,DC=lan"
$domainDns = 'avaedos.lan'
$runAs = "AVAEDOS\svc-psu-ad-$trainee"

Test-Path "$repo\src\scripts\Invoke-HelpdeskOperation.ps1"
Get-ADOrganizationalUnit -Identity $targetOU -Server $domainDns
Get-Module -ListAvailable ActiveDirectory | Select-Object Name, Version, ModuleBase
```

**Résultat attendu :** fichier présent, OU trouvée et module ActiveDirectory disponible dans l'environnement d'exécution retenu.

# Étape 1 — Déléguer le moindre privilège AD
1. Dans **Utilisateurs et ordinateurs Active Directory**, activez **Fonctionnalités avancées**.
2. Sur votre OU `ManagedUsers`, lancez **Délégation de contrôle**.
3. Ajoutez `AVAEDOS\svc-psu-ad-NN`.
4. Choisissez une tâche personnalisée limitée aux objets **User** de cette OU.
5. Autorisez la création des objets utilisateur et l'écriture des attributs nécessaires : nom, nom affiché, `sAMAccountName`, UPN, service et description.
6. N'accordez aucun droit au niveau de `OU=PSU-Lab`.

**Preuve attendue :** le compte technique peut créer dans `ManagedUsers`, mais pas dans sa OU parente. La vérification négative est réalisée à l'étape 5.

# Étape 2 — Créer le secret et l'environnement
1. Dans PSU, créez le secret `HelpdeskDemoCredential` de type PSCredential avec `AVAEDOS\svc-psu-ad-NN` et le mot de passe `P@ssw0rd`.
2. Créez un environnement externe **Helpdesk-AD** utilisant PowerShell 7 si le module AD y est importable ; sinon utilisez Windows PowerShell 5.1.
3. Associez l'environnement au compte **Run As** contenu dans `HelpdeskDemoCredential`.

Dans une console ouverte sous le compte technique ou par la fonction de test de l'environnement, vérifiez :

```powershell
[Security.Principal.WindowsIdentity]::GetCurrent().Name
Import-Module ActiveDirectory -ErrorAction Stop
Get-Command New-ADUser, Get-ADUser, Get-ADOrganizationalUnit
```

**Résultat attendu :** l'identité est `AVAEDOS\svc-psu-ad-NN`. N'affichez jamais `$Secret:HelpdeskDemoCredential` ni son mot de passe dans un job.

# Étape 3 — Remplacer le module par la version AD
Remplacez entièrement `src\modules\Helpdesk.Automation\Helpdesk.Automation.psm1` par la version autonome suivante. La cible et le domaine restent des paramètres internes imposés par le script publié ; l'opérateur ne les choisit pas.

```powershell
Set-StrictMode -Version 3.0

function Invoke-HelpdeskOperation {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('CreateUser')]
        [string]$Operation = 'CreateUser',
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z][a-z0-9.-]{2,19}$')]
        [string]$SamAccountName,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,
        [ValidateSet('IT', 'Finance', 'HR', 'Operations')]
        [string]$Department = 'IT',
        [Parameter(Mandatory)]
        [ValidatePattern('^HD-[A-Za-z0-9-]{3,48}$')]
        [string]$RequestId,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$TargetOU,
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9.-]+$')]
        [string]$DomainDnsName
    )

    $startedAt = [DateTimeOffset]::UtcNow
    $executionIdentity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    Write-Verbose "Request $RequestId : $Operation pour $SamAccountName, identité $executionIdentity."

    try {
        Import-Module ActiveDirectory -ErrorAction Stop
        $null = Get-ADOrganizationalUnit -Identity $TargetOU `
            -Server $DomainDnsName -ErrorAction Stop

        $existingUsers = @(Get-ADUser `
            -LDAPFilter "(sAMAccountName=$SamAccountName)" `
            -Server $DomainDnsName -ErrorAction Stop)

        if ($existingUsers.Count -gt 0) {
            return [pscustomobject]@{
                PSTypeName='PSUHelpdesk.OperationResult'
                RequestId=$RequestId; Operation=$Operation
                SamAccountName=$SamAccountName; DistinguishedName=$null
                Status='AlreadyExists'
                Message='Cet identifiant est déjà utilisé dans le domaine.'
                ExecutionIdentity=$executionIdentity
                OccurredAtUtc=[DateTimeOffset]::UtcNow
                DurationMs=[Math]::Round(
                    ([DateTimeOffset]::UtcNow-$startedAt).TotalMilliseconds,2)
            }
        }

        $createdUser = New-ADUser -Name $DisplayName -DisplayName $DisplayName `
            -SamAccountName $SamAccountName `
            -UserPrincipalName "$SamAccountName@$DomainDnsName" `
            -Department $Department `
            -Description "Created by PSU request $RequestId" `
            -Path $TargetOU -Server $DomainDnsName -Enabled $false `
            -PassThru -ErrorAction Stop

        [pscustomobject]@{
            PSTypeName='PSUHelpdesk.OperationResult'
            RequestId=$RequestId; Operation=$Operation
            SamAccountName=$createdUser.SamAccountName
            DistinguishedName=$createdUser.DistinguishedName
            Status='Succeeded'; Message='Le compte AD désactivé a été créé.'
            ExecutionIdentity=$executionIdentity
            OccurredAtUtc=[DateTimeOffset]::UtcNow
            DurationMs=[Math]::Round(
                ([DateTimeOffset]::UtcNow-$startedAt).TotalMilliseconds,2)
        }
    }
    catch {
        $safeMessage = "Échec de l'opération $Operation pour $SamAccountName dans la cible autorisée."
        throw [InvalidOperationException]::new($safeMessage,$_.Exception)
    }
    finally {
        Write-Verbose "Fin de la demande $RequestId."
    }
}

Export-ModuleMember -Function Invoke-HelpdeskOperation
```

Analysez le fichier avec `Parser.ParseFile` comme dans l'atelier 1. Ne poursuivez pas si une erreur apparaît.

# Étape 4 — Publier le script
Adaptez le script d'entrée afin de lire les deux variables de plateforme et de les imposer au module :

```powershell
$targetOU = Get-Variable -Name 'HelpdeskManagedUsersOU' -ValueOnly -ErrorAction Stop
$domainDnsName = Get-Variable -Name 'HelpdeskDomainDnsName' -ValueOnly -ErrorAction Stop

$srcRoot = Split-Path -Parent $PSScriptRoot
$modulePath = Join-Path $srcRoot 'modules\Helpdesk.Automation\Helpdesk.Automation.psm1'
Import-Module $modulePath -Force -ErrorAction Stop
Invoke-HelpdeskOperation @PSBoundParameters -TargetOU $targetOU -DomainDnsName $domainDnsName
```

Dans PSU :

1. créez `HelpdeskManagedUsersOU` avec la valeur exacte de `$targetOU` ;
2. créez `HelpdeskDomainDnsName` avec `avaedos.lan` ;
3. publiez `src\scripts\Invoke-HelpdeskOperation.ps1` sous le nom `Invoke-HelpdeskOperation.ps1` ;
4. sélectionnez l'environnement **Helpdesk-AD** et son Run As ;
5. autorisez `Helpdesk-Operator` à l'exécuter, sans droit d'édition.

**Résultat attendu :** le formulaire généré n'expose ni `TargetOU`, ni le domaine, ni le secret.

# Étape 5 — Tester le chemin autorisé et le refus
Lancez le script depuis PSU :

- `SamAccountName` : `psu-user-NN-03` ;
- `DisplayName` : `Utilisateur PSU NN 03` ;
- `Department` : `IT` ;
- `RequestId` : `HD-A3-NN-003`.

Relevez le JobId, puis vérifiez depuis une console d'administration :

```powershell
Get-ADUser -Identity "psu-user-$trainee-03" `
    -Properties Department, Description -Server $domainDns |
    Select-Object SamAccountName, Enabled, DistinguishedName, Department, Description
```

**Résultat attendu :** `Enabled=False`, DN terminé par `$targetOU`, description contenant `HD-A3-NN-003`, et sortie du job indiquant l'identité technique.

Pour le test négatif, le formateur exécute sous `svc-psu-ad-NN` :

```powershell
New-ADUser -Name "psu-denied-$trainee-03" `
    -SamAccountName "psu-denied-$trainee-03" `
    -Path 'OU=PSU-Lab,DC=avaedos,DC=lan' `
    -Server $domainDns -Enabled $false -ErrorAction Stop
```

**Résultat attendu :** accès refusé et aucun objet créé. Un succès invalide la délégation : retirez les droits hérités ou accordés trop haut avant de poursuivre.

# Étape 6 — Produire la preuve
```powershell
$user = Get-ADUser -Identity "psu-user-$trainee-03" `
    -Properties Department, Description -Server $domainDns
$denied = @(Get-ADUser -LDAPFilter "(sAMAccountName=psu-denied-$trainee-03)" `
    -SearchBase 'OU=PSU-Lab,DC=avaedos,DC=lan' -Server $domainDns)

[pscustomobject]@{
    Atelier             = 3
    SamAccountName      = $user.SamAccountName
    Disabled            = -not $user.Enabled
    InAuthorizedOU      = $user.DistinguishedName -like "*,$targetOU"
    RequestIdInAD       = $user.Description -like '*HD-A3-NN-003*'
    OutsideCreationDenied = ($denied.Count -eq 0)
    VerifiedAtUtc       = [DateTimeOffset]::UtcNow.ToString('o')
} | ConvertTo-Json | Set-Content "$repo\evidence\atelier03.json" -Encoding utf8
```

# Diagnostic rapide

| Symptôme | Cause probable | Correction |
|---|---|---|
| `ActiveDirectory` introuvable | environnement PowerShell incompatible | installer/charger RSAT ou utiliser Windows PowerShell 5.1 externe |
| création refusée dans l'OU cible | ACL incomplète | revoir uniquement la délégation sur `ManagedUsers` |
| création possible dans l'OU parente | droit excessif ou hérité | retirer le droit supérieur ; le test négatif doit échouer |
| job exécuté sous le compte PSU | Run As absent | associer l'environnement au secret PSCredential |
| OU visible dans le formulaire | paramètre exposé | fournir la cible par variable de plateforme, pas par saisie |

# Validation finale et point compétences

L'atelier est réussi si un opérateur lance le script sans connaître le secret, si le job s'exécute sous `svc-psu-ad-NN`, si le compte désactivé est créé dans la seule OU autorisée et si la sonde hors périmètre échoue. Conservez l'utilisateur de test : les ateliers 4 à 6 exploiteront ses traces.
