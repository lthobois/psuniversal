Voici un mini portail d’exploitation IT avec plusieurs pages, plusieurs widgets, des actions réellement exécutées côté PowerShell, et un filtrage fonctionnel selon les rôles PSU.

Avec des composants simples et documentés du Portal : `Button`, `Alert`, `Dynamic`, `$Message` et la navigation. Le composant `Dynamic` exécute bien une fonction PowerShell pour générer dynamiquement du contenu PSBlazor, et `$Message` permet d’afficher des retours utilisateur. ([PowerShell Universal Documentation][1])

# Architecture finale

Crée ces **3 pages** :

| Page             | Usage                     | Rôle                        |
| ---------------- | ------------------------- | --------------------------- |
| `Accueil`        | Vue générale du portail   | Tous                        |
| `Exploitation`   | Diagnostic du serveur PSU | `Operator`, `Administrator` |
| `Administration` | Actions sensibles         | `Administrator`             |

Et ces **6 widgets** :

| Widget                  | Page           |
| ----------------------- | -------------- |
| `Bienvenue`             | Accueil        |
| `IdentiteUtilisateur`   | Accueil        |
| `EtatServeur`           | Exploitation   |
| `InformationsSysteme`   | Exploitation   |
| `ServicesWindows`       | Exploitation   |
| `ActionsAdministration` | Administration |

Le résultat logique sera :

```text
PORTAL PSU

├── Accueil
│   ├── Bienvenue
│   └── Identité utilisateur
│
├── Exploitation
│   ├── État serveur
│   ├── Informations système
│   └── Services Windows
│
└── Administration
    └── Actions Administration
```

---

# 1. Widget `Bienvenue`

## Razor

```razor
<Alert Message="Bienvenue sur le portail d'administration PowerShell Universal." />

<Button OnClick="ShowWelcome">
    Tester le portail
</Button>
```

## PowerShell

```powershell
function ShowWelcome {

    $Message.Success(
        "Le Portal PowerShell Universal fonctionne correctement."
    )
}
```

---

# 2. Widget `IdentiteUtilisateur`

Ce widget montre surtout **qui exécute réellement le code PowerShell**.

## Razor

```razor
<Button OnClick="ShowIdentity">
    Afficher l'identité d'exécution
</Button>

<Dynamic Function="RenderIdentity" />
```

## PowerShell

```powershell
function ShowIdentity {

    $Identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()

    $Message.Info(
        "Identité PowerShell : $($Identity.Name)"
    )
}


function RenderIdentity {

    $Identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()

    $ComputerName = $env:COMPUTERNAME

    "<Alert Message='Serveur : $ComputerName | Compte : $($Identity.Name)' />"
}
```

Cela te permet immédiatement de voir la différence entre :

```text
Utilisateur connecté au Portal
```

et :

```text
Compte qui exécute réellement PowerShell
```

Ce point est particulièrement intéressant pour démontrer la délégation de droits.

---

# 3. Widget `EtatServeur`

## Razor

```razor
<Button OnClick="TestLocalServer">
    Tester le serveur PSU
</Button>

<Dynamic Function="RenderServerStatus" />
```

## PowerShell

```powershell
function TestLocalServer {

    $ComputerName = $env:COMPUTERNAME

    $Result = Test-Connection `
        -ComputerName $ComputerName `
        -Count 1 `
        -Quiet `
        -ErrorAction SilentlyContinue

    if ($Result) {

        $Message.Success(
            "$ComputerName répond correctement."
        )

    }
    else {

        $Message.Error(
            "$ComputerName ne répond pas au ping."
        )
    }
}


function RenderServerStatus {

    $ComputerName = $env:COMPUTERNAME

    $Result = Test-Connection `
        -ComputerName $ComputerName `
        -Count 1 `
        -Quiet `
        -ErrorAction SilentlyContinue

    if ($Result) {

        "<Alert Message='$ComputerName : serveur accessible' />"

    }
    else {

        "<Alert Message='$ComputerName : serveur inaccessible' />"

    }
}
```

---

# 4. Widget `InformationsSysteme`

Celui-ci récupère de vraies informations Windows.

