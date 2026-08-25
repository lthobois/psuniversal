---
title: "Atelier 2 — Installer le domaine avaedos.lan et déployer PowerShell Universal Developer"
subtitle: "PowerShell Universal — fil rouge Helpdesk Hub"
lang: fr-FR
---

# Situation professionnelle

Vous construisez l'infrastructure réelle du laboratoire Helpdesk Hub. Un serveur Windows dédié devient contrôleur du domaine `avaedos.lan`, puis la VM PowerShell Universal rejoint ce domaine. L'instance Developer doit fonctionner sous un compte AD, conserver son dépôt sur disque, être accessible par un alias nominatif et ne pas exposer de droit excessif.

**Rôle :** administrateur de plateforme.
**Objectif opérationnel :** installer AD DS et DNS, créer les objets du laboratoire, joindre la VM membre, puis installer, activer et durcir l'instance PowerShell Universal.
**Livrable observable :** domaine `avaedos.lan` opérationnel, VM membre, service PSU sous compte AD, dépôt Git, connexion nominative et matrice d'accès dans `evidence\atelier02-acces.csv`.

# Variables et préparation

Remplacez `NN` par votre numéro de stagiaire dans toutes les valeurs ci-dessous.

**Machine : PSU-DC et PSU-DEV — selon l’étape concernée**

```powershell
$trainee = 'NN'
$domainNetbios = 'AVAEDOS'
$domainDns = 'avaedos.lan'
$domainDn = 'DC=avaedos,DC=lan'
$dcName = 'PSU-DC'
$dcIPv4 = '<adresse IPv4 fixe à relever sur PSU-DC>'
$dcInterface = 'Ethernet' # À adapter au nom réel de l'interface
$psuComputerName = 'PSU-DEV'
$serviceAccount = "$domainNetbios\svc-psu-$trainee"
$labPasswordPlainText = 'P@ssw0rd'
$labPassword = ConvertTo-SecureString $labPasswordPlainText -AsPlainText -Force
$repo = 'C:\Lab\PSU-Helpdesk'
$alias = "psu-dev.$domainDns"
$msi = 'C:\Lab\Install\Devolutions.PowerShellUniversal.2026.2.4.0.msi'
```

Deux machines sont nécessaires sur le même réseau de laboratoire isolé :

- `PSU-DC`, serveur Windows Server avec une adresse IPv4 fixe, destiné à AD DS et DNS ;
- `PSU-DEV`, VM Windows membre destinée à PowerShell Universal Developer.

Le formateur fournit le plan d'adressage, un compte administrateur local sur les deux machines, l'accès Internet nécessaire à l'activation Developer et à la source `winget`, ainsi que le MSI. Les opérations de promotion du domaine sont exécutées sur `PSU-DC`. Les autres opérations sont exécutées sur `PSU-DEV`. Ne promouvez pas la VM PowerShell Universal en contrôleur de domaine.

> **Portée des variables PowerShell :** les variables définies dans une console disparaissent après un redémarrage et ne sont pas transmises à une autre machine. Après chaque redémarrage, exécutez le bloc d'initialisation indiqué dans l'étape avant de poursuivre. Ne recopiez jamais une adresse IPv4 d'exemple : relevez l'adresse réellement affectée à `PSU-DC`.

Dans ce laboratoire isolé, le mot de passe de tous les comptes Windows et Active Directory créés ou utilisés dans l'atelier est `P@ssw0rd`. Le compte Devolutions individuel conserve son propre mot de passe. Cette convention simplifie uniquement la formation : elle est interdite en production et sur tout environnement connecté à des données réelles.

# Étape 1 — Installer la forêt Active Directory `avaedos.lan`

Pourquoi : les authentifications, groupes, comptes de service, délégations et tests Helpdesk doivent s'appuyer sur un annuaire réel. Cette étape est exécutée une seule fois sur `PSU-DC` par le formateur ou par le participant chargé de l'infrastructure.

Sur `PSU-DC`, ouvrez Windows PowerShell en tant qu'administrateur et vérifiez le nom, l'adresse fixe et le serveur DNS configuré :

**Machine : PSU-DC**

```powershell
hostname.exe
Get-NetIPConfiguration -InterfaceAlias $dcInterface
Get-DnsClientServerAddress -InterfaceAlias $dcInterface -AddressFamily IPv4
```

Fixez le mot de passe du compte Administrateur local avant la promotion. Après création de la forêt, ce compte devient `AVAEDOS\Administrator` avec le même mot de passe :

**Machine : PSU-DC**

```powershell
$labPassword = ConvertTo-SecureString 'P@ssw0rd' -AsPlainText -Force
$builtInAdministrator = Get-LocalUser | Where-Object SID -Match '-500$'
$builtInAdministrator | Set-LocalUser -Password $labPassword
```

