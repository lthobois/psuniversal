param(
    [Parameter(Mandatory)]
    [string]$ComputerName,

    [Parameter(Mandatory)]
    [ValidateSet("Info", "Services", "Disques")]
    [string]$Action
)

Write-Host "====================================="
Write-Host " Début du traitement"
Write-Host "====================================="
Write-Host "Ordinateur : $ComputerName"
Write-Host "Action     : $Action"
Write-Host "Date       : $(Get-Date)"
Write-Host ""

Start-Sleep -Seconds 2

switch ($Action) {

    "Info" {

        Write-Host "Récupération des informations système..."

        $Result = [PSCustomObject]@{
            ComputerName = $ComputerName
            Action       = $Action
            Status       = "OK"
            Message      = "Informations système récupérées"
            Date         = Get-Date
        }
    }

    "Services" {

        Write-Host "Simulation de récupération des services..."

        Start-Sleep -Seconds 2

        $Result = [PSCustomObject]@{
            ComputerName = $ComputerName
            Action       = $Action
            Status       = "OK"
            Message      = "Services analysés"
            Date         = Get-Date
        }
    }

    "Disques" {

        Write-Host "Simulation de récupération des disques..."

        Start-Sleep -Seconds 2

        $Result = [PSCustomObject]@{
            ComputerName = $ComputerName
            Action       = $Action
            Status       = "OK"
            Message      = "Disques analysés"
            Date         = Get-Date
        }
    }
}

Write-Host ""
Write-Host "Traitement terminé."

Write-Output $Result