## Razor

```razor
<Button OnClick="ShowSystemInfo">
    Actualiser les informations
</Button>

<Dynamic Function="RenderSystemInfo" />
```

## PowerShell

```powershell
function Get-SystemInformation {

    $OS = Get-CimInstance `
        -ClassName Win32_OperatingSystem

    $ComputerSystem = Get-CimInstance `
        -ClassName Win32_ComputerSystem

    $MemoryGB = [Math]::Round(
        $ComputerSystem.TotalPhysicalMemory / 1GB,
        2
    )

    $Uptime = (Get-Date) - $OS.LastBootUpTime

    [PSCustomObject]@{
        ComputerName = $env:COMPUTERNAME
        OperatingSystem = $OS.Caption
        Version = $OS.Version
        MemoryGB = $MemoryGB
        UptimeDays = [Math]::Round(
            $Uptime.TotalDays,
            1
        )
    }
}


function ShowSystemInfo {

    try {

        $Info = Get-SystemInformation

        $Message.Info(
            "$($Info.ComputerName) | RAM : $($Info.MemoryGB) Go | Uptime : $($Info.UptimeDays) jours"
        )

    }
    catch {

        $Message.Error(
            $_.Exception.Message
        )

    }
}


function RenderSystemInfo {

    try {

        $Info = Get-SystemInformation

        @"
<Stack>
    <Alert Message='Serveur : $($Info.ComputerName)' />
    <Alert Message='OS : $($Info.OperatingSystem)' />
    <Alert Message='Version : $($Info.Version)' />
    <Alert Message='Mémoire : $($Info.MemoryGB) Go' />
    <Alert Message='Uptime : $($Info.UptimeDays) jours' />
</Stack>
"@

    }
    catch {

        "<Alert Message='Impossible de récupérer les informations système.' />"

    }
}
```

Le `Dynamic` retourne ici directement du contenu PSBlazor. C'est précisément le fonctionnement documenté par PSU : la fonction associée au composant renvoie une chaîne contenant des composants qui sont ensuite rendus dans la page. ([PowerShell Universal Documentation][1])

---

# 5. Widget `ServicesWindows`

Cette fois, on regarde de vrais services Windows.

## Razor

```razor
<Button OnClick="CheckServices">
    Contrôler les services
</Button>

<Dynamic Function="RenderServices" />
```

## PowerShell

```powershell
function Get-DemoServices {

    $ServiceNames = @(
        'WinRM'
        'EventLog'
        'Schedule'
    )

    foreach ($Name in $ServiceNames) {

        $Service = Get-Service `
            -Name $Name `
            -ErrorAction SilentlyContinue

        if ($Service) {

            [PSCustomObject]@{
                Name   = $Service.Name
                Status = $Service.Status
            }

        }
    }
}


function CheckServices {

    $Services = Get-DemoServices

    $Stopped = @(
        $Services |
        Where-Object Status -ne 'Running'
    )

    if ($Stopped.Count -eq 0) {

        $Message.Success(
            "Tous les services de démonstration sont démarrés."
        )

    }
    else {

        $Names = $Stopped.Name -join ', '

        $Message.Error(
            "Services arrêtés : $Names"
        )

    }
}


function RenderServices {

    $Services = Get-DemoServices

    $Output = "<Stack>"

    foreach ($Service in $Services) {

        $Output += "<Alert Message='$($Service.Name) : $($Service.Status)' />"

    }

    $Output += "</Stack>"

    $Output
}
```

Le portail affiche par exemple :

```text
WinRM     : Running
EventLog  : Running
Schedule  : Running
```

---

# 6. Widget `ActionsAdministration`

Cette page contient volontairement des opérations plus sensibles.

Pour éviter de casser ta machine de test, les actions choisies restent raisonnables.

## Razor

```razor
<Alert Message="Zone réservée aux administrateurs." />

<Button OnClick="ClearDnsCache">
    Vider le cache DNS
</Button>

<Button OnClick="RestartWinRM">
    Redémarrer WinRM
</Button>

<Button OnClick="ShowExecutionContext">
    Afficher le contexte d'exécution
</Button>
```

