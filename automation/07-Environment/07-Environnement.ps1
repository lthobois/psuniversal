$PSVersionTable

Write-Host "Executable : $((Get-Process -Id $PID).Path)"

Write-Host "Modules disponibles :"

Get-Module -ListAvailable |
    Select-Object Name, Version |
    Sort-Object Name