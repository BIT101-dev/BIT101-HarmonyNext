param([Parameter(Mandatory)][string]$Hap)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$package = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Hap))
try {
  foreach ($entry in $package.Entries) {
    if ($entry.FullName -match 'ParityFixture|FixtureReceipt|guest-fixture|debug-credentials|local\.secret') {
      throw ('Test-only file in release package: ' + $entry.FullName)
    }
    if (!$entry.Length) { continue }
    $stream = $entry.Open()
    $memory = [IO.MemoryStream]::new()
    try { $stream.CopyTo($memory); $bytes = $memory.ToArray() }
    finally { $stream.Dispose(); $memory.Dispose() }
    foreach ($encoding in @([Text.Encoding]::UTF8, [Text.Encoding]::Unicode)) {
      $text = $encoding.GetString($bytes)
      foreach ($marker in @('ParityFixtureAbility', 'FixtureLinkReceiver', 'FixtureFormAbility', 'WidgetFixtureAbility', 'fixture-only-验证',
        'http://127.0.0.1:19742', '本机测试手机')) {
        if ($text.Contains($marker)) { throw ('Test-only data in release package: ' + $entry.FullName) }
      }
    }
  }
} finally { $package.Dispose() }
Write-Output 'PASS: release HAP excludes test abilities, loopback fixtures and test credentials'
