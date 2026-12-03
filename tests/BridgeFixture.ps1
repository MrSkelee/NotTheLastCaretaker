param([string]$Source,[string]$Role,[string]$Dir,[string]$SavePath,[string]$SaveDir,[int]$Port,[switch]$Playing)
$ErrorActionPreference='Stop'
$text=[IO.File]::ReadAllText($Source)
$match=[regex]::Match($text,'(?s)Add-Type -TypeDefinition @"\r?\n(.*?)\r?\n"@')
if (-not $match.Success) { throw 'Embedded source missing' }
Add-Type -TypeDefinition $match.Groups[1].Value
[CoopBridge]::Nick=$Role
[CoopBridge]::Mod='fixture'
[CoopBridge]::Game='1234'
[CoopBridge]::GameProcess='__coop_fixture_no_real_game__'
if ($Playing) { [CoopBridge]::GameProcess=(Get-Process -Id $PID).ProcessName }
[CoopBridge]::Strict=$true
[CoopBridge]::SavePath=$SavePath
[CoopBridge]::SaveDir=$SaveDir
[CoopBridge]::Run($Role,'127.0.0.1',$Port,'local-test-password',$Dir)