Si le serveur ne porte pas encore le nom `PSU-DC`, renommez-le puis reconnectez-vous après le redémarrage :

**Machine : PSU-DC**

```powershell
Rename-Computer -NewName $dcName -Restart
```

L'adresse de `PSU-DC` doit être fixe. Après le redémarrage, ouvrez une nouvelle console administrateur, relevez son adresse réelle, puis configurez le serveur pour utiliser son propre service DNS. Si plusieurs adresses valides sont retournées, sélectionnez explicitement celle du réseau de laboratoire :

**Machine : PSU-DC**

```powershell
$dcInterface = 'Ethernet' # À adapter au nom réel de l'interface
$dcAddress = Get-NetIPAddress -InterfaceAlias $dcInterface -AddressFamily IPv4 |
    Where-Object {
        $_.IPAddress -notlike '169.254.*' -and
        -not $_.SkipAsSource
    } |
    Select-Object -First 1

if (-not $dcAddress) {
    throw "Aucune adresse IPv4 exploitable sur l'interface $dcInterface."
}

$dcIPv4 = $dcAddress.IPAddress
$dcAddress | Select-Object InterfaceAlias, IPAddress, PrefixLength, PrefixOrigin
Set-DnsClientServerAddress -InterfaceAlias $dcInterface -ServerAddresses $dcIPv4
```

Notez la valeur de `$dcIPv4` : elle sera demandée sur `PSU-DEV`. Une adresse dont `PrefixOrigin` vaut `Dhcp` n'est pas fixe ; appliquez alors le plan d'adressage du laboratoire avant de promouvoir le serveur.

Installez AD DS et ses outils d'administration :

**Machine : PSU-DC**

```powershell
$feature = Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools
$feature | Select-Object Name, InstallState, RestartNeeded
if (-not $feature.Success) { throw 'Installation du rôle AD DS incomplète.' }
```

Créez la forêt. Comme cette commande peut être lancée dans une nouvelle console, le bloc redéfinit toutes les variables nécessaires. Le mot de passe DSRM du laboratoire utilise également la valeur commune `P@ssw0rd` :

**Machine : PSU-DC**

```powershell
$domainDns = 'avaedos.lan'
$domainNetbios = 'AVAEDOS'
Import-Module ADDSDeployment -ErrorAction Stop
$dsrmPassword = ConvertTo-SecureString 'P@ssw0rd' -AsPlainText -Force
Install-ADDSForest -DomainName $domainDns `
    -DomainNetbiosName $domainNetbios `
    -InstallDns `
    -SafeModeAdministratorPassword $dsrmPassword `
    -Force
```

**Résultat attendu :** le serveur redémarre automatiquement et présente le domaine `AVAEDOS`. Après reconnexion avec `AVAEDOS\Administrator`, contrôlez la forêt, le domaine, le contrôleur et les enregistrements DNS :

**Machine : PSU-DC**

```powershell
Get-ADForest | Select-Object Name, RootDomain, ForestMode
Get-ADDomain | Select-Object DNSRoot, NetBIOSName, DomainMode
Get-ADDomainController | Select-Object HostName, IPv4Address, IsGlobalCatalog
Resolve-DnsName "_ldap._tcp.dc._msdcs.$domainDns" -Type SRV
```

Ne poursuivez pas si `DNSRoot` n'est pas `avaedos.lan`, si `NetBIOSName` n'est pas `AVAEDOS` ou si la résolution SRV échoue.

# Étape 2 — Créer les OU, groupes et comptes du laboratoire

Pourquoi : tous les objets manipulés pendant la formation doivent rester dans une branche isolée et identifiable de l'annuaire.

Sur `PSU-DC`, créez l'arborescence du stagiaire :

**Machine : PSU-DC**

```powershell
Import-Module ActiveDirectory -ErrorAction Stop

$trainee = '01'
$domainDn = 'DC=avaedos,DC=lan'

New-ADOrganizationalUnit -Name 'PSU-Lab' -Path $domainDn -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name "Stagiaire$trainee" -Path "OU=PSU-Lab,$domainDn" -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name 'ManagedUsers' -Path "OU=Stagiaire$trainee,OU=PSU-Lab,$domainDn" -ProtectedFromAccidentalDeletion $true

Get-ADOrganizationalUnit -SearchBase "OU=PSU-Lab,$domainDn" -Filter * | Select-Object Name, DistinguishedName
```

Créez les groupes de sécurité globaux :

**Machine : PSU-DC**

