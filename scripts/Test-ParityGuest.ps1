param(
  [Parameter(Mandatory)][string]$Device,
  [Parameter(Mandatory)][string]$OutputDir,
  [switch]$WebOnly,
  [string]$DevEcoPath = 'D:/Huawei/DevEco Studio',
  [string]$BundleName = 'com.example.bit101harmonyos'
)
$ErrorActionPreference = 'Stop'
$hdc = Join-Path $DevEcoPath 'sdk/default/openharmony/toolchains/hdc.exe'
$fixtureUri = 'http://127.0.0.1:19742'
$fixtureHeader = @{ 'fake-cookie' = 'fixture-only' }
$checks = [System.Collections.Generic.List[string]]::new()
$pickedName = 'BIT101-parity-picker-' + [Guid]::NewGuid().ToString('N') + '.txt'
$pickedPath = '/storage/media/100/local/files/Docs/Download/' + $pickedName
New-Item -ItemType Directory -Force $OutputDir | Out-Null
function Hdc-Guest([string[]]$Arguments) {
  $result = & $hdc -t $Device @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) { throw ('Device operation failed: ' + ($Arguments -join ' ')) }
  $result
}
function Ui-Guest([string[]]$Keys) {
  Hdc-Guest (@('shell', 'uitest', 'uiInput') + $Keys) | Out-Null
  Start-Sleep -Milliseconds 250
}
function Nodes-Guest {
  $remote = '/data/local/tmp/bit101-guest-fixture.json'
  Hdc-Guest @('shell', 'uitest', 'dumpLayout', '-p', $remote) | Out-Null
  $tree = ((Hdc-Guest @('shell', 'cat', $remote)) -join [char]10) | ConvertFrom-Json
  function Expand-Guest($node) {
    if ($node.attributes.visible -ne 'false') { $node.attributes }
    foreach ($child in $node.children) { Expand-Guest $child }
  }
  Expand-Guest $tree
}
function Wait-Guest([scriptblock]$Predicate) {
  $deadline = (Get-Date).AddSeconds(10)
  do {
    $node = Nodes-Guest | Where-Object $Predicate | Select-Object -First 1
    if ($node) { return $node }
    Start-Sleep -Milliseconds 150
  } while ((Get-Date) -lt $deadline)
  throw ('Missing fixture UI: ' + $Predicate)
}
function Tap-Guest($node) {
  if (!$node) { throw 'Missing target' }
  $b = [regex]::Matches($node.bounds, '-?\d+')
  $x = [int](([int]$b[0].Value + [int]$b[2].Value) / 2)
  $y = [int](([int]$b[1].Value + [int]$b[3].Value) / 2)
  Ui-Guest @('click', "$x", "$y")
}
function Text-Guest([string]$Text) {
  try { Tap-Guest (Wait-Guest { $_.text -eq $Text }) }
  catch { throw ('Missing fixture text: ' + $Text) }
}
function Id-Guest([string]$Id) { Tap-Guest (Wait-Guest { $_.id -eq $Id }) }
function Fill-Guest([string]$Id, [string]$Value) {
  Id-Guest $Id
  Ui-Guest @('text', $Value)
  Ui-Guest @('keyEvent', 'Back')
}
function Confirm-Guest([string]$Name) { $checks.Add($Name); Write-Output ('PASS: ' + $Name) }
function Start-Guest {
  Hdc-Guest @('shell', 'aa', 'force-stop', $BundleName) | Out-Null
  $result = Hdc-Guest @('shell', 'aa', 'start', '-b', $BundleName, '-m', 'entry_test', '-a', 'ParityFixtureAbility')
  if (($result -join '') -notmatch 'start ability successfully') { throw 'Fixture ability did not start' }
  Wait-Guest { $_.text -eq '打开网页' } | Out-Null
}
function Map-Guest {
  Text-Guest '读视口'
  $text = (Wait-Guest { $_.text -like '*misses=*' }).text
  $json = $text.Substring(0, $text.LastIndexOf(' misses='))
  for ($i = 0; $i -lt 3 -and $json -is [string]; $i++) { $json = $json | ConvertFrom-Json }
  if ($json.rendered -lt 1 -or $text -notlike '*misses=0') { throw ('Tiles did not render from cache: ' + $text) }
  $json
}
function Assert-Profile {
  $value = Invoke-RestMethod ($fixtureUri + '/user/info/0') -Headers $fixtureHeader
  Wait-Guest { $_.text -eq $value.user.nickname } | Out-Null
  Wait-Guest { $_.text -eq $value.user.motto } | Out-Null
  if ($value.user.avatar.mid -ne 'fixture-avatar') { throw 'Avatar was not stored by the fixture server' }
}

