param(
    [Parameter(Mandatory)]
    [int]$A,

    [Parameter(Mandatory)]
    [int]$B
)

$Result = $A + $B

Write-Output $Result