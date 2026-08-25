$Uri = "http://localhost:5000/api/calcul?Nombre1=10&Nombre2=25"

$Response = Invoke-RestMethod `
    -Uri $Uri `
    -Method Get

$Response