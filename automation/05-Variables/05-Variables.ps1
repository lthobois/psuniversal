Write-Host "=== SCRIPT PRINCIPAL ==="

Write-Host "Global : $Global:DemoGlobalMessage"
Write-Host "Script : $Script:DemoScriptMessage"

Write-Host ""
Write-Host "Appel de Enfant.ps1"
Write-Host ""

& "C:\Lab\PSU-Helpdesk\05-Enfant.ps1"