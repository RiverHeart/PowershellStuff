BeforeAll {
    $null = . (Join-Path $PSScriptRoot '..\src\Private\Format-String.ps1')
}

Describe 'Format-String' {
    BeforeEach {
        Mock Get-Date { [datetime]::new(2026, 12, 19, 15, 4, 0) }
    }

    It 'formats mixed placeholders without duplicating text' {
        Format-String 'A {{0}} B {{hello}} C {{date:yyyy-MM-dd}}!' 'Foo' -Date ([datetime]::new(2000, 1, 2)) |
            Should -Be 'A Foo B {{hello}} C 2000-01-02!'
    }

    It 'preserves unprefixed date-like identifiers and text without placeholders' {
        Format-String -String '{{yyyy-MM-dd}} unchanged' | Should -Be '{{yyyy-MM-dd}} unchanged'
        Format-String -String 'plain text' | Should -Be 'plain text'
    }

    It 'accepts custom markers and case-insensitive date prefixes' {
        Format-String -String '[[DATE:yyyy-MM-dd]] [[0]]' -StartMarker '[[' -EndMarker ']]' -PositionalArgs 'value' -Date ([datetime]::new(2000, 1, 2)) |
            Should -Be '2000-01-02 value'
    }

    It 'uses the supplied date for every date placeholder without getting the current date' {
        Format-String -String '{{date:yyyy}}-{{date:MM}}-{{date:dd}}' -Date ([datetime]::new(2001, 2, 3)) |
            Should -Be '2001-02-03'
        Should -Invoke Get-Date -Times 0 -Exactly
    }

    It 'defaults to one current date when none is supplied' {
        Format-String -String '{{date:yyyy-MM-dd}} {{date:HH:mm}}' |
            Should -Be '2026-12-19 15:04'
        Should -Invoke Get-Date -Times 1 -Exactly
    }

    It 'does not accept input from the pipeline' {
        { 'input' | Format-String -String 'plain text' -ErrorAction Stop } | Should -Throw
    }

    It 'rejects negative and out-of-range positional indexes' -ForEach @(
        @{ Placeholder = '{{-1}}' }
        @{ Placeholder = '{{1}}' }
    ) {
        { Format-String -String $Placeholder -PositionalArgs 'value' -ErrorAction Stop } |
            Should -Throw '*outside the range of positional arguments*'
    }

    It 'reports an empty or invalid date format' {
        { Format-String -String '{{date:}}' -ErrorAction Stop } | Should -Throw '*Date format cannot be empty*'
        { Format-String -String '{{date:%}}' -ErrorAction Stop } | Should -Throw
    }
}
