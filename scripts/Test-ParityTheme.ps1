param(
  [string]$DevEcoPath = 'D:/Huawei/DevEco Studio',
  [Parameter(Mandatory)][string]$Device,
  [Parameter(Mandatory)][string]$OutputDir,
  [string]$BuildMode = 'release',
  [string]$BundleName = 'com.example.bit101harmonyos'
)
$ErrorActionPreference = 'Stop'
$hdcPath = Join-Path $DevEcoPath 'sdk/default/openharmony/toolchains/hdc.exe'
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
# devecocli provides no UI automation or screenshot command; use the existing hdc fallback.
function Invoke-ThemeHdc([string[]]$HdcArgs) {
  $result = & $hdcPath -t $Device @HdcArgs 2>&1
  if ($LASTEXITCODE -ne 0) { throw ('Device operation failed: ' + ($HdcArgs -join ' ')) }
  return $result
}
function Get-ThemeNodes {
  Invoke-ThemeHdc @('shell', 'uitest', 'dumpLayout', '-a', '-b', $BundleName,
    '-p', '/data/local/tmp/bit101-theme-layout.json') | Out-Null
  $raw = Invoke-ThemeHdc @('shell', 'cat', '/data/local/tmp/bit101-theme-layout.json')
  $tree = ($raw -join [char]10) | ConvertFrom-Json
  function Expand-ThemeNode($node) {
    if ($node.attributes.visible -ne 'false') { $node.attributes }
    foreach ($child in $node.children) { Expand-ThemeNode $child }
  }
  Expand-ThemeNode $tree
}
function Wait-ThemeNode([string]$Property, [string]$Value) {
  $deadline = (Get-Date).AddSeconds(8)
  do {
    $node = Get-ThemeNodes | Where-Object { $_.$Property -eq $Value } | Select-Object -First 1
    if ($node) { return $node }
    Start-Sleep -Milliseconds 150
  } while ((Get-Date) -lt $deadline)
  throw ('Expected visible UI was absent: ' + $Property + '=' + $Value)
}
function Click-ThemeNode($node) {
  $coords = [regex]::Matches($node.bounds, '-?[0-9]+')
  $pointX = [int](([int]$coords[0].Value + [int]$coords[2].Value) / 2)
  $pointY = [int](([int]$coords[1].Value + [int]$coords[3].Value) / 2)
  Invoke-ThemeHdc @('shell', 'uitest', 'uiInput', 'click', "$pointX", "$pointY") | Out-Null
  Start-Sleep -Milliseconds 150
}
function Click-ThemeText([string]$Value) { Click-ThemeNode (Wait-ThemeNode 'text' $Value) }
function Back-Theme { Invoke-ThemeHdc @('shell', 'uitest', 'uiInput', 'keyEvent', 'Back') | Out-Null }
function Open-ThemeSettings {
  Click-ThemeText '我'
  $settings = Get-ThemeNodes | Where-Object { $_.id -eq 'me-settings' } | Select-Object -First 1
  if ($settings) { Click-ThemeNode $settings } else { Click-ThemeText '设置' }
  Click-ThemeText '外观设置'
  Wait-ThemeNode 'id' 'theme-page' | Out-Null
}
function Set-ThemeMode([string]$Name) {
  Click-ThemeText '暗黑模式'
  Click-ThemeText $Name
  Start-Sleep -Milliseconds 350
  Wait-ThemeNode 'text' $Name | Out-Null
}
function Set-ThemeRotation([bool]$Enabled) {
  $toggle = Wait-ThemeNode 'type' 'Toggle'
  if (($toggle.checked -eq 'true') -ne $Enabled) { Click-ThemeNode $toggle }
  Start-Sleep -Milliseconds 250
  if (((Wait-ThemeNode 'type' 'Toggle').checked -eq 'true') -ne $Enabled) { throw 'Rotation UI did not retain selected value.' }
}
function Assert-ThemeSurface([string]$Id, [bool]$Dark) {
  $node = Wait-ThemeNode 'id' $Id
  $color = $node.backgroundColor -replace '#', ''
  if ($color.Length -eq 8) { $color = $color.Substring(2) }
  if ($color.Length -ne 6) { throw ('Surface has no resolved color: ' + $Id + ' ' + $node.backgroundColor) }
  $brightness = ([Convert]::ToInt32($color.Substring(0, 2), 16) +
    [Convert]::ToInt32($color.Substring(2, 2), 16) + [Convert]::ToInt32($color.Substring(4, 2), 16)) / 3
  if (($Dark -and $brightness -ge 100) -or (!$Dark -and $brightness -le 180)) {
    throw ('Unexpected theme surface: ' + $Id + ' ' + $node.backgroundColor)
  }
  Write-Output ('PASS: resolved surface ' + $Id + ' ' + $node.backgroundColor)
}
function Save-ThemeEvidence([string]$Name) {
  Get-ThemeNodes | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $OutputDir ($Name + '.json')) -Encoding utf8
  $remote = '/data/local/tmp/bit101-theme-' + $Name + '.png'
  Invoke-ThemeHdc @('shell', 'uitest', 'screenCap', '-p', $remote) | Out-Null
  Invoke-ThemeHdc @('file', 'recv', $remote, (Join-Path $OutputDir ($Name + '.png'))) | Out-Null
}
function Open-ThemeSchedule {
  # The app's existing openSchedule action also works in guest state without authenticating.
  Invoke-ThemeHdc @('shell', 'aa', 'start', '-b', $BundleName, '-a', 'EntryAbility',
    '--ps', 'action', 'openSchedule') | Out-Null
  Wait-ThemeNode 'text' '空教室' | Out-Null
}
$originalMode = $null
$originalRotation = $false
try {
  Open-ThemeSettings
  $modeNode = Get-ThemeNodes | Where-Object { $_.text -in @('跟随系统', '亮色模式', '深色模式') } | Select-Object -First 1
  if (!$modeNode) { throw 'Original theme mode not found.' }
  $originalMode = $modeNode.text
  $originalRotation = (Wait-ThemeNode 'type' 'Toggle').checked -eq 'true'
  foreach ($dark in @($false, $true)) {
    $modeName = if ($dark) { '深色模式' } else { '亮色模式' }
    $prefix = if ($dark) { 'dark' } else { 'light' }
    Set-ThemeMode $modeName
    Set-ThemeRotation $dark
    Assert-ThemeSurface 'theme-page' $dark
    Save-ThemeEvidence ($prefix + '-settings')
    Back-Theme
    Back-Theme
    Open-ThemeSchedule
    Assert-ThemeSurface 'schedule-shell' $dark
    Save-ThemeEvidence ($prefix + '-schedule')
    Click-ThemeText 'DDL'
    Assert-ThemeSurface 'ddl-list-page' $dark
    Save-ThemeEvidence ($prefix + '-ddl')
    Click-ThemeNode (Wait-ThemeNode 'id' 'ddl-fab-add')
    Wait-ThemeNode 'text' '添加DDL' | Out-Null
    Assert-ThemeSurface 'ddl-editor' $dark
    Save-ThemeEvidence ($prefix + '-ddl-editor')
    Click-ThemeText '取消'
    Click-ThemeText '空教室'
    Assert-ThemeSurface 'free-classroom-page' $dark
    Save-ThemeEvidence ($prefix + '-classrooms')
    Invoke-ThemeHdc @('shell', 'aa', 'force-stop', $BundleName) | Out-Null
    & devecocli run --module entry --device $Device --build-mode $BuildMode --skip-build | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Theme persistence cold start failed.' }
    Open-ThemeSettings
    Wait-ThemeNode 'text' $modeName | Out-Null
    if (((Wait-ThemeNode 'type' 'Toggle').checked -eq 'true') -ne $dark) { throw 'Rotation selection was not restored after cold start.' }
    Assert-ThemeSurface 'theme-page' $dark
    Write-Output ('PASS: cold start restored ' + $modeName + ' and autoRotate=' + $dark)
  }
  Set-ThemeMode '跟随系统'
  Wait-ThemeNode 'text' '跟随系统' | Out-Null
  Write-Output 'PASS: system theme can be selected without changing the device system setting.'
} finally {
  if ($null -ne $originalMode) {
    $themePage = Get-ThemeNodes | Where-Object { $_.id -eq 'theme-page' } | Select-Object -First 1
    if (!$themePage) {
      if (Get-ThemeNodes | Where-Object { $_.id -eq 'ddl-editor' }) { Click-ThemeText '取消' }
      Open-ThemeSettings
    }
    Set-ThemeMode $originalMode
    Set-ThemeRotation $originalRotation
    Back-Theme
    Back-Theme
    Wait-ThemeNode 'text' '我' | Out-Null
    Write-Output ('Restored original appearance: ' + $originalMode + ', autoRotate=' + $originalRotation)
  }
}
Write-Output 'PASS: light/dark surfaces, settings, editor and cold-start persistence.'