## PowerShell

```powershell
function ClearDnsCache {

    try {

        Clear-DnsClientCache `
            -ErrorAction Stop

        $Message.Success(
            "Le cache DNS a été vidé."
        )

    }
    catch {

        $Message.Error(
            "Erreur : $($_.Exception.Message)"
        )

    }
}


function RestartWinRM {

    try {

        Restart-Service `
            -Name WinRM `
            -ErrorAction Stop

        $Message.Success(
            "Le service WinRM a été redémarré."
        )

    }
    catch {

        $Message.Error(
            "Impossible de redémarrer WinRM : $($_.Exception.Message)"
        )

    }
}


function ShowExecutionContext {

    $Identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()

    $Message.Info(
        "Action exécutée par : $($Identity.Name)"
    )
}
```

Attention simplement à `Restart-Service WinRM` : le compte d'exécution de PSU doit naturellement avoir les droits nécessaires.

---

# Configuration finale des pages

## Page `Accueil`

Ajoute :

```text
Bienvenue
IdentiteUtilisateur
```

Accès :

```text
Tous les utilisateurs authentifiés
```

Visuellement :

```text
┌───────────────────────────────────────────┐
│                 ACCUEIL                   │
├───────────────────────────────────────────┤
│                                           │
│ Bienvenue sur le portail PSU              │
│                                           │
│ [ Tester le portail ]                     │
│                                           │
│ Serveur : PSU-DEV                         │
│ Compte : AVAEDOS\svc-psu                  │
│                                           │
└───────────────────────────────────────────┘
```

---

# Page `Exploitation`

Widgets :

```text
EtatServeur
InformationsSysteme
ServicesWindows
```

Accès voulu :

```text
Operator
Administrator
```

Résultat :

```text
┌───────────────────────────────────────────┐
│              EXPLOITATION                 │
├───────────────────────────────────────────┤
│                                           │
│ État serveur                              │
│ PSU-DEV : serveur accessible              │
│                                           │
│ [ Tester le serveur PSU ]                 │
│                                           │
├───────────────────────────────────────────┤
│ Informations système                      │
│                                           │
│ Serveur : PSU-DEV                         │
│ OS      : Windows Server                  │
│ RAM     : 16 Go                           │
│ Uptime  : 4.6 jours                       │
│                                           │
├───────────────────────────────────────────┤
│ Services                                  │
│                                           │
│ WinRM      Running                        │
│ EventLog   Running                        │
│ Schedule   Running                        │
│                                           │
└───────────────────────────────────────────┘
```

---

# Page `Administration`

Widget :

```text
ActionsAdministration
```

Accès :

```text
Administrator
```

Résultat :

```text
┌───────────────────────────────────────────┐
│             ADMINISTRATION                │
├───────────────────────────────────────────┤
│                                           │
│ Zone réservée aux administrateurs         │
│                                           │
│ [ Vider le cache DNS ]                    │
│                                           │
│ [ Redémarrer WinRM ]                      │
│                                           │
│ [ Afficher contexte d'exécution ]         │
│                                           │
└───────────────────────────────────────────┘
```

---

# Filtrage par rôle

Je te conseille de faire le **filtrage principal directement au niveau des Pages PSU**, plutôt que de coder la sécurité à l'intérieur de chaque bouton.

Le principe devient :

```text
Utilisateur
   │
   ├── rôle Reader
   │       └── Accueil
   │
   ├── rôle Operator
   │       ├── Accueil
   │       └── Exploitation
   │
   └── rôle Administrator
           ├── Accueil
           ├── Exploitation
           └── Administration
```

C'est plus propre car la sécurité est alors gérée par PSU lui-même plutôt que par une simple condition graphique.

Tu peux utiliser les rôles PSU existants ou créer tes propres rôles sous :

```text
Security
└── Roles
```

Par exemple :

```text
Portal-Reader
Portal-Operator
Portal-Administrator
```

Puis :

| Page           | Rôles autorisés                                            |
| -------------- | ---------------------------------------------------------- |
| Accueil        | `Portal-Reader`, `Portal-Operator`, `Portal-Administrator` |
| Exploitation   | `Portal-Operator`, `Portal-Administrator`                  |
| Administration | `Portal-Administrator`                                     |

Cela te donne un vrai exemple de **RBAC Portal**.

---

# Je te recommande même ces trois comptes de test

Pour la démonstration :

```text
AVAEDOS\PortalReader
    ↓
Portal-Reader

AVAEDOS\PortalOperator
    ↓
Portal-Operator

AVAEDOS\PortalAdmin
    ↓
Portal-Administrator
```

Ainsi tu peux montrer très facilement :

### Avec `PortalReader`

```text
Accueil
```

uniquement.

### Avec `PortalOperator`

```text
Accueil
Exploitation
```

### Avec `PortalAdmin`

```text
Accueil
Exploitation
Administration
```

---

# Architecture complète de la démo

```text
                     PowerShell Universal
                             │
                             ▼
                      ┌────────────┐
                      │   Portal   │
                      └─────┬──────┘
                            │
           ┌────────────────┼────────────────┐
           │                │                │
           ▼                ▼                ▼
       ACCUEIL        EXPLOITATION     ADMINISTRATION
           │                │                │
     Tous utilisateurs   Operator          Admin
           │             + Admin             │
           │                │                │
     ┌─────┴─────┐     ┌────┼─────┐         │
     ▼           ▼     ▼    ▼     ▼         ▼
 Bienvenue   Identité  État Info Services  Actions
                      serveur système       Admin
                         │    │     │          │
                         └────┴─────┴──────────┘
                                  │
                                  ▼
                             PowerShell
                                  │
                    ┌─────────────┼─────────────┐
                    ▼             ▼             ▼
                   CIM         Services       Windows
                    │             │             │
                    ▼             ▼             ▼
                  WMI         Get-Service   Restart-Service
```

---

## Ce que cette démo te permet de montrer

Elle est déjà suffisante pour présenter presque toute la philosophie Portal :

* **Page** = organisation fonctionnelle du portail.
* **Widget** = composant réutilisable.
* **Razor** = définition visuelle.
* **PowerShell** = logique serveur.
* **Dynamic** = génération dynamique de composants à partir de PowerShell. ([PowerShell Universal Documentation][1])
* **`$Message`** = retour interactif à l'utilisateur. ([PowerShell Universal Documentation][2])
* **Roles** = séparation Reader / Operator / Administrator.
* **Identité d'exécution** = séparation entre utilisateur du portail et compte de service PSU.

C'est donc une bien meilleure démonstration du **Portal** qu'un simple bouton isolé.

Deux remarques importantes : le composant `Dynamic` peut avoir un coût en performance parce que PowerShell est exécuté lors du rendu ; PSU le signale explicitement dans sa documentation. ([PowerShell Universal Documentation][1]) Et le filtrage par rôle doit être considéré comme une **mesure d'autorisation**, pas seulement comme une manière de cacher un bouton : pour les opérations sensibles, les permissions Windows du compte d'exécution restent la dernière barrière de sécurité.

Documentation officielle utile : [Portal Widgets — Dynamic](https://docs.powershelluniversal.com/portal/portal-widgets/dynamic?utm_source=chatgpt.com) et [Portal Widgets — Services](https://docs.powershelluniversal.com/portal/portal-widgets/services?utm_source=chatgpt.com).

**Confiance : ●●●●●●●●○○ 8/10**

La partie Widgets / Razor / PowerShell / `Dynamic` / `$Message` est confirmée par la documentation. Je garde une réserve sur **l'endroit exact où ton build 2026.2.5 expose la sélection des rôles pour une Page Portal** : l'interface Portal évolue encore rapidement, et je préfère ne pas inventer le nom exact d'un champ que je n'ai pas pu confirmer dans la documentation publique actuelle.

[1]: https://docs.powershelluniversal.com/portal/portal-widgets/dynamic?utm_source=chatgpt.com "Dynamic | PowerShell Universal"
[2]: https://docs.powershelluniversal.com/portal/portal-widgets/services?utm_source=chatgpt.com "Services | PowerShell Universal"
