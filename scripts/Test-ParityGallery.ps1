param([Parameter(Mandatory)][string]$Device, [string]$BundleName = 'com.example.bit101harmonyos',
  [string]$DevEcoPath = 'D:/Huawei/DevEco Studio')
$ErrorActionPreference = 'Stop'
$hdc = Join-Path $DevEcoPath 'sdk/default/openharmony/toolchains/hdc.exe'

function Input-Gallery([string[]]$Keys) {
  & $hdc -t $Device shell uitest uiInput @Keys | Out-Null
  Start-Sleep -Milliseconds 450
}
function Get-GalleryNodes {
  $path = '/data/local/tmp/bit101-gallery-layout.json'
  & $hdc -t $Device shell uitest dumpLayout -b $BundleName -p $path | Out-Null
  $tree = ((& $hdc -t $Device shell cat $path) -join [char]10) | ConvertFrom-Json
  function Expand-Visible($node) {
    if ($node.attributes.visible -ne 'false') { $node.attributes }
    foreach ($child in $node.children) { Expand-Visible $child }
  }
  Expand-Visible $tree
}
function Find-Control([scriptblock]$Predicate) {
  $deadline = (Get-Date).AddSeconds(8)
  do {
    $node = Get-GalleryNodes | Where-Object $Predicate | Select-Object -First 1
    if ($node) { return $node }
  } while ((Get-Date) -lt $deadline)
  throw "Missing gallery control: $Predicate"
}
function Press-Control($node) {
  $b = [regex]::Matches($node.bounds, '\d+')
  $x = [int](([int]$b[0].Value + [int]$b[2].Value) / 2)
  $y = [int](([int]$b[1].Value + [int]$b[3].Value) / 2)
  Input-Gallery @('click', "$x", "$y")
}
function Open-SwipeSetting {
  Press-Control (Find-Control { $_.text -eq '我' })
  Press-Control (Find-Control { $_.text -eq '设置' -or $_.id -eq 'me-settings' })
  Press-Control (Find-Control { $_.text -eq '话廊设置' })
  Find-Control { $_.id -eq 'gallery-swipe-setting' }
}
function Restart-App {
  & $hdc -t $Device shell aa force-stop $BundleName | Out-Null
  & devecocli run --module entry --device $Device --build-mode release --skip-build | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Release cold start failed' }
}

$original = $null
try {
  foreach ($enabled in @($false, $true)) {
    $toggle = Open-SwipeSetting
    if ($null -eq $original) { $original = $toggle.checked }
    if (($toggle.checked -eq 'true') -ne $enabled) { Press-Control $toggle }
    Restart-App
    Press-Control (Find-Control { $_.text -eq '话' })
    Press-Control (Find-Control { $_.id -eq 'gallery-tab-1' })
    $area = [regex]::Matches((Find-Control { $_.type -eq 'Tabs' }).bounds, '\d+')
    $inset = [int](([int]$area[2].Value - [int]$area[0].Value) / 8)
    $y = [int](([int]$area[3].Value + [int]$area[1].Value) / 2)
    Input-Gallery @('swipe', [string]([int]$area[2].Value - $inset), "$y", [string]([int]$area[0].Value + $inset), "$y", '1000')
    $expected = if ($enabled) { 'gallery-tab-2' } else { 'gallery-tab-1' }
    Find-Control { $_.id -eq $expected -and $_.selected -eq 'true' } | Out-Null
    Press-Control (Find-Control { $_.id -eq 'gallery-tab-3' })
    Find-Control { $_.id -eq 'gallery-tab-3' -and $_.selected -eq 'true' } | Out-Null
    Write-Output "PASS: cold-start swipe setting $enabled and tab tap"
  }
} finally {
  if ($null -ne $original) {
    Restart-App
    $toggle = Open-SwipeSetting
    if ($toggle.checked -ne $original) { Press-Control $toggle }
    Find-Control { $_.id -eq 'gallery-swipe-setting' -and $_.checked -eq $original } | Out-Null
    Input-Gallery @('keyEvent', 'Back'); Input-Gallery @('keyEvent', 'Back')
  }
}
