<# :
@echo off
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([System.IO.File]::ReadAllText('%~f0'))"
if %errorlevel%==10 exit /b
pause
exit /b
#>

# ============================ CONFIGURATION ============================
$username        = "0"       # extra instances become [name]2, [name]3, ...
$ram             = "2G"
$ramBackground   = "2G"        # heap for 2nd, 3rd... instances (they also run at lower priority)
$hideTerminal    = $false       # true: close this window once the game window opens (log goes to logs\launcher-<name>.out.log)
                               # false: keep this window open and show the game log live
$hideTimeoutSec  = 120         # how long to wait for the game window before closing anyway

# "release"  -> newest release (downloaded automatically if missing)
# "snapshot" -> newest snapshot (downloaded automatically if missing)
# "1.21.4"   -> that exact version (downloaded if missing)
# "local"    -> newest version already in versions\ (never touches the network)
$version         = "release"
$autoInstallJava = $true       # true: auto-download portable Eclipse Temurin JRE to .\runtime\ if missing
$downloadThreads = 8          # concurrent download workers (8-16 recommended)
$manifestTtlMin  = 60          # how long the version list is cached
$logRetentionDay = 7           # delete launcher-*.log files older than N days
$jvmExtra = @()         # optional extra JVM flags (G1GC is already default in modern Java)
# =======================================================================

# Optional CLI overrides: LaunchMC.bat [version] [username]
if ($args.Count -ge 1 -and $args[0]) { $version  = $args[0] }
if ($args.Count -ge 2 -and $args[1]) { $username = $args[1] }

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::DefaultConnectionLimit = 64
Add-Type -AssemblyName System.Net.Http
Add-Type -AssemblyName System.IO.Compression.FileSystem

$sw          = [Diagnostics.Stopwatch]::StartNew()
$root        = (Get-Location).Path
[Environment]::CurrentDirectory = $root
$manifestUrl = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
$assetsUrl   = "https://resources.download.minecraft.net"
$osArch      = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }

function Write-Step($msg, $color = 'Gray') {
    $sec = "{0,6:N2}s" -f ($sw.ElapsedMilliseconds / 1000.0)
    Write-Host "[$sec] $msg" -ForegroundColor $color
}

function New-SharedHttpClient([int]$timeoutSec = 300) {
    $handler = New-Object System.Net.Http.HttpClientHandler
    $handler.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
    $client = New-Object System.Net.Http.HttpClient($handler)
    $client.Timeout = [TimeSpan]::FromSeconds($timeoutSec)
    $client.DefaultRequestHeaders.UserAgent.ParseAdd("PortableMCLauncher/3.1")
    return $client
}

# =======================================================================
# 1. RESOLVER (Version manifest, rule evaluation, Java discovery)
# =======================================================================
function Test-Rules($rules) {
    if (-not $rules) { return $true }
    $ok = $false
    foreach ($r in $rules) {
        $m = $true
        if ($r.os) {
            if ($r.os.name -and $r.os.name -ne 'windows') { $m = $false }
            if ($r.os.arch -and $r.os.arch -ne $osArch)    { $m = $false }
        }
        if ($r.features) {
            # Ignore optional feature blocks (is_demo_user, has_custom_resolution, is_quick_play_*)
            $m = $false
        }
        if ($m) { $ok = ($r.action -eq 'allow') }
    }
    return $ok
}