```powershell
New-ADGroup -Name "GG-PSU-Admin-$trainee" -SamAccountName "GG-PSU-Admin-$trainee" -GroupCategory Security -GroupScope Global -Path $traineeOU
New-ADGroup -Name "GG-PSU-HDOp-$trainee" -SamAccountName "GG-PSU-HDOp-$trainee" -GroupCategory Security -GroupScope Global -Path $traineeOU
New-ADGroup -Name "GG-PSU-HDAudit-$trainee" -SamAccountName "GG-PSU-HDAudit-$trainee" -GroupCategory Security -GroupScope Global -Path $traineeOU
```

Créez les trois comptes nominatifs de laboratoire avec le mot de passe commun `P@ssw0rd` :

**Machine : PSU-DC**

```powershell
$labPassword = ConvertTo-SecureString 'P@ssw0rd' -AsPlainText -Force

New-ADUser -Name "Stagiaire $trainee" -SamAccountName "stagiaire$trainee" -UserPrincipalName "stagiaire$trainee@$domainDns" -Path $traineeOU -AccountPassword $labPassword -Enabled $true -ChangePasswordAtLogon $false -AccountNotDelegated $true
New-ADUser -Name "Opérateur Helpdesk $trainee" -SamAccountName "hd-operator-$trainee" -UserPrincipalName "hd-operator-$trainee@$domainDns" -Path $traineeOU -AccountPassword $labPassword -Enabled $true -ChangePasswordAtLogon $false -AccountNotDelegated $true
New-ADUser -Name "Auditeur Helpdesk $trainee" -SamAccountName "hd-auditor-$trainee" -UserPrincipalName "hd-auditor-$trainee@$domainDns" -Path $traineeOU -AccountPassword $labPassword -Enabled $true -ChangePasswordAtLogon $false -AccountNotDelegated $true

Add-ADGroupMember -Identity "GG-PSU-Admin-$trainee" -Members "stagiaire$trainee"
Add-ADGroupMember -Identity "GG-PSU-HDOp-$trainee" -Members "hd-operator-$trainee"
Add-ADGroupMember -Identity "GG-PSU-HDAudit-$trainee" -Members "stagiaire$trainee"
Add-ADGroupMember -Identity "GG-PSU-HDAudit-$trainee" -Members "hd-operator-$trainee"
Add-ADGroupMember -Identity "GG-PSU-HDAudit-$trainee" -Members "hd-auditor-$trainee"
```

**Vérification :**

**Machine : PSU-DC**

```powershell
Get-ADOrganizationalUnit -SearchBase $rootOU -Filter * |
    Select-Object Name, DistinguishedName
Get-ADGroup -SearchBase $traineeOU -Filter 'Name -like "GG-PSU-*"' |
    Select-Object Name, GroupScope
Get-ADUser -SearchBase $traineeOU -Filter * |
    Select-Object SamAccountName, Enabled, DistinguishedName
```

# Étape 3 — Joindre la VM PowerShell Universal au domaine

Avant de passer sur `PSU-DEV`, ouvrez une console administrateur sur `PSU-DC` et relevez l'adresse IPv4 réellement utilisée sur le réseau commun aux deux machines :

**Machine : PSU-DC**

```powershell
$dcInterface = 'Ethernet' # À adapter au nom réel de l'interface
$dcAddress = Get-NetIPAddress -InterfaceAlias $dcInterface -AddressFamily IPv4 |
    Where-Object {
        $_.IPAddress -notlike '169.254.*' -and
        -not $_.SkipAsSource
    } |
    Select-Object -First 1

if (-not $dcAddress) {
    throw "Aucune adresse IPv4 exploitable sur l'interface $dcInterface."
}

$dcIPv4 = $dcAddress.IPAddress
$dcAddress | Select-Object InterfaceAlias, IPAddress, PrefixLength, PrefixOrigin
Resolve-DnsName 'PSU-DC.avaedos.lan' -Type A -Server $dcIPv4 -ErrorAction Stop
Resolve-DnsName '_ldap._tcp.dc._msdcs.avaedos.lan' -Type SRV -Server $dcIPv4 -ErrorAction Stop
```

Notez l'adresse affichée. `PSU-DC` et `PSU-DEV` doivent être raccordés au même commutateur virtuel ou au même réseau de laboratoire. L'adresse affichée par `ipconfig` sur `PSU-DEV` est celle du poste membre : elle ne remplace pas l'adresse de `PSU-DC`.

Sur `PSU-DEV`, ouvrez PowerShell avec le compte administrateur local. Le bloc suivant redéfinit toutes les variables nécessaires dans la console courante. Saisissez l'adresse relevée sur `PSU-DC` lorsque PowerShell la demande :

**Machine : PSU-DEV**

