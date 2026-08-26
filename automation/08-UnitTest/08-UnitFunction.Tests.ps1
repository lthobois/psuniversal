Describe "Tests de 08-UnitFunction.ps1" {

    It "10 + 5 retourne 15" {

        $Result = & "$PSScriptRoot\08-UnitFunction.ps1" -A 10 -B 5

        $Result | Should -Be 15
    }

    It "10 + -5 retourne 5" {

        $Result = & "$PSScriptRoot\08-UnitFunction.ps1" -A 10 -B -5

        $Result | Should -Be 5
    }

    It "0 + 0 retourne 0" {

        $Result = & "$PSScriptRoot\08-UnitFunction.ps1" -A 0 -B 0

        $Result | Should -Be 0
    }
}