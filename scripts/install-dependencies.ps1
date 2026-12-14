param(
    [switch]$CheckOnly,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ProjectRoot = Split-Path $PSScriptRoot -Parent

function Write-Step {
    param([string]$Message)
    Write-Host "[*] $Message" -ForegroundColor Cyan
}

function Write-Pass {
    param([string]$Message)
    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-Warn {
    param([string]$Message)
    Write-Host "[!] $Message" -ForegroundColor Yellow
}

function Write-Fail {
    param([string]$Message)
    Write-Host "[X] $Message" -ForegroundColor Red
}

function Refresh-ProcessPath {
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $parts = @()
    if ($userPath) { $parts += $userPath }
    if ($machinePath) { $parts += $machinePath }
    $env:Path = ($parts -join ';')
}

function Ensure-UserPathPrefix {
    param([string]$DirPath)
    if (-not (Test-Path -LiteralPath $DirPath -PathType Container)) { return }
    $normalized = $DirPath.TrimEnd('\')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $entries = @()
    if ($userPath) {
        $entries = @($userPath -split ';' | Where-Object { $_ -and $_.Trim() })
    }
    $alreadyFirst = $entries.Count -gt 0 -and $entries[0].TrimEnd('\').Equals($normalized, [StringComparison]::OrdinalIgnoreCase)
    if (-not $alreadyFirst) {
        $filtered = @($entries | Where-Object { -not $_.TrimEnd('\').Equals($normalized, [StringComparison]::OrdinalIgnoreCase) })
        $newUserPath = (@($normalized) + $filtered) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newUserPath, 'User')
        Refresh-ProcessPath
        Write-Step "사용자 PATH 앞쪽에 경로 추가: $normalized"
    }
}

function Invoke-QuietProcess {
    param(
        [string]$FilePath,
        [string[]]$Arguments
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $FilePath @Arguments 2>$null
        $code = $LASTEXITCODE
        return [pscustomobject]@{
            ExitCode = $code
            Output   = @($output)
        }
    }
    finally {
        $ErrorActionPreference = $prev
    }
}

function Test-WingetAvailable {
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $cmd) { return $false }
    try {
        $res = Invoke-QuietProcess -FilePath $cmd.Source -Arguments @('--version')
        return ($res.ExitCode -eq 0)
    }
    catch {
        return $false
    }
}

function Test-NodeExecutable {
    param([string]$ExePath)
    if (-not $ExePath -or -not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { return $null }
    try {
        $res = Invoke-QuietProcess -FilePath $ExePath -Arguments @('-v')
        $ver = $res.Output | Where-Object { $_ } | Select-Object -First 1
        if ($res.ExitCode -ne 0 -or -not $ver) { return $null }
        $verText = ([string]$ver).Trim().TrimStart('v')
        $parsed = [version]$verText
        if ($parsed.Major -ge 16) {
            return [pscustomobject]@{ Path = $ExePath; Version = $verText; Major = $parsed.Major }
        }
    }
    catch { }
    return $null
}

function Find-NodeInstallation {
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($cmd in (Get-Command node.exe -All -ErrorAction SilentlyContinue)) {
        if ($cmd.Source) { $candidates.Add($cmd.Source) }
    }
    $candidates.Add((Join-Path $env:ProgramFiles 'nodejs\node.exe'))
    if (${env:ProgramFiles(x86)}) {
        $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'nodejs\node.exe'))
    }
    if ($env:LOCALAPPDATA) {
        $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\nodejs\node.exe'))
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        $info = Test-NodeExecutable -ExePath $candidate
        if ($info) { return $info }
    }
    return $null
}

function Test-PythonExecutable {
    param([string]$ExePath)
    if (-not $ExePath -or -not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { return $null }
    if ($ExePath -like '*\Microsoft\WindowsApps\*') { return $null }
    try {
        $res = Invoke-QuietProcess -FilePath $ExePath -Arguments @('-c', "import sys; print('{}.{}.{}'.format(sys.version_info.major, sys.version_info.minor, sys.version_info.micro))")
        $out = $res.Output | Where-Object { $_ } | Select-Object -First 1
        if ($res.ExitCode -ne 0 -or -not $out) { return $null }
        $verText = ([string]$out).Trim()
        $parsed = [version]$verText
        if ($parsed.Major -eq 3 -and $parsed.Minor -ge 8) {
            return [pscustomobject]@{ Path = $ExePath; Version = $verText }
        }
    }
    catch { }
    return $null
}

function Find-PythonInstallation {
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($cmd in (Get-Command python.exe -All -ErrorAction SilentlyContinue)) {
        if ($cmd.Source) { $candidates.Add($cmd.Source) }
    }

    $pyLauncher = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($pyLauncher) {
        try {
            $res = Invoke-QuietProcess -FilePath $pyLauncher.Source -Arguments @('-3', '-c', 'import sys; print(sys.executable)')
            $resolved = $res.Output | Where-Object { $_ } | Select-Object -First 1
            if ($res.ExitCode -eq 0 -and $resolved) { $candidates.Add(([string]$resolved).Trim()) }
        }
        catch { }
    }

    $searchRoots = @()
    if ($env:LOCALAPPDATA) { $searchRoots += (Join-Path $env:LOCALAPPDATA 'Programs\Python') }
    if ($env:ProgramFiles) { $searchRoots += $env:ProgramFiles }
    $searchRoots += 'C:\'

    foreach ($root in $searchRoots) {
        if (Test-Path -LiteralPath $root -PathType Container) {
            foreach ($dir in (Get-ChildItem -LiteralPath $root -Directory -Filter 'Python3*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
                $candidates.Add((Join-Path $dir.FullName 'python.exe'))
            }
        }
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        $info = Test-PythonExecutable -ExePath $candidate
        if ($info) { return $info }
    }
    return $null
}

function Install-NodeJs {
    if (Test-WingetAvailable) {
        Write-Step 'winget으로 Node.js LTS를 설치합니다...'
        & winget.exe install --id OpenJS.NodeJS.LTS -e --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -eq 0) {
            Refresh-ProcessPath
            return
        }
        Write-Warn "winget 설치가 종료 코드 $LASTEXITCODE 로 끝났습니다. 공식 MSI 설치로 전환합니다."
    }

    Write-Step '공식 Node.js 배포 서버에서 최신 LTS MSI를 확인합니다...'
    $index = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json' -TimeoutSec 30
    $lts = $index | Where-Object { $_.lts } | Select-Object -First 1
    if (-not $lts) { throw 'Node.js LTS 버전 정보를 가져오지 못했습니다.' }

    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $fileName = "node-$($lts.version)-$arch.msi"
    $url = "https://nodejs.org/dist/$($lts.version)/$fileName"
    $tempFile = Join-Path $env:TEMP $fileName

    Write-Step "다운로드 중: $url"
    Invoke-WebRequest -Uri $url -OutFile $tempFile -TimeoutSec 120
    try {
        Write-Step 'Node.js MSI 설치를 실행합니다...'
        $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$tempFile`" /passive /norestart" -Wait -PassThru
        if ($proc.ExitCode -ne 0 -and $proc.ExitCode -ne 3010) {
            throw "Node.js 설치 실패 (종료 코드: $($proc.ExitCode))"
        }
    }
    finally {
        Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
    }
    Refresh-ProcessPath
}

function Install-Python3 {
    if (Test-WingetAvailable) {
        Write-Step 'winget으로 Python 3.12를 설치합니다 (PATH 자동 등록 포함)...'
        & winget.exe install --id Python.Python.3.12 -e --accept-package-agreements --accept-source-agreements --override '/passive PrependPath=1 Include_test=0'
        if ($LASTEXITCODE -eq 0) {
            Refresh-ProcessPath
            return
        }
        Write-Warn "winget 설치가 종료 코드 $LASTEXITCODE 로 끝났습니다. 공식 설치 파일 다운로드로 전환합니다."
    }

    $archSuffix = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'amd64' }
    $pyVersion = '3.12.10'
    $fileName = "python-$pyVersion-$archSuffix.exe"
    $url = "https://www.python.org/ftp/python/$pyVersion/$fileName"
    $tempFile = Join-Path $env:TEMP $fileName

    Write-Step "다운로드 중: $url"
    Invoke-WebRequest -Uri $url -OutFile $tempFile -TimeoutSec 120
    try {
        Write-Step 'Python 3 설치를 실행합니다 (PATH 자동 등록 포함)...'
        $proc = Start-Process -FilePath $tempFile -ArgumentList '/passive PrependPath=1 Include_test=0' -Wait -PassThru
        if ($proc.ExitCode -ne 0 -and $proc.ExitCode -ne 3010) {
            throw "Python 3 설치 실패 (종료 코드: $($proc.ExitCode))"
        }
    }
    finally {
        Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
    }
    Refresh-ProcessPath
}

Write-Host '=== CHRONOS SYSTEM 환경 점검 및 필수 프로그램 설치 ===' -ForegroundColor White
Write-Host "프로젝트 폴더: $ProjectRoot"
Write-Host ''

# 1. Windows built-in checks
Write-Step 'Windows 내장 구성요소(.NET Framework / PowerShell)를 확인합니다...'
$netDir = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
if (-not (Test-Path -LiteralPath $netDir -PathType Container)) {
    $netDir = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319'
}
if (Test-Path -LiteralPath $netDir -PathType Container) {
    Write-Pass ".NET Framework 4.x 확인됨 ($netDir)"
}
else {
    Write-Warn '.NET Framework 4.x 경로를 찾지 못했습니다. AdmissionArchive.exe 실행 시 설치가 필요할 수 있습니다.'
}
Write-Pass "Windows PowerShell $($PSVersionTable.PSVersion)"

# 2. Node.js check / install
Write-Step 'Node.js 설치 상태를 확인합니다...'
$nodeInfo = Find-NodeInstallation
if ($nodeInfo) {
    Write-Pass "Node.js v$($nodeInfo.Version) 확인됨 ($($nodeInfo.Path))"
}
elseif ($CheckOnly) {
    Write-Fail 'Node.js (v16 이상, LTS 권장)가 설치되어 있지 않습니다.'
}
else {
    Install-NodeJs
    $nodeInfo = Find-NodeInstallation
    if (-not $nodeInfo) {
        throw 'Node.js 설치 후에도 node.exe를 찾지 못했습니다. 창을 닫고 다시 실행해 보세요.'
    }
    Write-Pass "Node.js v$($nodeInfo.Version) 설치 완료 ($($nodeInfo.Path))"
}

if ($nodeInfo -and -not $CheckOnly) {
    $nodeCmd = Get-Command node.exe -ErrorAction SilentlyContinue
    if (-not $nodeCmd) {
        Ensure-UserPathPrefix -DirPath (Split-Path $nodeInfo.Path -Parent)
    }
}

# 3. Python 3 check / install
Write-Step 'Python 3 설치 상태를 확인합니다...'
$pythonInfo = Find-PythonInstallation
if ($pythonInfo) {
    Write-Pass "Python $($pythonInfo.Version) 확인됨 ($($pythonInfo.Path))"
}
elseif ($CheckOnly) {
    Write-Fail 'Python 3 (3.8 이상)가 설치되어 있지 않거나 Windows Store 별칭만 존재합니다.'
}
else {
    Install-Python3
    $pythonInfo = Find-PythonInstallation
    if (-not $pythonInfo) {
        throw 'Python 3 설치 후에도 python.exe를 찾지 못했습니다. 창을 닫고 다시 실행해 보세요.'
    }
    Write-Pass "Python $($pythonInfo.Version) 설치 완료 ($($pythonInfo.Path))"
}

if ($pythonInfo -and -not $CheckOnly) {
    $firstPython = Get-Command python.exe -ErrorAction SilentlyContinue
    $firstOk = $firstPython -and (Test-PythonExecutable -ExePath $firstPython.Source)
    if (-not $firstOk) {
        Ensure-UserPathPrefix -DirPath (Split-Path $pythonInfo.Path -Parent)
    }
}

# 4. Bundled project files & syntax verification
Write-Step '프로젝트 내장 파일 및 실행 검증을 수행합니다...'
$requiredFiles = @(
    'index.html',
    'server.js',
    'AdmissionArchive.exe',
    'scripts\read-source-dates.ps1',
    'scripts\read-xlsb-results.py',
    'scripts\vendor\pyxlsb\__init__.py',
    'assets\fonts\NanumGothic.ttf'
)
$missingFiles = @()
foreach ($rel in $requiredFiles) {
    $full = Join-Path $ProjectRoot $rel
    if (-not (Test-Path -LiteralPath $full)) {
        $missingFiles += $rel
    }
}
if ($missingFiles.Count -gt 0) {
    Write-Fail "필수 프로젝트 파일이 누락되었습니다: $($missingFiles -join ', ')"
    exit 1
}
Write-Pass '번들 파일(pyxlsb, NanumGothic 폰트, 실행 스크립트) 모두 존재함'

$failed = $false
if ($nodeInfo) {
    $nodeCheck = Invoke-QuietProcess -FilePath $nodeInfo.Path -Arguments @('--check', (Join-Path $ProjectRoot 'server.js'))
    if ($nodeCheck.ExitCode -eq 0) {
        Write-Pass 'server.js 문법 검증 통과'
    }
    else {
        Write-Fail 'server.js 문법 검증 실패'
        $failed = $true
    }
}
else {
    $failed = $true
}

if ($pythonInfo) {
    $vendorPath = (Join-Path $ProjectRoot 'scripts\vendor') -replace '\\', '\\'
    $pyRes = Invoke-QuietProcess -FilePath $pythonInfo.Path -Arguments @('-c', "import sys; sys.path.insert(0, '$vendorPath'); import pyxlsb; print(pyxlsb.__version__)")
    $pyCheck = $pyRes.Output | Where-Object { $_ } | Select-Object -First 1
    if ($pyRes.ExitCode -eq 0 -and $pyCheck) {
        Write-Pass "내장 pyxlsb ($(([string]$pyCheck).Trim())) 로드 검증 통과"
    }
    else {
        Write-Fail '내장 pyxlsb 로드 검증 실패'
        $failed = $true
    }
}
else {
    $failed = $true
}

Write-Host ''
if ($failed) {
    Write-Fail '일부 필수 구성요소가 준비되지 않았습니다.'
    exit 1
}

Write-Pass '모든 의존성이 준비되었습니다. AdmissionArchive.exe 를 실행하여 CHRONOS SYSTEM 을 시작하세요.'
exit 0