```powershell
$domainDns = 'avaedos.lan'
$domainNetbios = 'AVAEDOS'
$dcName = 'PSU-DC'
$psuComputerName = 'PSU-DEV'
$memberInterface = 'Ethernet' # À adapter au nom réel de l'interface
$dcIPv4 = Read-Host 'Adresse IPv4 relevée sur PSU-DC'

$parsedDcIPv4 = $null
if (
    -not [ipaddress]::TryParse($dcIPv4, [ref]$parsedDcIPv4) -or
    $parsedDcIPv4.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork
) {
    throw "Adresse IPv4 de PSU-DC invalide : $dcIPv4"
}

$labPassword = ConvertTo-SecureString 'P@ssw0rd' -AsPlainText -Force
$builtInAdministrator = Get-LocalUser | Where-Object SID -Match '-500$'
$builtInAdministrator | Set-LocalUser -Password $labPassword

Set-DnsClientServerAddress -InterfaceAlias $memberInterface -ServerAddresses $dcIPv4
Get-DnsClientServerAddress -InterfaceAlias $memberInterface -AddressFamily IPv4

$icmpReachable = Test-Connection -ComputerName $dcIPv4 -Count 2 -Quiet
"Réponse ICMP : $icmpReachable"
Resolve-DnsName "$dcName.$domainDns" -Type A -Server $dcIPv4 -ErrorAction Stop
Resolve-DnsName "_ldap._tcp.dc._msdcs.$domainDns" -Type SRV -Server $dcIPv4 -ErrorAction Stop

$portResults = 53, 88, 135, 389, 445 | ForEach-Object {
    Test-NetConnection -ComputerName $dcIPv4 -Port $_ -WarningAction SilentlyContinue |
        Select-Object ComputerName, RemotePort, TcpTestSucceeded
}
$portResults

if ($portResults.TcpTestSucceeded -contains $false) {
    throw 'Un ou plusieurs ports AD sont inaccessibles. Vérifiez le réseau commun et le pare-feu de PSU-DC.'
}
```

Ne poursuivez pas si la résolution de `PSU-DC.avaedos.lan` ou de l'enregistrement SRV échoue. Un suffixe `mshome.net` peut rester affiché sur une carte Hyper-V ; le contrôle déterminant est que le serveur DNS IPv4 configuré sur `PSU-DEV` soit bien l'adresse réelle de `PSU-DC`.

Joignez la machine et redémarrez-la :

**Machine : PSU-DEV**

```powershell
$joinCredential = [pscredential]::new(
    "$domainNetbios\Administrator",
    (ConvertTo-SecureString 'P@ssw0rd' -AsPlainText -Force)
)
$joinParameters = @{
    DomainName  = $domainDns
    Credential  = $joinCredential
    NewName     = $psuComputerName
    Restart     = $true
    Force       = $true
    ErrorAction = 'Stop'
}
Add-Computer @joinParameters
```

Après le redémarrage, reconnectez-vous avec un administrateur local ou de domaine. Cette nouvelle console ne connaît aucune des variables précédentes : initialisez-les à nouveau et accordez l'administration locale au compte nominatif :

**Machine : PSU-DEV**

```powershell
$trainee = 'NN'
$domainNetbios = 'AVAEDOS'
$domainDns = 'avaedos.lan'
$managedOU = "OU=ManagedUsers,OU=Stagiaire$trainee,OU=PSU-Lab,DC=avaedos,DC=lan"

$localAdministrators = (Get-LocalGroup -SID 'S-1-5-32-544').Name
$member = "$domainNetbios\stagiaire$trainee"
if ($member -notin (Get-LocalGroupMember -Group $localAdministrators).Name) {
    Add-LocalGroupMember -Group $localAdministrators -Member $member
}

whoami.exe
(Get-CimInstance Win32_ComputerSystem) |
    Select-Object Name, Domain, PartOfDomain
```

La jonction au domaine n'installe pas les cmdlets Active Directory sur `PSU-DEV`. Toujours dans la console administrateur, installez les outils RSAT uniquement si le module `ActiveDirectory` est absent. Le bloc sélectionne automatiquement la méthode adaptée à Windows Server ou à Windows 10/11 :

**Machine : PSU-DEV**