function Resolve-MinecraftVersion($versionsDir, $targetVer, $ttlMin, $http) {
    $ver = $null; $entry = $null
    if ($targetVer -ne 'local') {
        $manifest = $null
        try {
            $mc = "$versionsDir\.manifest.json"
            $stale = (-not [IO.File]::Exists($mc)) -or (((Get-Date) - [IO.File]::GetLastWriteTime($mc)).TotalMinutes -gt $ttlMin)
            if ($stale) {
                Write-Step "Checking Mojang version manifest..." "DarkGray"
                $text = $http.GetStringAsync($manifestUrl).GetAwaiter().GetResult()
                [IO.File]::WriteAllText("$mc.part", $text)
                [IO.File]::Delete($mc)
                [IO.File]::Move("$mc.part", $mc)
            }
            $manifest = [IO.File]::ReadAllText($mc) | ConvertFrom-Json
        } catch {
            Write-Step "[WARN] Could not reach Mojang ($($_.Exception.Message)); falling back to local versions." "Yellow"
        }
        if ($manifest) {
            $ver   = if ($targetVer -in 'release', 'snapshot') { $manifest.latest.$targetVer } else { $targetVer }
            $entry = $manifest.versions | Where-Object { $_.id -eq $ver } | Select-Object -First 1
            if (-not $entry) { throw "Version '$ver' does not exist in the Mojang version manifest." }
        }
    }
    if (-not $ver) {
        if ($targetVer -notin 'release', 'snapshot', 'local') {
            $ver = $targetVer
        } else {
            $latestDir = Get-ChildItem $versionsDir -Directory -ErrorAction SilentlyContinue |
                         Where-Object { [IO.File]::Exists("$($_.FullName)\$($_.Name).json") } |
                         Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $latestDir) { throw "No local version found in versions\ and the version list is unavailable." }
            $ver = $latestDir.Name
        }
    }
    return @{ Version = $ver; Entry = $entry }
}

function Get-JavaMajor($exe) {
    $rel = Join-Path (Split-Path (Split-Path $exe)) 'release'
    if ([IO.File]::Exists($rel) -and ([IO.File]::ReadAllText($rel) -match 'JAVA_VERSION="(\d+)')) { return [int]$matches[1] }
    $ErrorActionPreference = 'Continue'
    if ((& $exe -version 2>&1 | Out-String) -match 'version "(\d+)') { return [int]$matches[1] }
    return 0
}

function Test-JavaExe($exe, [int]$minMajor) {
    if (-not $exe -or -not [IO.File]::Exists($exe)) { return 0 }
    $maj = Get-JavaMajor $exe
    if ($maj -lt $minMajor) { return 0 }
    try {
        $psi = New-Object Diagnostics.ProcessStartInfo($exe, "-version")
        $psi.RedirectStandardError  = $true
        $psi.RedirectStandardOutput = $true
        $psi.UseShellExecute        = $false
        $psi.CreateNoWindow         = $true
        $p = [Diagnostics.Process]::Start($psi)
        $p.WaitForExit(5000) | Out-Null
        if ($p.ExitCode -eq 0) { return $maj }
    } catch { }
    return 0
}

function Find-Java([int]$minMajor, $cachedPath, [int]$cachedMajor) {
    # Fast path: trust cached path + cached major version if executable still exists on disk
    if ($cachedPath -and $cachedMajor -ge $minMajor -and [IO.File]::Exists($cachedPath)) {
        return @{ Path = $cachedPath; Major = $cachedMajor; FromCache = $true }
    }

    $candidates = [Collections.Generic.List[string]]::new()
    if ($cachedPath) { $candidates.Add($cachedPath) }

    # 1. Bundled portable runtime (.\runtime\...\bin\java.exe)
    if (Test-Path "$root\runtime") {
        Get-ChildItem "$root\runtime" -Recurse -Depth 3 -Filter java.exe -ErrorAction SilentlyContinue | ForEach-Object { $candidates.Add($_.FullName) }
    }
    # 2. JAVA_HOME
    if ($env:JAVA_HOME) { $candidates.Add("$env:JAVA_HOME\bin\java.exe") }
    # 3. Standard vendor directories (shallow probe, no deep tree walks)
    foreach ($base in "$env:ProgramFiles\Java", "$env:ProgramFiles\Eclipse Adoptium", "$env:ProgramFiles\Microsoft", "$env:ProgramFiles\Zulu", "$env:ProgramFiles\Amazon Corretto") {
        if (Test-Path $base) {
            Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | ForEach-Object { $candidates.Add("$($_.FullName)\bin\java.exe") }
        }
    }
    # 4. System PATH
    $cmd = Get-Command java.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }

    foreach ($exe in ($candidates | Select-Object -Unique)) {
        $maj = Test-JavaExe $exe $minMajor
        if ($maj -ge $minMajor) {
            return @{ Path = $exe; Major = $maj; FromCache = $false }
        }
    }
    return $null
}