$server = $null
try {
  $serverOptions = @{ FilePath = (Get-Command node).Source; ArgumentList = @((Join-Path $PSScriptRoot 'guest-fixture.cjs'));
    WindowStyle = 'Hidden'; PassThru = $true; RedirectStandardOutput = (Join-Path $OutputDir 'server.log');
    RedirectStandardError = (Join-Path $OutputDir 'server-error.log') }
  $server = Start-Process @serverOptions
  Start-Sleep -Milliseconds 400
  if ($server.HasExited) { throw 'Loopback fixture server could not start' }
  Hdc-Guest @('rport', 'tcp:19742', 'tcp:19742') | Out-Null
  Start-Guest

  if (!$WebOnly) {
  Text-Guest '个人布局'
  $targets = @(
    (Wait-Guest { $_.id -eq 'me-settings' }),
    (Wait-Guest { $_.text -like '消息 ·*' }),
    (Wait-Guest { $_.text -eq ' 粉丝' }),
    (Wait-Guest { $_.text -eq ' 关注' })
  )
  $rectangles = @($targets | ForEach-Object {
    $b = [regex]::Matches($_.bounds, '\d+')
    ,@([int]$b[0].Value, [int]$b[1].Value, [int]$b[2].Value, [int]$b[3].Value)
  })
  for ($i = 0; $i -lt $rectangles.Count; $i++) {
    for ($j = $i + 1; $j -lt $rectangles.Count; $j++) {
      $a = $rectangles[$i]; $b = $rectangles[$j]
      if ([Math]::Min($a[2], $b[2]) -gt [Math]::Max($a[0], $b[0]) -and
        [Math]::Min($a[3], $b[3]) -gt [Math]::Max($a[1], $b[1])) { throw 'Profile entry controls overlap' }
    }
  }
  Confirm-Guest 'profile settings, messages, followers and followings have distinct bounds'
  Text-Guest '资料编辑'
  Text-Guest '昵称'
  Tap-Guest (Wait-Guest { $_.type -eq 'TextInput' }); Ui-Guest @('text', '-guest'); Ui-Guest @('keyEvent', 'Back'); Text-Guest '确定'
  Text-Guest '个性签名'
  Tap-Guest (Wait-Guest { $_.type -eq 'TextInput' }); Ui-Guest @('text', '-memo'); Ui-Guest @('keyEvent', 'Back'); Text-Guest '确定'
  Text-Guest '头像'
  Assert-Profile
  Text-Guest '写测试凭据'
  Wait-Guest { $_.text -eq '密文已保存' } | Out-Null
  Start-Guest
  Text-Guest '读测试凭据'
  Wait-Guest { $_.text -eq '密文读回成功' } | Out-Null
  Confirm-Guest 'HUKS encrypted fixture reopens in a new application process'
  Text-Guest '资料编辑'; Assert-Profile
  Confirm-Guest 'avatar multipart, nickname and motto survive the application cold start'

  Text-Guest '系统日历'
  $calendar = Wait-Guest { $_.text -eq '系统日历写入去重清理通过' -or $_.text -eq '允许' }
  if ($calendar.text -eq '允许') { Tap-Guest $calendar }
  Wait-Guest { $_.text -eq '系统日历写入去重清理通过' } | Out-Null
  Confirm-Guest 'CalendarKit creates three local events, detects duplicates, deletes them and verifies cleanup'

  Text-Guest '四类消息'
  foreach ($kind in @('like', 'comment', 'follow', 'system')) {
    $label = @{ like = '点赞 1'; comment = '评论 1'; follow = '关注 1'; system = '系统 1' }[$kind]
    Text-Guest $label
    Wait-Guest { $_.text -eq ('fixture-' + $kind) } | Out-Null
  }
  Confirm-Guest 'all four message categories render independent fixture data and unread badges'

  Text-Guest '普通更新'
  Wait-Guest { $_.text -eq '稍后' } | Out-Null
  Text-Guest '忽略此版本'
  Text-Guest '强制更新'
  Wait-Guest { $_.text -like '当前版本已停止支持*' } | Out-Null
  if (Nodes-Guest | Where-Object { $_.text -in @('稍后', '忽略此版本') }) { throw 'Forced update can be ignored' }
  Text-Guest '前往更新'
  Confirm-Guest 'optional update can be ignored and forced update exposes no ignore control'

  Start-Guest
  Text-Guest '登录演练'
  Fill-Guest 'login-sid' 'fixture'; Fill-Guest 'login-password' 'fixture-only'
  Id-Guest 'login-submit'; Id-Guest 'sms-cancel'
  Ui-Guest @('swipe', '660', '2520', '660', '1830', '900')
  Wait-Guest { $_.text -eq '已取消登录验证' } | Out-Null
  Text-Guest '登录计数'; Wait-Guest { $_.text -eq 'school=0 community=0' } | Out-Null
  Id-Guest 'login-submit'; Id-Guest 'sms-confirm'
  Wait-Guest { $_.text -eq '请输入短信验证码' } | Out-Null
  Fill-Guest 'sms-code' '000000'; Id-Guest 'sms-confirm'
  Wait-Guest { $_.text -like '短信验证码错误*' } | Out-Null
  Id-Guest 'login-submit'; Fill-Guest 'sms-code' '123456'; Id-Guest 'sms-confirm'
  Ui-Guest @('swipe', '660', '2520', '660', '1830', '900')
  Id-Guest 'login-campus'
  Wait-Guest { $_.text -eq '进入校园演练成功' } | Out-Null
  Text-Guest '登录计数'; Wait-Guest { $_.text -eq 'school=1 community=0' } | Out-Null
  Start-Sleep -Seconds 12
  Text-Guest '登录计数'; Wait-Guest { $_.text -eq 'school=1 community=0' } | Out-Null
  Confirm-Guest 'SMS cancel, empty code, rejected code retry and enter-campus cancellation commit only the intended domain'

  Text-Guest '列表演练'
  Wait-Guest { $_.text -eq 'local-post-42' } | Out-Null
  Text-Guest '切换屏蔽'
  Wait-Guest { $_.text -eq 'local-post-3' } | Out-Null
  if (Nodes-Guest | Where-Object { $_.text -eq 'local-post-42' }) { throw 'Blocked post remains visible' }
  Text-Guest '切换屏蔽'
  Wait-Guest { $_.text -eq 'local-post-42' } | Out-Null
  Confirm-Guest 'hiding and unhiding a user refreshes the mounted native post list'
  Text-Guest '评论演练'
  Wait-Guest { $_.text -eq 'Local fixture post' } | Out-Null
  Ui-Guest @('swipe', '650', '2300', '650', '1680', '1000')
  Text-Guest '加载更多评论'
  Ui-Guest @('swipe', '650', '2230', '650', '1450', '1000')
  Wait-Guest { $_.text -eq 'local-comment-3' } | Out-Null
  Text-Guest '评论演练'; Text-Guest '评论演练'
  Wait-Guest { $_.text -eq 'local-comment-1' } | Out-Null
  Text-Guest '切换屏蔽'
  Wait-Guest { $_.text -eq 'local-comment-2' } | Out-Null
  if (Nodes-Guest | Where-Object { $_.text -eq 'local-comment-1' }) { throw 'Blocked comment remains visible' }
  Text-Guest '切换屏蔽'
  Text-Guest '评论演练'; Text-Guest '评论演练'
  Wait-Guest { $_.text -eq 'local-comment-1' } | Out-Null
  Text-Guest '快来评论吧'
  Id-Guest 'comment-pick-image'
  $send = Wait-Guest { $_.id -eq 'comment-send' -and $_.enabled -ne 'false' }
  Tap-Guest $send
  $stats = Invoke-RestMethod ($fixtureUri + '/assertions') -Headers $fixtureHeader
  if ($stats.imageOnlyComments -ne 1 -or $stats.uploads -lt 2 -or 1 -notin $stats.commentPages) { throw 'Comment request contract was not exercised' }
  $stats | ConvertTo-Json | Set-Content (Join-Path $OutputDir 'api-checks.json') -Encoding utf8
  Confirm-Guest 'main comments paginate, hide and unhide; an uploaded image can be submitted without text'
  }

  Text-Guest '打开网页'; Text-Guest 'Go to B'
  Tap-Guest (Wait-Guest { $_.type -eq 'button' -and $_.text -like '*未选择任何文件*' })
  Wait-Guest { $_.text -eq '浏览' } | Out-Null
  Ui-Guest @('keyEvent', 'Back')
  Wait-Guest { $_.type -eq 'button' -and $_.text -like '*未选择任何文件*' } | Out-Null
  $localPick = Join-Path $OutputDir $pickedName
  [IO.File]::WriteAllText($localPick, 'BIT101 picker fixture', [Text.UTF8Encoding]::new($false))
  Hdc-Guest @('file', 'send', (Resolve-Path $localPick).Path, $pickedPath) | Out-Null
  Tap-Guest (Wait-Guest { $_.type -eq 'button' -and $_.text -like '*未选择任何文件*' })
  $picker = Wait-Guest { $_.text -in @('浏览', '我的手机', $pickedName) }
  if ($picker.text -eq '浏览') { Tap-Guest $picker; Text-Guest '我的手机' }
  if (!(Nodes-Guest | Where-Object { $_.text -eq $pickedName })) {
    if (!(Nodes-Guest | Where-Object { $_.text -eq 'Download' })) { Text-Guest '我的手机' }
    Text-Guest 'Download'
  }
  Text-Guest $pickedName
  Wait-Guest { $_.type -eq 'status' -and $_.text -eq $pickedName } | Out-Null
  Confirm-Guest 'the system document picker returns the selected file to the Web page'
  Text-Guest '网页后退'
  Wait-Guest { $_.text -eq 'Fixture A' } | Out-Null
  Text-Guest 'Go to B'
  Wait-Guest { $_.type -eq 'button' -and $_.text -like '*未选择任何文件*' } | Out-Null
  $web = [regex]::Matches((Wait-Guest { $_.type -eq 'Web' }).bounds, '\d+')
  $x = [int](([int]$web[0].Value + [int]$web[2].Value) / 2)
  $fromY = [int]$web[3].Value - 150
  $toY = [int]$web[1].Value + 150
  Ui-Guest @('swipe', "$x", "$fromY", "$x", "$toY", '900')
  $before = (Wait-Guest { $_.text -eq 'Scrolled anchor' }).bounds
  Text-Guest '关闭网页'; Text-Guest '打开网页'
  $after = (Wait-Guest { $_.text -eq 'Scrolled anchor' }).bounds
  @($before, $after) | ConvertTo-Json | Set-Content (Join-Path $OutputDir 'web-scroll-anchors.json') -Encoding utf8
  $a = [regex]::Matches($before, '-?\d+'); $b = [regex]::Matches($after, '-?\d+')
  if ([Math]::Abs([int]$a[1].Value - [int]$b[1].Value) -gt 2) { throw 'Web scroll position changed on recreation' }
  Text-Guest '网页后退'
  Wait-Guest { $_.text -eq 'Fixture A' } | Out-Null
  Confirm-Guest 'system picker cancellation settles; Web recreation restores scroll position and back history'
  Text-Guest 'Go to B'; Text-Guest 'External link'
  Wait-Guest { $_.id -eq 'fixture-received-uri' -and $_.text -eq 'https://bit101-fixture.invalid/out' } | Out-Null
  Ui-Guest @('keyEvent', 'Back')
  Text-Guest 'Download sample'
  Wait-Guest { $_.id -eq 'fixture-received-uri' -and $_.text -eq ($fixtureUri + '/sample.txt') } | Out-Null
  Ui-Guest @('keyEvent', 'Back')
  Confirm-Guest 'external URL and download reach the system ability receiver with the exact URI'

  Start-Guest; Text-Guest '在线图'
  Start-Sleep -Seconds 2
  Text-Guest '村'
  Start-Sleep -Seconds 2
  $beforeMap = Map-Guest
  Start-Guest; Text-Guest '离线图'
  Start-Sleep -Seconds 2
  $afterMap = Map-Guest
  @($beforeMap, $afterMap) | ConvertTo-Json | Set-Content (Join-Path $OutputDir 'map-viewports.json') -Encoding utf8
  if ([Math]::Abs($beforeMap.lat - $afterMap.lat) -gt 0.00000001 -or
    [Math]::Abs($beforeMap.lng - $afterMap.lng) -gt 0.00000001 -or $beforeMap.zoom -ne $afterMap.zoom) { throw 'Map center or zoom changed after cold start' }
  Confirm-Guest 'a new process renders cached PNG tiles with zero network requests at the saved map center and zoom'
} finally {
  try {
    Start-Guest
    Text-Guest '清理演练'
    Wait-Guest { $_.text -eq '测试数据已清理' } | Out-Null
    Hdc-Guest @('shell', 'aa', 'force-stop', $BundleName) | Out-Null
  } finally {
    $checks | ConvertTo-Json | Set-Content (Join-Path $OutputDir 'checks.json') -Encoding utf8
    if ($server -and !$server.HasExited) { Stop-Process -Id $server.Id }
    Hdc-Guest @('shell', 'rm', '-f', $pickedPath) | Out-Null
    Hdc-Guest @('fport', 'rm', 'tcp:19742', 'tcp:19742') | Out-Null
  }
}