```powershell
if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    if (Get-Command Install-WindowsFeature -ErrorAction SilentlyContinue) {
        # Windows Server
        $rsatResult = Install-WindowsFeature -Name RSAT-AD-PowerShell
        if (-not $rsatResult.Success) {
            throw 'Installation de RSAT-AD-PowerShell incomplète.'
        }
    }
    else {
        # Windows 10 ou Windows 11
        $rsat = Get-WindowsCapability -Online |
            Where-Object Name -Like 'Rsat.ActiveDirectory.DS-LDS.Tools*' |
            Select-Object -First 1

        if (-not $rsat) {
            throw 'Fonctionnalité RSAT Active Directory introuvable.'
        }

        if ($rsat.State -ne 'Installed') {
            $rsat = Add-WindowsCapability -Online -Name $rsat.Name
        }
    }
}

Import-Module ActiveDirectory -ErrorAction Stop
Get-Module ActiveDirectory |
    Select-Object Name, Version, ModuleBase
Get-ADOrganizationalUnit -Identity $managedOU -Server $domainDns
```

**Résultat attendu :** `PartOfDomain=True`, domaine `avaedos.lan`, module `ActiveDirectory` chargé et OU `ManagedUsers` trouvée.

Fermez ensuite la session administrateur et reconnectez-vous avec `AVAEDOS\stagiaireNN`, mot de passe `P@ssw0rd`. Ouvrez une nouvelle console PowerShell et validez l'identité ainsi que l'accès à l'annuaire :

**Machine : PSU-DEV**

```powershell
$trainee = 'NN'
$domainDns = 'avaedos.lan'
$managedOU = "OU=ManagedUsers,OU=Stagiaire$trainee,OU=PSU-Lab,DC=avaedos,DC=lan"

whoami.exe
(Get-CimInstance Win32_ComputerSystem) |
    Select-Object Name, Domain, PartOfDomain
Import-Module ActiveDirectory -ErrorAction Stop
Get-ADOrganizationalUnit -Identity $managedOU -Server $domainDns |
    Select-Object Name, DistinguishedName
```

**Résultat attendu :** identité `AVAEDOS\stagiaireNN`, poste `PSU-DEV`, `PartOfDomain=True` et OU `ManagedUsers` trouvée.

# Étape 4 — Installer PowerShell Universal avec l'assistant graphique avancé

Pourquoi : l'installation interactive permet d'observer les choix techniques qui seraient masqués par une installation silencieuse. Le mode avancé rend visibles le type d'installation, le port, le dépôt, la persistance, le service Windows et la télémétrie.

Sur `PSU-DEV`, ouvrez PowerShell en tant qu'administrateur, préparez le dépôt puis lancez le MSI sans option silencieuse :

**Machine : PSU-DEV**