# =======================================================================
# 2. INSTALLER (Streaming downloads + incremental SHA-1 + portable JRE)
# =======================================================================
function Get-FileSha1($path) {
    $sha1 = [Security.Cryptography.SHA1]::Create()
    $fs   = [IO.File]::OpenRead($path)
    try {
        return ([BitConverter]::ToString($sha1.ComputeHash($fs)) -replace '-', '').ToLowerInvariant()
    } finally {
        $fs.Dispose()
        $sha1.Dispose()
    }
}

function Get-Files($items, $http, [int]$threads = 8) {
    $todo = @(foreach ($i in $items) {
        $fi = [IO.FileInfo]$i.Path
        if (-not $fi.Exists) { $i; continue }
        if ($i.Size -gt 0 -and $fi.Length -ne $i.Size) { $i; continue }
        if ($i.Sha1 -and (Get-FileSha1 $i.Path) -ne $i.Sha1.ToLowerInvariant()) { $i; continue }
    })
    if ($todo.Count -eq 0) { return }
    Write-Step "Downloading & verifying $($todo.Count) file(s) ($threads threads)..." "Cyan"

    $totalKnownBytes = [long]0
    foreach ($i in $todo) {
        if ($i.Size -gt 0) { $totalKnownBytes += [long]$i.Size }
    }
    # ConcurrentDictionary with boxed-int keys is thread-safe and immune to PowerShell array/ref marshalling quirks
    $prog = [System.Collections.Concurrent.ConcurrentDictionary[int, long]]::new()
    $null = $prog.TryAdd(0, [long]0)               # 0: DoneFiles
    $null = $prog.TryAdd(1, [long]0)               # 1: BytesRead
    $null = $prog.TryAdd(2, $totalKnownBytes)      # 2: TotalBytes

    $pool = [runspacefactory]::CreateRunspacePool(1, $threads)
    $pool.Open()
    $worker = {
        param($url, $path, $expectedSha1, $client, $prog)
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
        $tmp = "$path.part"
        $err = ""
        for ($t = 0; $t -lt 3; $t++) {
            $resp = $null; $netStream = $null; $fs = $null; $sha1 = $null
            $fileBytes = [long]0
            try {
                $resp = $client.GetAsync($url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
                $null = $resp.EnsureSuccessStatusCode()
                if ($prog[2] -le 0 -and $resp.Content.Headers.ContentLength) {
                    $prog[2] = [long]$resp.Content.Headers.ContentLength
                }

                $netStream = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                $fs   = [IO.File]::Create($tmp)
                $sha1 = [Security.Cryptography.SHA1]::Create()

                $buf = New-Object byte[] 65536
                while (($read = $netStream.Read($buf, 0, $buf.Length)) -gt 0) {
                    $fs.Write($buf, 0, $read)
                    $null = $sha1.TransformBlock($buf, 0, $read, $buf, 0)
                    $fileBytes += $read
                    $null = $prog.AddOrUpdate(1, [long]$read, [Func[int, long, long]]{ param($k, $v) $v + [long]$read })
                }
                $null = $sha1.TransformFinalBlock($buf, 0, 0)
                $actualHash = ([BitConverter]::ToString($sha1.Hash) -replace '-', '').ToLowerInvariant()

                $fs.Dispose(); $fs = $null
                if ($expectedSha1 -and $actualHash -ne $expectedSha1.ToLowerInvariant()) {
                    throw "SHA-1 mismatch (expected $expectedSha1, got $actualHash)"
                }
                [IO.File]::Delete($path)
                [IO.File]::Move($tmp, $path)
                $null = $prog.AddOrUpdate(0, [long]1, [Func[int, long, long]]{ param($k, $v) $v + [long]1 })
                return
            } catch {
                if ($fileBytes -gt 0) {
                    $neg = -$fileBytes
                    $null = $prog.AddOrUpdate(1, [long]0, [Func[int, long, long]]{ param($k, $v) [math]::Max([long]0, $v + $neg) })
                }
                $err = $_.Exception.Message
                Start-Sleep -Milliseconds 500
            } finally {
                if ($fs)        { $fs.Dispose() }
                if ($netStream) { $netStream.Dispose() }
                if ($resp)      { $resp.Dispose() }
                if ($sha1)      { $sha1.Dispose() }
                if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
            }
        }
        "$url : $err"
    }

    $jobs = @()
    try {
        $jobs = @(foreach ($i in $todo) {
            $ps = [powershell]::Create().AddScript($worker).AddArgument($i.Url).AddArgument($i.Path).AddArgument($i.Sha1).AddArgument($http).AddArgument($prog)
            $ps.RunspacePool = $pool
            [pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke() }
        })

        # Poll progress from main thread until all workers complete
        while ($true) {
            $done    = $prog[0]
            $bytes   = $prog[1]
            $tot     = $prog[2]
            $mb      = [math]::Round($bytes / 1MB, 1)
            $allDone = -not ($jobs | Where-Object { -not $_.H.IsCompleted })

            if ($tot -gt 0) {
                $totMb = [math]::Round($tot / 1MB, 1)
                $pct   = if ($allDone) { 100 } else { [math]::Min(99, [math]::Floor(($bytes * 100) / $tot)) }
                $bar   = ('#' * [math]::Floor($pct / 5)).PadRight(20, '-')
                [Console]::Write("`r  [$bar] $pct% ($mb / $totMb MB) - $done/$($todo.Count) files   ")
            } else {
                [Console]::Write("`r  Downloaded $mb MB ($done/$($todo.Count) files)...   ")
            }

            if ($allDone) { break }
            Start-Sleep -Milliseconds 150
        }
        [Console]::WriteLine("")

        $errors = @()
        foreach ($j in $jobs) {
            $r = $j.PS.EndInvoke($j.H)
            if ($r.Count) { $errors += $r }
            $j.PS.Dispose()
        }
        if ($errors.Count) { throw "Download failed:`n$($errors -join "`n")" }
    } finally {
        $pool.Close()
        $pool.Dispose()
    }
}

function Install-PortableJava([int]$major, $http) {
    $arch = if ($osArch -eq 'arm64') { 'aarch64' } else { 'x64' }
    $apiUrl  = "https://api.adoptium.net/v3/binary/latest/$major/ga/windows/$arch/jre/hotspot/normal/eclipse"
    $zipPath = "$root\runtime\temurin-$major.zip"
    $destDir = "$root\runtime\jre-$major"

    Write-Step "Java $major+ not found locally. Downloading portable Eclipse Temurin JRE $major ($arch)..." "Yellow"
    [IO.Directory]::CreateDirectory($destDir) | Out-Null
    Get-Files @(@{ Url = $apiUrl; Path = $zipPath; Size = 0; Sha1 = $null }) $http 1

    Write-Step "Extracting portable JRE to .\runtime\jre-$major..." "Cyan"
    [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $destDir)
    [IO.File]::Delete($zipPath)

    $exe = Get-ChildItem $destDir -Recurse -Depth 3 -Filter java.exe | Select-Object -First 1 -ExpandProperty FullName
    if (-not $exe) { throw "Failed to locate java.exe after extracting portable JRE." }
    return @{ Path = $exe; Major = (Get-JavaMajor $exe); FromCache = $false }
}

function Build-ArgumentTemplates($json) {
    $jvmTpl  = [Collections.Generic.List[string]]::new()
    $gameTpl = [Collections.Generic.List[string]]::new()

    if ($json.arguments -and $json.arguments.jvm) {
        $skipNext = $false
        foreach ($item in $json.arguments.jvm) {
            if ($skipNext) { $skipNext = $false; continue }
            if ($item -is [string]) {
                if ($item -eq '-cp') { $skipNext = $true; continue }
                if ($item -ne '${classpath}') { $jvmTpl.Add($item) }
            } elseif (Test-Rules $item.rules) {
                foreach ($v in @($item.value)) {
                    if ($v -eq '-cp') { continue }
                    if ($v -ne '${classpath}') { $jvmTpl.Add([string]$v) }
                }
            }
        }
    } else {
        $jvmTpl.Add('-Djava.library.path=${natives_directory}')
    }

    if ($json.arguments -and $json.arguments.game) {
        foreach ($item in $json.arguments.game) {
            if ($item -is [string]) {
                $gameTpl.Add($item)
            } elseif (Test-Rules $item.rules) {
                foreach ($v in @($item.value)) { $gameTpl.Add([string]$v) }
            }
        }
    } elseif ($json.minecraftArguments) {
        foreach ($tok in ($json.minecraftArguments -split '\s+')) {
            if ($tok) { $gameTpl.Add($tok) }
        }
    }

    return @{ Jvm = @($jvmTpl); Game = @($gameTpl) }
}

# =======================================================================
# 3. RUNNER (Argument substitution, multi-instance mutex, log tailing)
# =======================================================================
function Clear-OldLogs($logsDir, [int]$days) {
    if (-not (Test-Path $logsDir)) { return }
    $cutoff = (Get-Date).AddDays(-$days)
    Get-ChildItem $logsDir -Filter "launcher-*.log" -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $cutoff } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

function Get-RunningInstances($normalizedRoot) {
    $instances = @()
    foreach ($p in Get-CimInstance Win32_Process -Filter "Name='java.exe'" -ErrorAction SilentlyContinue) {
        if (-not $p.CommandLine) { continue }
        if ($p.CommandLine -match '--gameDir\s+(?:"([^"]+)"|(\S+))') {
            $procDir = if ($matches[1]) { $matches[1] } else { $matches[2] }
            try {
                if ([IO.Path]::GetFullPath($procDir).TrimEnd('\') -eq $normalizedRoot) {
                    if ($p.CommandLine -match '--username\s+(?:"([^"]+)"|(\S+))') {
                        $instances += if ($matches[1]) { $matches[1] } else { $matches[2] }
                    }
                }
            } catch { }
        }
    }
    return $instances
}

function Expand-LaunchTemplates($tpl, $vars) {
    $out = [Collections.Generic.List[string]]::new()
    foreach ($arg in @($tpl.Jvm) + @('@' + $vars['classpath_file']) + @($vars['main_class']) + @($tpl.Game)) {
        $expanded = $arg
        foreach ($k in $vars.Keys) {
            $expanded = $expanded.Replace('${' + $k + '}', $vars[$k])
        }
        $out.Add($expanded)
    }
    return $out
}

# =======================================================================
# MAIN EXECUTION PIPELINE
# =======================================================================
$http = New-SharedHttpClient
try {
    $tStart = $sw.ElapsedMilliseconds
    Clear-OldLogs "$root\logs" $logRetentionDay

    # --- Phase 1: Resolve version ---
    $versionsDir = "$root\versions"
    [IO.Directory]::CreateDirectory($versionsDir) | Out-Null
    $resolved = Resolve-MinecraftVersion $versionsDir $version $manifestTtlMin $http
    $ver   = $resolved.Version
    $entry = $resolved.Entry
    $tResolve = $sw.ElapsedMilliseconds

    $verDir     = "$versionsDir\$ver"
    $jsonPath   = "$verDir\$ver.json"
    $jarPath    = "$verDir\$ver.jar"
    $cpCache    = "$verDir\cp.cache"
    $metaCache  = "$verDir\meta.cache"
    $argsCache  = "$verDir\args.cache.json"
    $nativesDir = "$verDir\natives"

    # --- Phase 2: Verify or install caches ---
    $cached = [IO.File]::Exists($cpCache) -and [IO.File]::Exists($metaCache) -and [IO.File]::Exists($argsCache) -and [IO.File]::Exists($jarPath) -and (Test-Path $nativesDir)
    if ($cached) {
        $meta = @(Get-Content $metaCache)
        # Format v3.1: [0]=assetIndex, [1]=mainClass, [2]=verType, [3]=reqJavaMajor, [4]=javaPath, [5]=javaActualMajor, [6]=schemaVer
        if ($meta.Count -lt 7 -or $meta[6] -ne 'v3.1' -or [int]$meta[3] -lt 8) { $cached = $false }
    }

    if ($cached) {
        Write-Step "Fast-launching $ver (cached)..." "Green"
        $tpl = [IO.File]::ReadAllText($argsCache) | ConvertFrom-Json
    } else {
        Write-Step "First-time setup & SHA-1 verification for $ver..." "Cyan"
        if (-not [IO.File]::Exists($jsonPath)) {
            if (-not $entry) { throw "Version '$ver' is not installed and cannot be downloaded offline." }
            Get-Files @(@{ Url = $entry.url; Path = $jsonPath; Size = 0; Sha1 = $entry.sha1 }) $http 1
        }
        $json = [IO.File]::ReadAllText($jsonPath) | ConvertFrom-Json

        $cp = [Collections.Generic.HashSet[string]]::new()
        $nativeJars = [Collections.Generic.List[string]]::new()
        $dl = [Collections.Generic.List[object]]::new()
        $dl.Add(@{ Url = $json.downloads.client.url; Path = $jarPath; Size = $json.downloads.client.size; Sha1 = $json.downloads.client.sha1 })

        foreach ($lib in $json.libraries) {
            if (-not (Test-Rules $lib.rules)) { continue }

            $art = $lib.downloads.artifact
            $p = $null
            if ($art.path) {
                $p = "$root\libraries\" + ($art.path -replace '/', '\')
                $dl.Add(@{ Url = $art.url; Path = $p; Size = $art.size; Sha1 = $art.sha1 })
            } elseif ($lib.name) {
                $parts = $lib.name -split ':'
                $cls = if ($parts.Count -ge 4) { "-" + $parts[3] } else { "" }
                $rel = "$($parts[0] -replace '\.', '/')/$($parts[1])/$($parts[2])/$($parts[1])-$($parts[2])$cls.jar"
                $p = "$root\libraries\" + ($rel -replace '/', '\')
                if ($lib.url) { $dl.Add(@{ Url = ($lib.url.TrimEnd('/') + "/" + $rel); Path = $p; Size = 0; Sha1 = $null }) }
            }
            if ($p) {
                [void]$cp.Add(($p -replace '\\', '/'))
                if ($p -like "*-natives-windows*.jar") { $nativeJars.Add($p) }
            }

            $cls = $lib.downloads.classifiers.'natives-windows'
            if ($cls.path) {
                $np = "$root\libraries\" + ($cls.path -replace '/', '\')
                $dl.Add(@{ Url = $cls.url; Path = $np; Size = $cls.size; Sha1 = $cls.sha1 })
                $nativeJars.Add($np)
            }
        }

        $aiPath = "$root\assets\indexes\$($json.assetIndex.id).json"
        $dl.Add(@{ Url = $json.assetIndex.url; Path = $aiPath; Size = $json.assetIndex.size; Sha1 = $json.assetIndex.sha1 })
        Get-Files $dl $http $downloadThreads

        # Assets
        $idx = [IO.File]::ReadAllText($aiPath) | ConvertFrom-Json
        $assetItems = foreach ($o in $idx.objects.PSObject.Properties) {
            $h = $o.Value.hash; $pre = $h.Substring(0, 2)
            @{ Url = "$assetsUrl/$pre/$h"; Path = "$root\assets\objects\$pre\$h"; Size = $o.Value.size; Sha1 = $h }
        }
        Get-Files $assetItems $http $downloadThreads

        # Natives
        [IO.Directory]::CreateDirectory($nativesDir) | Out-Null
        foreach ($nJar in $nativeJars) {
            $zip = [IO.Compression.ZipFile]::OpenRead($nJar)
            try {
                foreach ($e in $zip.Entries) {
                    if ($e.Name -like "*.dll") {
                        $dest = Join-Path $nativesDir $e.Name
                        if (-not [IO.File]::Exists($dest)) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true) }
                    }
                }
            } finally {
                $zip.Dispose()
            }
        }

        [void]$cp.Add(($jarPath -replace '\\', '/'))
        # Write top-level Java @argfile (-cp on line 1, quoted classpath on line 2)
        [IO.File]::WriteAllText($cpCache, "-cp`r`n`"$($cp -join ';')`"", [Text.Encoding]::ASCII)

        $tpl = Build-ArgumentTemplates $json
        [IO.File]::WriteAllText($argsCache, ($tpl | ConvertTo-Json -Depth 5 -Compress), [Text.Encoding]::UTF8)

        $mainClass = if ($json.mainClass) { $json.mainClass } else { "net.minecraft.client.main.Main" }
        $javaMajor = if ($json.javaVersion.majorVersion) { $json.javaVersion.majorVersion } else { 17 }
        $meta = @($json.assetIndex.id, $mainClass, $json.type, $javaMajor, "", "0", "v3.1")
        $meta | Set-Content $metaCache -Encoding ASCII
    }

    $assetIdx = $meta[0]; $mainClass = $meta[1]; $verType = $meta[2]; $javaMajor = [int]$meta[3]

    # --- Phase 3: Java Runtime (trusted cache -> fast discovery -> auto-install) ---
    $cachedJavaPath  = if ($meta.Count -ge 5) { $meta[4] } else { "" }
    $cachedJavaMajor = if ($meta.Count -ge 6) { [int]$meta[5] } else { 0 }

    $javaInfo = Find-Java $javaMajor $cachedJavaPath $cachedJavaMajor
    if (-not $javaInfo) {
        if ($autoInstallJava) {
            $javaInfo = Install-PortableJava $javaMajor $http
        } else {
            throw "Java $javaMajor+ not found (needed by $ver). Enable `$autoInstallJava or install a JRE."
        }
    }
    $javaExe = $javaInfo.Path
    $jmaj    = $javaInfo.Major

    Write-Step "Using Java: $javaExe (Java $jmaj)" "Cyan"

    if (-not $javaInfo.FromCache) {
        @($assetIdx, $mainClass, $verType, $javaMajor, $javaExe, $jmaj, "v3.1") | Set-Content $metaCache -Encoding ASCII
    }

    # --- Phase 4: Multi-instance mutex & argument expansion ---
    $normalizedRoot = [IO.Path]::GetFullPath($root).TrimEnd('\')
    $mutexName = "Local\MCLauncher_" + ($normalizedRoot -replace '[\\/:]', '_')
    $mutex  = New-Object Threading.Mutex($false, $mutexName)
    $locked = $false

    try {
        try { $locked = $mutex.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $locked = $true }

        $taken = Get-RunningInstances $normalizedRoot
        $name = $username; $n = 1
        while ($taken -contains $name) { $n++; $name = "$username$n" }

        $secondary = $taken.Count -gt 0
        $jvmBase = @($jvmExtra)
        if ($jmaj -ge 24) { $jvmBase += "--sun-misc-unsafe-memory-access=allow" }
        $jvmMem = if ($secondary) { @("-Xmx$ramBackground") + $jvmBase } else { @("-Xms$ram", "-Xmx$ram") + $jvmBase }

        $vars = @{
            'auth_player_name'  = $name
            'version_name'      = $ver
            'game_directory'    = $root
            'assets_root'       = "$root\assets"
            'assets_index_name' = $assetIdx
            'auth_uuid'         = '00000000-0000-0000-0000-000000000000'
            'auth_access_token' = '0'
            'clientid'          = '0'
            'auth_xuid'         = '0'
            'user_type'         = 'legacy'
            'version_type'      = $verType
            'natives_directory' = $nativesDir
            'launcher_name'     = 'PortableMCLauncher'
            'launcher_version'  = '3.1'
            'classpath_file'    = $cpCache
            'main_class'        = $mainClass
        }

        $gameArgs  = $jvmMem + (Expand-LaunchTemplates $tpl $vars)
        $argString = ($gameArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '

        $tPrep = $sw.ElapsedMilliseconds
        Write-Step "Prep finished (Resolve: $($tResolve - $tStart)ms, Prep: $($tPrep - $tResolve)ms). Launching as $name..." "DarkGray"
        $detach = $secondary -or $hideTerminal

        if (-not $detach) {
            Write-Step "Starting Minecraft ($ver) as $name [live console mode]" "Green"
            $proc = Start-Process -FilePath $javaExe -ArgumentList $argString -NoNewWindow -PassThru
            if ($locked) { $mutex.ReleaseMutex(); $locked = $false }
            $proc.WaitForExit()
        } else {
            [IO.Directory]::CreateDirectory("$root\logs") | Out-Null
            $outLog = "$root\logs\launcher-$name.out.log"
            $errLog = "$root\logs\launcher-$name.err.log"
            if ([IO.File]::Exists($outLog)) { [IO.File]::Delete($outLog) }
            if ([IO.File]::Exists($errLog)) { [IO.File]::Delete($errLog) }

            $proc = Start-Process -FilePath $javaExe -ArgumentList $argString -WindowStyle Hidden -PassThru `
                                  -RedirectStandardOutput $outLog -RedirectStandardError $errLog
            $null = $proc.Handle
            if ($secondary) { try { $proc.PriorityClass = 'BelowNormal' } catch { } }
            if ($locked) { $mutex.ReleaseMutex(); $locked = $false }

            if ($secondary) {
                Write-Step "Started secondary instance as $name (log: logs\launcher-$name.out.log)" "Green"
                Start-Sleep -Milliseconds 800
                exit 10
            }

            Write-Step "Booting Minecraft ($ver) as $name - streaming startup logs until window opens..." "Green"
            $deadline   = (Get-Date).AddSeconds($hideTimeoutSec)
            $lastPos    = 0L
            $firstLogMs = $null

            while (-not $proc.HasExited -and (Get-Date) -lt $deadline) {
                if ([IO.File]::Exists($outLog)) {
                    $fs = $null; $sr = $null
                    try {
                        $fs = [IO.File]::Open($outLog, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                        if ($fs.Length -gt $lastPos) {
                            $null = $fs.Seek($lastPos, [IO.SeekOrigin]::Begin)
                            $sr = New-Object IO.StreamReader($fs)
                            while (-not $sr.EndOfStream) {
                                $line = $sr.ReadLine()
                                if ($line) {
                                    if (-not $firstLogMs) { $firstLogMs = $sw.ElapsedMilliseconds }
                                    Write-Host "  | $line" -ForegroundColor DarkGray
                                }
                            }
                            $lastPos = $fs.Position
                        }
                    } catch { } finally {
                        if ($sr) { $sr.Dispose() }
                        if ($fs) { $fs.Dispose() }
                    }
                }
                $proc.Refresh()
                if ($proc.MainWindowHandle -ne [IntPtr]::Zero) {
                    $jvmBoot = if ($firstLogMs) { "$($firstLogMs - $tPrep)ms" } else { "n/a" }
                    Write-Step "Game window open! (JVM init: $jvmBoot, Total launch: $($sw.ElapsedMilliseconds)ms)" "Green"
                    Start-Sleep -Milliseconds 300
                    break
                }
                Start-Sleep -Milliseconds 250
            }

            if ($proc.HasExited) {
                Write-Host "[ERROR] Minecraft exited during startup (code $($proc.ExitCode)). Last log lines:" -ForegroundColor Red
                foreach ($f in $errLog, $outLog) { if ([IO.File]::Exists($f)) { Get-Content $f -Tail 20 } }
                $crashDir = "$root\crash-reports"
                if (Test-Path $crashDir) {
                    $latestCrash = Get-ChildItem $crashDir -Filter "crash-*.txt" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($latestCrash -and $latestCrash.LastWriteTime -gt (Get-Date).AddMinutes(-2)) {
                        Write-Host "[CRASH REPORT] $($latestCrash.FullName)" -ForegroundColor Yellow
                    }
                }
                exit 1
            }
            exit 10
        }
    } finally {
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
} catch {
    Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
} finally {
    if ($http) { $http.Dispose() }
}
