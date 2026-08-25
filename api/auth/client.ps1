$Token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJodHRwOi8vc2NoZW1hcy54bWxzb2FwLm9yZy93cy8yMDA1LzA1L2lkZW50aXR5L2NsYWltcy9uYW1lIjoiYXBpdXNlciIsImh0dHA6Ly9zY2hlbWFzLnhtbHNvYXAub3JnL3dzLzIwMDUvMDUvaWRlbnRpdHkvY2xhaW1zL2hhc2giOiIxN2QxYmM1Ny04NTc1LTQwNjMtOGRkNS02ZjI4OTg3YmY2NDYiLCJzdWIiOiJQb3dlclNoZWxsVW5pdmVyc2FsIiwiaHR0cDovL3NjaGVtYXMubWljcm9zb2Z0LmNvbS93cy8yMDA4LzA2L2lkZW50aXR5L2NsYWltcy9yb2xlIjoiYXBpcm9sZSIsIm5iZiI6MTc4NzY1MTkxOSwiZXhwIjoxNzkwMjQzOTE5LCJpc3MiOiJJcm9ubWFuU29mdHdhcmUiLCJhdWQiOiJQb3dlclNoZWxsVW5pdmVyc2FsIn0.xpKO3gPlUZr_Vn7HJW--6gKl5EFf0aShSSxpzo2J0Tc"

$Headers = @{
    Authorization = "Bearer $Token"
}

$Response = Invoke-RestMethod `
    -Uri "http://localhost:5000/api/calcul?Nombre1=15&Nombre2=25" `
    -Method Get `
    -Headers $Headers

$Response