```powershell
$repo = 'C:\Lab\PSU-Helpdesk'
$msi = 'C:\Lab\Install\Devolutions.PowerShellUniversal.2026.2.4.0.msi'
$null = New-Item -ItemType Directory -Path $repo -Force
Start-Process -FilePath 'msiexec.exe' `
    -ArgumentList @('/i', "`"$msi`"") -Verb RunAs -Wait
```

Dans l'assistant :

1. acceptez les conditions de licence après les avoir affichées ;
2. choisissez **Advanced** afin d'afficher toutes les options ;
3. parcourez chaque écran sans utiliser immédiatement les valeurs par défaut ;
4. appliquez les choix du laboratoire ci-dessous ;
5. lancez l'installation et attendez l'écran de confirmation.

Les libellés exacts peuvent varier selon le build du MSI. Identifiez les options par leur fonction :

| Option affichée | Valeur du laboratoire | Interprétation |
|---|---|---|
| Type d'installation | Server | installe le serveur et le service PSU |
| Dossier d'installation | valeur proposée par le MSI | contient les binaires, pas le dépôt |
| Port HTTP | `5000` | port du portail local |
| Repository folder | `C:\Lab\PSU-Helpdesk` | scripts et configuration versionnables |
| Database | SQLite | persistance locale réservée au laboratoire |
| Windows service | installé et démarré automatiquement | hébergement persistant de l'instance |
| Telemetry | désactivée | choix retenu pour la formation |

Avant de cliquer sur **Install**, reformulez la différence entre le dossier des binaires, le dépôt et la base. N'activez pas d'exposition réseau, de certificat ou de base SQL Server qui ne serait pas prévue par le laboratoire.

Après la fermeture de l'assistant, vérifiez l'installation :

**Machine : PSU-DEV**

```powershell
Get-Service -Name PowerShellUniversal -ErrorAction Stop
Get-CimInstance Win32_Service -Filter "Name='PowerShellUniversal'" |
    Select-Object Name, State, StartName, PathName
Get-NetTCPConnection -LocalPort 5000 -State Listen
Test-Path -LiteralPath $repo -PathType Container
```

**Résultat attendu :** service `PowerShellUniversal` présent et démarré, port `5000` à l'écoute et dépôt accessible. Si le service est présent mais arrêté, consultez le journal Système et les journaux PSU avant toute réinstallation.

# Étape 5 — Créer le compte Developer depuis le portail local

Pourquoi : le compte et l'activation Developer sont réalisés après l'installation, depuis le parcours de premier démarrage exposé par l'instance locale.

1. Sur `PSU-DEV`, ouvrez `http://localhost:5000` dans un navigateur récent.
2. Dans l'assistant de premier démarrage, choisissez le parcours **Login with Devolutions Account**.
3. Utilisez l'action de création de compte proposée depuis le portail local.
4. Créez le compte Devolutions individuel avec votre adresse électronique professionnelle ou pédagogique.
5. Définissez le mot de passe personnel du compte Devolutions ; la valeur `P@ssw0rd` ne s'applique pas à ce compte externe.
6. Effectuez la vérification de l'adresse électronique si elle est demandée.
7. Revenez sur `http://localhost:5000`, connectez le compte et terminez l'activation Developer.
8. Ouvrez **Settings > License** et vérifiez que l'édition active est **Developer**.

**Résultat attendu :** le portail local s'ouvre, le compte Devolutions individuel est associé à l'instance et la licence Developer est active. Ne conservez dans `evidence` qu'une preuve d'état ; ne capturez ni mot de passe, ni jeton, ni contenu brut de licence.

# Étape 6 — Imposer une écoute locale
Pourquoi : le laboratoire n'expose pas directement Kestrel sur toutes les interfaces. Localisez le `appsettings.json` réellement utilisé dans le `PathName` du service, sauvegardez-le puis réglez l'URL Kestrel sur `http://127.0.0.1:5000`.

Exemple de section attendue :

```json
{
  "Kestrel": {
    "Endpoints": {
      "HTTP": {
        "Url": "http://127.0.0.1:5000"
      }
    },
    "RedirectToHttps": "false"
  }
}
```

Redémarrez ensuite uniquement le service PSU :

**Machine : PSU-DEV**

```powershell
Restart-Service PowerShellUniversal -ErrorAction Stop
Get-NetTCPConnection -LocalPort 5000 -State Listen |
    Select-Object LocalAddress, LocalPort, OwningProcess
```

**Résultat attendu :** `LocalAddress` vaut `127.0.0.1` ou `::1`. `0.0.0.0` signifie que le durcissement n'est pas appliqué.

# Étape 7 — Préparer le compte de service
Pourquoi : le service ne doit pas dépendre du mot de passe d'un stagiaire.

Créez d'abord le compte dans votre OU. Cette commande est lancée par un administrateur AD si nécessaire :

**Machine : PSU-DC**

```powershell
Import-Module ActiveDirectory -ErrorAction Stop
$serviceSam = "svc-psu-$trainee"
$traineeOU = "OU=Stagiaire$trainee,OU=PSU-Lab,DC=avaedos,DC=lan"
$servicePassword = ConvertTo-SecureString 'P@ssw0rd' -AsPlainText -Force

New-ADUser -Name $serviceSam -SamAccountName $serviceSam `
    -UserPrincipalName "$serviceSam@avaedos.lan" -Path $traineeOU `
    -AccountPassword $servicePassword -Enabled $true `
    -CannotChangePassword $true -PasswordNeverExpires $true `
    -AccountNotDelegated $true `
    -Description 'Compte de service PSU du laboratoire'

Get-ADUser $serviceSam -Properties Enabled,PasswordNeverExpires,AccountNotDelegated |
    Select-Object SamAccountName,Enabled,PasswordNeverExpires,AccountNotDelegated
```

`PasswordNeverExpires` est une simplification de formation ; une production utilise un compte géré compatible ou une rotation supervisée.

1. Ouvrez `secpol.msc`.
2. Dans **Stratégies locales > Attribution des droits utilisateur**, ajoutez `AVAEDOS\svc-psu-NN` à :
   - **Ouvrir une session en tant que service** ;
   - **Ajuster les quotas de mémoire pour un processus** ;
   - **Remplacer un jeton de niveau processus**.
3. N'ajoutez pas ce compte au groupe Administrateurs local.
4. Accordez-lui les droits sur les dossiers nécessaires :

**Machine : PSU-DEV**

```powershell
$null = New-Item -ItemType Directory -Path $repo -Force
$aclPaths = @(
    $repo,
    'C:\ProgramData\UniversalAutomation',
    'C:\ProgramData\PowerShellUniversal'
)
foreach ($path in $aclPaths) {
    if (-not (Test-Path $path -PathType Container)) {
        throw "Dossier requis introuvable : $path"
    }
    icacls.exe $path /grant "${serviceAccount}:(OI)(CI)M" /T
    if ($LASTEXITCODE -ne 0) { throw "Échec ACL sur $path" }
}
```

5. Ouvrez `services.msc`, propriétés de **PowerShell Universal**, onglet **Connexion**.
6. Sélectionnez **Ce compte**, saisissez `AVAEDOS\svc-psu-NN` et le mot de passe `P@ssw0rd`.
7. Redémarrez le service.

**Machine : PSU-DEV**

```powershell
Get-CimInstance Win32_Service -Filter "Name='PowerShellUniversal'" |
    Select-Object Name, State, StartName
Test-Path -LiteralPath $repo -PathType Container
```

**Résultat attendu :** état `Running`, `StartName` égal au compte dédié et dépôt accessible. L'erreur 1069 signale généralement un mot de passe ou un droit de session incorrect. La valeur fixe n'est acceptable que dans ce laboratoire isolé.

# Étape 8 — Initialiser Git

Pourquoi : Git permettra de versionner les scripts et la configuration déclarative du dépôt PSU. Sur `PSU-DEV`, ouvrez PowerShell en tant qu'administrateur et installez Git avec `winget` s'il n'est pas déjà disponible :

**Machine : PSU-DEV**

```powershell
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget est absent de PSU-DEV. Installez App Installer ou utilisez l'image fournie par le formateur."
    }

    winget install --id Git.Git --exact --source winget --scope machine --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) {
        throw "L'installation de Git par winget a échoué avec le code $LASTEXITCODE."
    }

    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = "$machinePath;$userPath"
}

