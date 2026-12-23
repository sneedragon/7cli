$ErrorActionPreference = "Stop"

$repo = "sneedragon/7cli"
$dest = Join-Path $env:LOCALAPPDATA "7cli"
$binDir = Join-Path $dest "bin"
$nodeExe = "node"

$needNode = $true
if (Get-Command node -ErrorAction SilentlyContinue) {
  $major = [int](node -p "process.versions.node.split('.')[0]")
  if ($major -ge 20) { $needNode = $false }
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("7cli-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
  $tgz = Join-Path $tmp "7cli.tar.gz"
  Write-Host "Downloading 7cli..."
  Invoke-WebRequest -Uri "https://github.com/$repo/releases/latest/download/7cli.tar.gz" -OutFile $tgz
  if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
  New-Item -ItemType Directory -Path $dest | Out-Null
  tar -xzf $tgz -C $dest

  if ($needNode) {
    Write-Host "Node.js 20+ not found. Downloading portable Node.js runtime..."
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "win-arm64" } else { "win-x64" }
    $idx = Invoke-RestMethod -Uri "https://nodejs.org/dist/index.json"
    $ver = ($idx | Where-Object { $_.lts -and $_.version -like "v22.*" } | Select-Object -First 1).version
    if (-not $ver) { $ver = "v22.14.0" }
    $nodeZip = Join-Path $tmp "node.zip"
    Invoke-WebRequest -Uri "https://nodejs.org/dist/$ver/node-$ver-$arch.zip" -OutFile $nodeZip
    Expand-Archive -Path $nodeZip -DestinationPath $tmp -Force
    $nodeDir = Join-Path $dest "node"
    New-Item -ItemType Directory -Path $nodeDir | Out-Null
    Copy-Item (Join-Path $tmp "node-$ver-$arch\node.exe") (Join-Path $nodeDir "node.exe")
    $nodeExe = "`"%~dp0..\node\node.exe`""
  }

  $cmd = "@echo off`r`n$nodeExe `"%~dp07cli.mjs`" %*`r`n"
  Set-Content -Path (Join-Path $binDir "7cli.cmd") -Value $cmd -Encoding ASCII
  $rpcCmd = "@echo off`r`n$nodeExe `"%~dp0777-rpc.mjs`" %*`r`n"
  Set-Content -Path (Join-Path $binDir "777-rpc.cmd") -Value $rpcCmd -Encoding ASCII

  $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
  if (-not $userPath -or -not ($userPath.Split(";") -contains $binDir)) {
    [Environment]::SetEnvironmentVariable("Path", ($userPath.TrimEnd(";") + ";" + $binDir).TrimStart(";"), "User")
  }
  if (-not ($env:Path.Split(";") -contains $binDir)) {
    $env:Path = "$env:Path;$binDir"
  }
  Write-Host "Installed 7cli! Run: 7cli"
} finally {
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