git --version
```

**Résultat attendu :** la commande affiche la version de Git installée. Si `git` reste introuvable malgré une installation réussie, fermez puis rouvrez PowerShell avant de poursuivre.

Initialisez ensuite le dépôt :

**Machine : PSU-DEV**

```powershell
$trainee = 'NN'
$repo = 'C:\Lab\PSU-Helpdesk'
Set-Location -LiteralPath $repo
git init
git config user.name "Stagiaire $trainee"
git config user.email "stagiaire$trainee@avaedos.lan"
$null = New-Item -ItemType Directory -Path '.\evidence' -Force
git status --short
```

**Résultat attendu :** Git est installé et le dépôt est initialisé. La licence, les secrets, les bases SQLite et les journaux ne devront pas être versionnés au module 6.

# Étape 9 — Configurer l'alias, le SPN et Windows SSO
Pourquoi : l'alias nominatif stabilise l'URL et le SPN associe ce nom HTTP au compte qui exécute PSU.

Ajoutez l'alias local au fichier hosts en tant qu'administrateur :

**Machine : PSU-DEV**

```powershell
$hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
$entry = "127.0.0.1`t$alias"
if (-not (Select-String -LiteralPath $hostsPath -SimpleMatch $alias -Quiet)) {
    Add-Content -LiteralPath $hostsPath -Value $entry
}
Resolve-DnsName $alias
```

Faites exécuter par le formateur ou un administrateur du domaine :

**Machine : PSU-DC**

```powershell
setspn.exe -S "HTTP/$alias" "$domainNetbios\svc-psu-$trainee"
setspn.exe -L "$domainNetbios\svc-psu-$trainee"
```

Dans PSU, activez l'authentification Windows et utilisez l'alias `http://psu-dev.avaedos.lan:5000`. Déconnectez-vous puis testez avec `AVAEDOS\stagiaireNN`.

**Résultat attendu :** l'identité nominative est visible dans PSU. Si une invite répétée apparaît, contrôlez d'abord la résolution du nom, l'unicité du SPN et l'utilisation de l'alias plutôt que `localhost`.

# Étape 10 — Créer les rôles et la matrice d'accès
Dans **Security > Roles**, créez :

- `PSU-Admin`, lié à `AVAEDOS\GG-PSU-Admin-NN` ;
- `Helpdesk-Operator`, lié à `AVAEDOS\GG-PSU-HDOp-NN` ;
- `Helpdesk-Auditor`, lié à `AVAEDOS\GG-PSU-HDAudit-NN`.

Conservez le rôle intégré `Administrator` uniquement pour l'administration initiale. N'accordez pas un rôle large à `Domain Users` ou `Authenticated Users`.

**Machine : PSU-DEV**

```powershell
$matrix = @(
    [pscustomobject]@{ Identity="AVAEDOS\stagiaire$trainee"; Expected='PSU-Admin'; Observed='<à compléter>' },
    [pscustomobject]@{ Identity="AVAEDOS\hd-operator-$trainee"; Expected='Helpdesk-Operator'; Observed='<à compléter>' },
    [pscustomobject]@{ Identity="AVAEDOS\hd-auditor-$trainee"; Expected='Helpdesk-Auditor'; Observed='<à compléter>' },
    [pscustomobject]@{ Identity="AVAEDOS\svc-psu-$trainee"; Expected='Aucun accès interactif'; Observed='<à compléter>' }
)
$matrix | Export-Csv "$repo\evidence\atelier02-acces.csv" -NoTypeInformation -Encoding utf8
$matrix
```

# Validation finale

Créez la preuve technique :

**Machine : PSU-DEV**

```powershell
$service = Get-CimInstance Win32_Service -Filter "Name='PowerShellUniversal'"
$listener = Get-NetTCPConnection -LocalPort 5000 -State Listen
$domain = Get-ADDomain -Server $domainDns
$computer = Get-CimInstance Win32_ComputerSystem
$managedOU = "OU=ManagedUsers,OU=Stagiaire$trainee,OU=PSU-Lab,$domainDn"
[pscustomobject]@{
    Atelier          = 2
    VersionTarget    = '2026.2.4.0'
    DomainDnsRoot    = $domain.DNSRoot
    DomainNetbios    = $domain.NetBIOSName
    MemberJoined     = [bool]$computer.PartOfDomain
    MemberDomain     = $computer.Domain
    ManagedOUExists  = [bool](Get-ADOrganizationalUnit -Identity $managedOU -Server $domainDns -ErrorAction SilentlyContinue)
    ServiceState     = $service.State
    ServiceIdentity  = $service.StartName
    LoopbackOnly     = (@($listener.LocalAddress | Where-Object { $_ -notin '127.0.0.1','::1' }).Count -eq 0)
    RepositoryExists = (Test-Path $repo -PathType Container)
    AliasResolved    = [bool](Resolve-DnsName $alias -ErrorAction SilentlyContinue)
    VerifiedAtUtc    = [DateTimeOffset]::UtcNow.ToString('o')
} | ConvertTo-Json | Set-Content "$repo\evidence\atelier02.json" -Encoding utf8
```

L'atelier est validé lorsque le domaine `avaedos.lan` répond avec ses enregistrements DNS, que `PSU-DEV` est membre du domaine, que l'OU du stagiaire existe, que le service tourne sous le compte dédié, que l'écoute est locale, que la licence Developer est active et que la matrice est renseignée.

# Diagnostic rapide

| Symptôme | Cause probable | Vérification / correction |
|---|---|---|
| paramètre `Name`, `DomainName` ou `ComputerName` vide | variables perdues après un redémarrage ou nouvelle console | exécuter le bloc d'initialisation de l'étape dans la console courante, puis contrôler les valeurs avant la commande |
| les tests tentent l'adresse de `PSU-DEV` ou tous les ports échouent | adresse de `PSU-DC` non relevée, machines sur des commutateurs virtuels différents ou pare-feu | relever l'IPv4 sur `PSU-DC`, raccorder les deux machines au même réseau et relancer le bloc de contrôle |
| domaine ou SRV introuvable | DNS du poste membre pointe ailleurs que vers `PSU-DC` | contrôler `Get-DnsClientServerAddress` et résoudre `_ldap._tcp.dc._msdcs.avaedos.lan` |
| jonction au domaine refusée | heure, DNS ou identifiants d'administration incorrects | synchroniser l'heure, vérifier les ports 53/88/389 et retenter avec le compte autorisé |
| module `ActiveDirectory` introuvable sur `PSU-DEV` | outils RSAT non installés par la jonction au domaine | exécuter le bloc conditionnel RSAT dans une console administrateur, puis relancer `Import-Module ActiveDirectory` |
| service arrêté après changement de compte | mot de passe ou droit de service | journal Système, événement Service Control Manager ; corriger sans élargir les droits |
| HTTP 500 ou instance vide | dépôt ou base inaccessible | contrôler `PathName`, ACL du dépôt et journaux PSU |
| invite Windows répétée | nom, zone intranet ou SPN | utiliser l'alias, contrôler `Resolve-DnsName` et `setspn -L` |
| rôle trop large | règle de rôle générique | retirer `Domain Users`/`Authenticated Users`, tester avec un opérateur |
| activation refusée | mauvais compte ou absence d'attribution | vérifier le compte Devolutions individuel et l'édition Developer |
| `winget` introuvable | App Installer absent de `PSU-DEV` | utiliser l'image de laboratoire prévue ou installer App Installer avant de reprendre l'étape Git |
| `git` introuvable après l'installation | variable `PATH` de la console non actualisée | exécuter le rafraîchissement inclus dans le bloc ou rouvrir PowerShell, puis lancer `git --version` |

# Point compétences

Vous savez distinguer compte de licence, compte du service Windows et identités d'accès, puis prouver une installation reproductible sans considérer la configuration de laboratoire comme une architecture de production.
