param(
    [int]$Port = 18475,
    [string]$Repo = "XinYunhang/RecallGlass",
    [string]$RepoRoot = "",
    [switch]$NoTray,
    [switch]$OpenBrowser
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

# Ensure Windows native SChannel uses TLS 1.2+ (avoiding OpenSSL EOF issues on this machine)
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 3072 -bor 12288
} catch {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}
[Net.ServicePointManager]::DefaultConnectionLimit = 16

Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.Web

function U {
    param([string]$Escaped)
    return [System.Text.RegularExpressions.Regex]::Unescape($Escaped)
}

if (-not $RepoRoot) {
    $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}
$UiRoot = Join-Path $PSScriptRoot "ui"
$IpaDir = Join-Path $RepoRoot "_ipa"
$TargetWorkflowPath = ".github/workflows/unsigned-ipa.yml"

$LocalAppData = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $env:TEMP }
$RuntimeDir = Join-Path $LocalAppData "RecallGlassActionsMonitor"
if (-not (Test-Path $RuntimeDir)) {
    New-Item -ItemType Directory -Path $RuntimeDir -Force | Out-Null
}
$RuntimeInfoPath = Join-Path $RuntimeDir "server.json"
$StagingRoot = Join-Path $env:TEMP "RecallGlass-ActionsMonitor"
if (-not (Test-Path $StagingRoot)) {
    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null
}

# In-memory caches & shared state
$script:GitHubToken = ""
$script:RateLimit = @{
    limit = $null
    remaining = $null
    resetAt = $null
}
$script:WorkflowsCache = @{
    fetchedAt = [datetime]::MinValue
    items = @()
    defaultWorkflowId = $null
}
$script:RunsListCache = @{}       # key: workflowKey ("all" or id) -> @{ fetchedAt, runs }
$script:JobsCache = @{}           # key: runId -> @{ jobs, baselineComplete }
$script:ArtifactsCache = @{}      # key: runId -> array of artifacts
$script:CommitCache = @{}         # key: sha -> @{ message, author, url }
$script:VersionCache = @{}        # key: sha -> @{ marketing, build, display }
$script:BaselineDurations = @{}   # key: stepName -> median seconds

# Fallback step durations (seconds) calibrated from RecallGlass macos-26 Unsigned IPA runs
$script:DefaultStepBaselines = @{
    "Set up job" = 2.0
    "Run actions/checkout@v4" = 2.0
    "Select newest Xcode" = 1.0
    "Xcode version" = 1.0
    "Install XcodeGen" = 7.0
    "Generate Xcode project" = 1.0
    "Archive (Release, no codesign)" = 112.0
    "Package Full & App-Only unsigned IPAs" = 2.0
    "Upload Full Unsigned IPA" = 2.0
    "Upload AppOnly Unsigned IPA" = 3.0
    "Upload archive log" = 1.0
    "Post Run actions/checkout@v4" = 1.0
    "Complete job" = 2.0
}

$script:SharedApp = [hashtable]::Synchronized(@{
    Url = ""
    IpaDir = $IpaDir
    ShutdownRequested = $false
    Notifications = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
})

$script:PullState = [hashtable]::Synchronized(@{
    status = "idle"
    runId = $null
    runNumber = $null
    stepIndex = 0
    totalSteps = 3
    message = ""
    updatedAt = (Get-Date).ToUniversalTime().ToString("o")
    result = $null
    error = $null
})

$script:ActivePullPowerShell = $null

function Get-GitHubToken {
    param([switch]$ForceRefresh)
    if ($script:GitHubToken -and -not $ForceRefresh) {
        return $script:GitHubToken
    }
    $raw = (& gh auth token 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $raw) {
        throw "Unable to read token from 'gh auth token'. Please run 'gh auth login' first."
    }
    $script:GitHubToken = $raw
    return $script:GitHubToken
}

function Invoke-GitHubJson {
    param(
        [string]$PathOrUrl,
        [int]$TimeoutSec = 15
    )
    $uri = if ($PathOrUrl -like "https://*") {
        $PathOrUrl
    } else {
        "https://api.github.com$PathOrUrl"
    }

    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        $tok = Get-GitHubToken -ForceRefresh:($attempt -gt 0)
        $headers = @{
            Authorization = "Bearer $tok"
            Accept = "application/vnd.github+json"
            "User-Agent" = "RecallGlass-Actions-Monitor"
            "X-GitHub-Api-Version" = "2022-11-28"
        }
        try {
            $resp = Invoke-WebRequest -Uri $uri -Headers $headers -UseBasicParsing -TimeoutSec $TimeoutSec
            if ($resp.Headers["X-RateLimit-Limit"]) {
                $script:RateLimit.limit = [int]$resp.Headers["X-RateLimit-Limit"]
            }
            if ($resp.Headers["X-RateLimit-Remaining"]) {
                $script:RateLimit.remaining = [int]$resp.Headers["X-RateLimit-Remaining"]
            }
            if ($resp.Headers["X-RateLimit-Reset"]) {
                $epoch = [long]$resp.Headers["X-RateLimit-Reset"]
                $script:RateLimit.resetAt = ([DateTimeOffset]::FromUnixTimeSeconds($epoch)).UtcDateTime.ToString("o")
            }

            $bytes = $resp.RawContentStream.ToArray()
            $text = [System.Text.Encoding]::UTF8.GetString($bytes)
            if (-not $text) { return $null }
            return ($text | ConvertFrom-Json)
        } catch {
            $statusCode = $null
            if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
                $statusCode = [int]$_.Exception.Response.StatusCode
            }
            if ($statusCode -eq 401 -and $attempt -eq 0) {
                continue
            }
            throw
        }
    }
}

function Parse-DurationSeconds {
    param(
        [string]$StartIso,
        [string]$EndIso,
        [datetime]$FallbackEndUtc
    )
    if (-not $StartIso) { return $null }
    try {
        $start = [datetime]::Parse($StartIso, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        $end = if ($EndIso) {
            [datetime]::Parse($EndIso, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
        } else {
            $FallbackEndUtc
        }
        $sec = ($end - $start).TotalSeconds
        if ($sec -lt 0) { $sec = 0 }
        return [Math]::Round($sec, 1)
    } catch {
        return $null
    }
}

function Parse-VersionFromProjectYml {
    param([string]$YamlText)
    if (-not $YamlText) { return $null }
    $mkt = $null
    $bld = $null
    if ($YamlText -match 'MARKETING_VERSION:\s*"?([0-9A-Za-z.\-]+)"?') {
        $mkt = $matches[1]
    }
    if ($YamlText -match 'CURRENT_PROJECT_VERSION:\s*"?([0-9A-Za-z.\-]+)"?') {
        $bld = $matches[1]
    }
    if (-not $mkt -and -not $bld) { return $null }
    $disp = if ($mkt -and $bld) {
        "v$mkt ($bld)"
    } elseif ($mkt) {
        "v$mkt"
    } else {
        "Build $bld"
    }
    return @{
        marketing = $mkt
        build = $bld
        display = $disp
    }
}

function Resolve-CommitVersion {
    param(
        [string]$Sha,
        [string]$CommitMessage = ""
    )
    if (-not $Sha) {
        return @{ marketing = $null; build = $null; display = "-" }
    }
    if ($script:VersionCache.ContainsKey($Sha)) {
        return $script:VersionCache[$Sha]
    }

    $resolved = $null
    # 1. Fast local git lookup
    try {
        $gitOut = & git -C $RepoRoot show "${Sha}:project.yml" 2>$null
        if ($LASTEXITCODE -eq 0 -and $gitOut) {
            $yamlText = ($gitOut -join "`n")
            $resolved = Parse-VersionFromProjectYml -YamlText $yamlText
        }
    } catch {}

    # 2. Fallback to GitHub Contents API for commits not yet pulled locally
    if (-not $resolved) {
        try {
            $fileObj = Invoke-GitHubJson -PathOrUrl "/repos/$Repo/contents/project.yml?ref=$Sha" -TimeoutSec 10
            if ($fileObj -and $fileObj.content) {
                $cleanB64 = ($fileObj.content -replace '\s+', '')
                $yamlText = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($cleanB64))
                $resolved = Parse-VersionFromProjectYml -YamlText $yamlText
            }
        } catch {}
    }

    # 3. Fallback to commit message parsing
    if (-not $resolved -and $CommitMessage) {
        if ($CommitMessage -match '(?i)\bv?(\d+\.\d+\.\d+)(?:\s*\(Build\s*(\d+)\))?') {
            $mkt = $matches[1]
            $bld = if ($matches[2]) { $matches[2] } else { $null }
            $disp = if ($bld) { "v$mkt ($bld)" } else { "v$mkt" }
            $resolved = @{ marketing = $mkt; build = $bld; display = $disp }
        }
    }

    if (-not $resolved) {
        $resolved = @{ marketing = $null; build = $null; display = "-" }
    }
    $script:VersionCache[$Sha] = $resolved
    return $resolved
}

function Resolve-CommitInfo {
    param(
        [string]$Sha,
        $HeadCommitObj
    )
    $msg = $null
    $author = $null
    if ($HeadCommitObj -and $HeadCommitObj.message) {
        $msg = [string]$HeadCommitObj.message
        if ($HeadCommitObj.author -and $HeadCommitObj.author.name) {
            $author = [string]$HeadCommitObj.author.name
        }
    } elseif ($Sha) {
        if ($script:CommitCache.ContainsKey($Sha)) {
            return $script:CommitCache[$Sha]
        }
        try {
            $cObj = Invoke-GitHubJson -PathOrUrl "/repos/$Repo/commits/$Sha" -TimeoutSec 10
            if ($cObj -and $cObj.commit) {
                $msg = [string]$cObj.commit.message
                if ($cObj.commit.author -and $cObj.commit.author.name) {
                    $author = [string]$cObj.commit.author.name
                }
            }
        } catch {}
    }

    if (-not $msg) { $msg = "(no commit message)" }
    $lines = ($msg -replace "`r`n", "`n") -split "`n"
    $title = $lines[0].Trim()
    $body = if ($lines.Count -gt 1) {
        (($lines[1..($lines.Count - 1)]) -join "`n").Trim()
    } else {
        ""
    }
    $info = @{
        title = $title
        body = $body
        author = $author
        url = if ($Sha) { "https://github.com/$Repo/commit/$Sha" } else { $null }
    }
    if ($Sha) {
        $script:CommitCache[$Sha] = $info
    }
    return $info
}

function Ensure-Workflows {
    param([switch]$Force)
    $age = ([datetime]::UtcNow - $script:WorkflowsCache.fetchedAt).TotalSeconds
    if (-not $Force -and $script:WorkflowsCache.items.Count -gt 0 -and $age -lt 120) {
        return $script:WorkflowsCache
    }

    $resp = Invoke-GitHubJson -PathOrUrl "/repos/$Repo/actions/workflows"
    $list = New-Object System.Collections.ArrayList
    $defaultId = $null
    foreach ($wf in @($resp.workflows)) {
        $isDef = ($wf.path -eq $TargetWorkflowPath) -or ($wf.name -eq "Unsigned IPA")
        if ($isDef -and -not $defaultId) {
            $defaultId = [string]$wf.id
        }
        [void]$list.Add(@{
            id = [string]$wf.id
            name = [string]$wf.name
            path = [string]$wf.path
            state = [string]$wf.state
            isDefault = $isDef
        })
    }
    if (-not $defaultId -and $list.Count -gt 0) {
        $defaultId = $list[0].id
    }
    $script:WorkflowsCache.fetchedAt = [datetime]::UtcNow
    $script:WorkflowsCache.items = $list
    $script:WorkflowsCache.defaultWorkflowId = $defaultId
    return $script:WorkflowsCache
}

function Get-RunJobs {
    param(
        [long]$RunId,
        [bool]$IsCompleted,
        [switch]$Force
    )
    if (-not $Force -and $IsCompleted -and $script:JobsCache.ContainsKey($RunId)) {
        return ,$script:JobsCache[$RunId]
    }
    $resp = Invoke-GitHubJson -PathOrUrl "/repos/$Repo/actions/runs/$RunId/jobs?per_page=30"
    $jobs = @($resp.jobs)
    if ($IsCompleted) {
        $script:JobsCache[$RunId] = $jobs
    }
    return ,$jobs
}

function Get-RunArtifacts {
    param(
        [long]$RunId,
        [bool]$IsCompleted,
        [switch]$Force
    )
    if (-not $Force -and $IsCompleted -and $script:ArtifactsCache.ContainsKey($RunId)) {
        return ,$script:ArtifactsCache[$RunId]
    }
    $resp = Invoke-GitHubJson -PathOrUrl "/repos/$Repo/actions/runs/$RunId/artifacts?per_page=20"
    $arts = New-Object System.Collections.ArrayList
    foreach ($a in @($resp.artifacts)) {
        [void]$arts.Add(@{
            id = [long]$a.id
            name = [string]$a.name
            sizeInBytes = [long]$a.size_in_bytes
            expired = [bool]$a.expired
            createdAt = [string]$a.created_at
            archiveDownloadUrl = [string]$a.archive_download_url
        })
    }
    if ($IsCompleted) {
        $script:ArtifactsCache[$RunId] = $arts
    }
    return ,$arts
}

function Update-BaselineDurations {
    param($Runs)
    $samples = @{}
    $usedCount = 0
    $fetchedThisCall = 0
    foreach ($r in $Runs) {
        if ($r.status -ne "completed" -or $r.conclusion -ne "success") { continue }
        if ($r.path -and $r.path -ne $TargetWorkflowPath -and $r.name -ne "Unsigned IPA") { continue }
        if ($usedCount -ge 5) { break }
        $rid = [long]$r.id
        $isCached = $script:JobsCache.ContainsKey($rid)
        if (-not $isCached -and $fetchedThisCall -ge 1) {
            # Warm at most 1 uncached baseline run per poll so first UI paint stays fast
            continue
        }
        try {
            $jobs = Get-RunJobs -RunId $rid -IsCompleted $true
            if (-not $isCached) { $fetchedThisCall++ }
            $usedCount++
            foreach ($j in $jobs) {
                foreach ($s in @($j.steps)) {
                    $d = Parse-DurationSeconds -StartIso $s.started_at -EndIso $s.completed_at -FallbackEndUtc ([datetime]::UtcNow)
                    if ($null -ne $d) {
                        $sname = [string]$s.name
                        if (-not $samples.ContainsKey($sname)) {
                            $samples[$sname] = New-Object System.Collections.ArrayList
                        }
                        [void]$samples[$sname].Add([double]$d)
                    }
                }
            }
        } catch {}
    }

    $computed = @{}
    foreach ($k in $samples.Keys) {
        $sorted = @($samples[$k] | Sort-Object)
        $mid = [int][Math]::Floor($sorted.Count / 2)
        $median = if ($sorted.Count % 2 -eq 1) {
            [double]$sorted[$mid]
        } else {
            ([double]$sorted[$mid - 1] + [double]$sorted[$mid]) / 2.0
        }
        $computed[$k] = [Math]::Max(0.5, [Math]::Round($median, 1))
    }
    if ($computed.Count -gt 0) {
        $script:BaselineDurations = $computed
    }
    return $usedCount
}

function Get-StepExpectedDuration {
    param([string]$StepName)
    if ($script:BaselineDurations.ContainsKey($StepName)) {
        return [double]$script:BaselineDurations[$StepName]
    }
    if ($script:DefaultStepBaselines.ContainsKey($StepName)) {
        return [double]$script:DefaultStepBaselines[$StepName]
    }
    return 4.0
}

function Build-RunDetail {
    param(
        $RawRun,
        [bool]$IsTargetUnsignedWorkflow,
        [int]$BaselineRunsUsed
    )
    $nowUtc = [datetime]::UtcNow
    $runId = [long]$RawRun.id
    $status = [string]$RawRun.status
    $isCompleted = ($status -eq "completed")
    $isActive = $status -in @("queued", "in_progress", "waiting", "requested", "pending")

    $jobsRaw = @()
    $artifacts = New-Object System.Collections.ArrayList
    try {
        $jobsRaw = Get-RunJobs -RunId $runId -IsCompleted $isCompleted
    } catch {}
    try {
        $artifacts = Get-RunArtifacts -RunId $runId -IsCompleted $isCompleted
    } catch {}

    $jobsOut = New-Object System.Collections.ArrayList
    $totalSteps = 0
    $completedSteps = 0
    $earnedWeight = 0.0
    $observedStepsWeight = 0.0
    $activeStepName = $null
    $isEstimateOverrun = $false

    foreach ($j in $jobsRaw) {
        $jStart = [string]$j.started_at
        $jEnd = [string]$j.completed_at
        $jDur = Parse-DurationSeconds -StartIso $jStart -EndIso $jEnd -FallbackEndUtc $nowUtc
        $stepsOut = New-Object System.Collections.ArrayList

        foreach ($s in @($j.steps)) {
            $totalSteps++
            $sName = [string]$s.name
            $sStatus = [string]$s.status
            $sConc = if ($s.conclusion) { [string]$s.conclusion } else { $null }
            $sDur = Parse-DurationSeconds -StartIso $s.started_at -EndIso $s.completed_at -FallbackEndUtc $nowUtc
            $expected = Get-StepExpectedDuration -StepName $sName
            $observedStepsWeight += $expected
            $stepPct = 0

            if ($sStatus -eq "completed") {
                $completedSteps++
                $earnedWeight += $expected
                $stepPct = 100
            } elseif ($sStatus -eq "in_progress") {
                $activeStepName = $sName
                $elapsed = if ($null -ne $sDur) { [double]$sDur } else { 0.0 }
                $ratio = if ($expected -gt 0) { $elapsed / $expected } else { 0.5 }
                if ($ratio -gt 1.0) { $isEstimateOverrun = $true }
                $cappedRatio = [Math]::Min(0.95, [Math]::Max(0.05, $ratio))
                $earnedWeight += ($expected * $cappedRatio)
                $stepPct = [int][Math]::Round($cappedRatio * 100)
            }

            [void]$stepsOut.Add(@{
                number = [int]$s.number
                name = $sName
                status = $sStatus
                conclusion = $sConc
                startedAt = [string]$s.started_at
                completedAt = [string]$s.completed_at
                durationSeconds = $sDur
                expectedDurationSeconds = $expected
                stepProgressPercent = $stepPct
            })
        }

        [void]$jobsOut.Add(@{
            id = [long]$j.id
            name = [string]$j.name
            status = [string]$j.status
            conclusion = if ($j.conclusion) { [string]$j.conclusion } else { $null }
            runnerName = if ($j.runner_name) { [string]$j.runner_name } else { $null }
            labels = @($j.labels)
            startedAt = $jStart
            completedAt = $jEnd
            durationSeconds = $jDur
            steps = $stepsOut
        })
    }

    # Baseline total weight prevents progress bar regression before late steps appear
    $baselineTotal = 0.0
    if ($IsTargetUnsignedWorkflow) {
        $table = if ($script:BaselineDurations.Count -gt 0) { $script:BaselineDurations } else { $script:DefaultStepBaselines }
        foreach ($v in $table.Values) { $baselineTotal += [double]$v }
    }
    $totalExpectedWeight = [Math]::Max($observedStepsWeight, $baselineTotal)
    if ($totalExpectedWeight -le 0) { $totalExpectedWeight = 135.0 }

    $runStartIso = if ($RawRun.run_started_at) { [string]$RawRun.run_started_at } else { [string]$RawRun.created_at }
    $runEndIso = if ($isCompleted) { [string]$RawRun.updated_at } else { $null }
    $elapsedSec = Parse-DurationSeconds -StartIso $runStartIso -EndIso $runEndIso -FallbackEndUtc $nowUtc
    if ($null -eq $elapsedSec) { $elapsedSec = 0 }

    $pct = 0
    $remSec = $null
    $phaseLabel = $status
    if ($isCompleted) {
        $pct = 100
        $remSec = 0
        $phaseLabel = if ($RawRun.conclusion) { [string]$RawRun.conclusion } else { "completed" }
    } elseif ($status -eq "queued" -or $status -eq "waiting" -or $status -eq "requested" -or $status -eq "pending") {
        $pct = 2
        $remSec = [Math]::Round($totalExpectedWeight)
        $phaseLabel = "Waiting for runner"
    } else {
        $rawPct = ($earnedWeight / $totalExpectedWeight) * 100.0
        $pct = [int][Math]::Min(99, [Math]::Max(3, [Math]::Round($rawPct)))
        $remSec = [Math]::Max(1, [int][Math]::Round($totalExpectedWeight - $earnedWeight))
        if ($isEstimateOverrun) { $remSec = $null }
        $phaseLabel = if ($activeStepName) { $activeStepName } else { "Running" }
    }

    return @{
        jobs = @($jobsOut)
        artifacts = @($artifacts)
        progress = @{
            percent = $pct
            phaseLabel = $phaseLabel
            elapsedSeconds = $elapsedSec
            estimatedTotalSeconds = [Math]::Round($totalExpectedWeight)
            estimatedRemainingSeconds = $remSec
            completedSteps = $completedSteps
            totalSteps = $totalSteps
            baselineRunsUsed = $BaselineRunsUsed
            isEstimateOverrun = $isEstimateOverrun
        }
    }
}

function Get-IpaDirectoryStatus {
    $exists = Test-Path $IpaDir
    $metaPath = Join-Path $IpaDir ".actions-monitor-meta.json"
    $syncMeta = $null
    if ($exists -and (Test-Path $metaPath)) {
        try {
            $syncMeta = ([System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
        } catch {}
    }

    function Inspect-File {
        param([string]$FileName)
        $p = Join-Path $IpaDir $FileName
        if (Test-Path $p) {
            $fi = Get-Item $p
            return @{
                name = $FileName
                exists = $true
                sizeBytes = [long]$fi.Length
                updatedAt = $fi.LastWriteTimeUtc.ToString("o")
                path = $p
            }
        }
        return @{
            name = $FileName
            exists = $false
            sizeBytes = 0
            updatedAt = $null
            path = $p
        }
    }

    $fullInfo = Inspect-File -FileName "Recall-Full-unsigned.ipa"
    $appOnlyInfo = Inspect-File -FileName "Recall-AppOnly-unsigned.ipa"
    $logInfo = Inspect-File -FileName "archive.log"
    $logInfo.lineCount = 0
    $logInfo.archiveSucceeded = $false
    $logInfo.archiveFailed = $false
    $logInfo.errorLines = @()

    if ($logInfo.exists) {
        try {
            $txt = [System.IO.File]::ReadAllText($logInfo.path, [System.Text.Encoding]::UTF8)
            $lines = $txt -split "`r?`n"
            $logInfo.lineCount = $lines.Count
            $logInfo.archiveSucceeded = ($txt -match '\*\* ARCHIVE SUCCEEDED \*\*')
            $logInfo.archiveFailed = ($txt -match '\*\* ARCHIVE FAILED \*\*')
            $errList = New-Object System.Collections.ArrayList
            foreach ($ln in $lines) {
                if ($ln -match '(^|\s)(error:|fatal error:|\*\* ARCHIVE FAILED \*\*|\*\* ARCHIVE SUCCEEDED \*\*)') {
                    [void]$errList.Add($ln.Trim())
                    if ($errList.Count -ge 12) { break }
                }
            }
            $logInfo.errorLines = @($errList)
        } catch {}
    }

    return @{
        exists = $exists
        dir = $IpaDir
        files = @{
            fullIpa = $fullInfo
            appOnlyIpa = $appOnlyInfo
            archiveLog = $logInfo
        }
        syncMeta = $syncMeta
    }
}

function Get-PullStateSnapshot {
    $snap = @{}
    [System.Threading.Monitor]::Enter($script:PullState.SyncRoot)
    try {
        foreach ($k in $script:PullState.Keys) {
            $snap[$k] = $script:PullState[$k]
        }
    } finally {
        [System.Threading.Monitor]::Exit($script:PullState.SyncRoot)
    }
    return $snap
}

function Start-ArtifactPullAsync {
    param(
        [long]$RunId,
        [int]$RunNumber,
        [string]$HeadSha,
        [string]$VersionDisplay
    )

    if ($script:PullState.status -eq "running") {
        return (Get-PullStateSnapshot)
    }

    if ($script:ActivePullPowerShell) {
        try {
            if ($script:ActivePullPowerShell.Runspace) {
                $script:ActivePullPowerShell.Runspace.Dispose()
            }
            $script:ActivePullPowerShell.Dispose()
        } catch {}
        $script:ActivePullPowerShell = $null
    }

    $tok = Get-GitHubToken
    $script:PullState.status = "running"
    $script:PullState.runId = $RunId
    $script:PullState.runNumber = $RunNumber
    $script:PullState.stepIndex = 0
    $script:PullState.totalSteps = 4
    $script:PullState.message = "Querying artifacts for Run #$RunNumber..."
    $script:PullState.updatedAt = (Get-Date).ToUniversalTime().ToString("o")
    $script:PullState.result = $null
    $script:PullState.error = $null

    $ps = [powershell]::Create()
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps.Runspace = $rs

    [void]$ps.AddScript({
        param($RunId, $RunNumber, $HeadSha, $VersionDisplay, $Repo, $IpaDir, $StagingRoot, $Token, $PullState, $SharedApp)
        $ErrorActionPreference = "Stop"
        $ProgressPreference = "SilentlyContinue"
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 3072 -bor 12288
        } catch {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem

        function Download-ArtifactZipFast {
            param(
                [string]$ArtifactUrl,
                [string]$OutZipPath,
                [string]$AuthToken,
                [string]$DisplayFileName,
                [int]$StepIdx,
                $StateBag
            )
            $req1 = [System.Net.HttpWebRequest]::Create($ArtifactUrl)
            $req1.Method = "GET"
            $req1.AllowAutoRedirect = $false
            $req1.Timeout = 30000
            $req1.UserAgent = "RecallGlass-Actions-Monitor"
            $req1.Accept = "application/vnd.github+json"
            $req1.Headers.Add("Authorization", "Bearer $AuthToken")
            $req1.Headers.Add("X-GitHub-Api-Version", "2022-11-28")

            $resp1 = $req1.GetResponse()
            $code = [int]$resp1.StatusCode
            $downloadUrl = $ArtifactUrl
            $needAuth = $true
            if ($code -ge 300 -and $code -lt 400 -and $resp1.Headers["Location"]) {
                $downloadUrl = $resp1.Headers["Location"]
                $needAuth = $false
                $resp1.Close()
            } else {
                $resp1.Close()
            }

            $req2 = [System.Net.HttpWebRequest]::Create($downloadUrl)
            $req2.Method = "GET"
            $req2.Timeout = 180000
            $req2.ReadWriteTimeout = 180000
            $req2.UserAgent = "RecallGlass-Actions-Monitor"
            if ($needAuth) {
                $req2.Headers.Add("Authorization", "Bearer $AuthToken")
            }

            $resp2 = $req2.GetResponse()
            try {
                $totalBytes = $resp2.ContentLength
                $inStream = $resp2.GetResponseStream()
                $outStream = [System.IO.File]::Create($OutZipPath)
                try {
                    $buf = New-Object byte[] 65536
                    [long]$readTotal = 0
                    $lastTick = [datetime]::UtcNow
                    while (($n = $inStream.Read($buf, 0, $buf.Length)) -gt 0) {
                        $outStream.Write($buf, 0, $n)
                        $readTotal += $n
                        $now = [datetime]::UtcNow
                        if (($now - $lastTick).TotalMilliseconds -ge 250) {
                            $lastTick = $now
                            $mbRead = [Math]::Round($readTotal / 1MB, 1)
                            if ($totalBytes -gt 0) {
                                $mbTot = [Math]::Round($totalBytes / 1MB, 1)
                                $StateBag.message = "Downloading $DisplayFileName ($StepIdx/3 · $mbRead / $mbTot MB)..."
                            } else {
                                $StateBag.message = "Downloading $DisplayFileName ($StepIdx/3 · $mbRead MB)..."
                            }
                            $StateBag.updatedAt = $now.ToString("o")
                        }
                    }
                } finally {
                    $outStream.Dispose()
                    $inStream.Dispose()
                }
            } finally {
                $resp2.Close()
            }
        }

        $stageDir = Join-Path $StagingRoot ("pull-" + $RunId + "-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        try {
            New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
            if (-not (Test-Path $IpaDir)) {
                New-Item -ItemType Directory -Path $IpaDir -Force | Out-Null
            }

            $headers = @{
                Authorization = "Bearer $Token"
                Accept = "application/vnd.github+json"
                "User-Agent" = "RecallGlass-Actions-Monitor"
                "X-GitHub-Api-Version" = "2022-11-28"
            }

            $resp = Invoke-WebRequest -Uri "https://api.github.com/repos/$Repo/actions/runs/$RunId/artifacts?per_page=20" -Headers $headers -UseBasicParsing -TimeoutSec 20
            $jsonText = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
            $artsObj = $jsonText | ConvertFrom-Json
            $artifacts = @($artsObj.artifacts)

            $targets = @(
                @{ artifactName = "Recall-Full-unsigned-ipa"; expectedFile = "Recall-Full-unsigned.ipa"; required = $true },
                @{ artifactName = "Recall-AppOnly-unsigned-ipa"; expectedFile = "Recall-AppOnly-unsigned.ipa"; required = $true },
                @{ artifactName = "archive-log"; expectedFile = "archive.log"; required = $true }
            )

            $pulledFiles = New-Object System.Collections.ArrayList
            $missingArtifacts = New-Object System.Collections.ArrayList
            $idx = 0

            foreach ($t in $targets) {
                $idx++
                $PullState.stepIndex = $idx
                $PullState.updatedAt = (Get-Date).ToUniversalTime().ToString("o")

                $match = $artifacts | Where-Object { $_.name -eq $t.artifactName } | Select-Object -First 1
                if (-not $match -or $match.expired) {
                    [void]$missingArtifacts.Add($t.artifactName)
                    continue
                }

                $PullState.message = "Downloading $($t.expectedFile) ($idx/3)..."
                $zipPath = Join-Path $stageDir ($t.artifactName + ".zip")
                $extractDir = Join-Path $stageDir ("extract-" + $t.artifactName)
                Download-ArtifactZipFast -ArtifactUrl $match.archive_download_url -OutZipPath $zipPath -AuthToken $Token -DisplayFileName $t.expectedFile -StepIdx $idx -StateBag $PullState

                [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $extractDir)
                $foundFile = Get-ChildItem -Path $extractDir -Recurse -File | Where-Object { $_.Name -eq $t.expectedFile } | Select-Object -First 1
                if (-not $foundFile) {
                    $foundFile = Get-ChildItem -Path $extractDir -Recurse -File | Select-Object -First 1
                }
                if (-not $foundFile) {
                    [void]$missingArtifacts.Add($t.expectedFile)
                    continue
                }

                $destPath = Join-Path $IpaDir $t.expectedFile
                Copy-Item -Path $foundFile.FullName -Destination $destPath -Force
                $fi = Get-Item $destPath
                [void]$pulledFiles.Add(@{
                    name = $t.expectedFile
                    sizeBytes = [long]$fi.Length
                    path = $destPath
                })
            }

            $PullState.stepIndex = 4
            $PullState.message = "Verifying archive.log..."
            $PullState.updatedAt = (Get-Date).ToUniversalTime().ToString("o")

            $logPath = Join-Path $IpaDir "archive.log"
            $archiveSucceeded = $false
            $archiveFailed = $false
            $lineCount = 0
            $summaryLine = ""

            if (Test-Path $logPath) {
                $txt = [System.IO.File]::ReadAllText($logPath, [System.Text.Encoding]::UTF8)
                $lines = $txt -split "`r?`n"
                $lineCount = $lines.Count
                $archiveSucceeded = ($txt -match '\*\* ARCHIVE SUCCEEDED \*\*')
                $archiveFailed = ($txt -match '\*\* ARCHIVE FAILED \*\*')
                if ($archiveSucceeded) {
                    $summaryLine = "** ARCHIVE SUCCEEDED **"
                } elseif ($archiveFailed) {
                    $summaryLine = "** ARCHIVE FAILED **"
                } else {
                    $summaryLine = "Marker not found in archive.log"
                }
            }

            $shortSha = if ($HeadSha -and $HeadSha.Length -ge 7) { $HeadSha.Substring(0, 7) } else { $HeadSha }
            $meta = @{
                runId = $RunId
                runNumber = $RunNumber
                headSha = $HeadSha
                shortSha = $shortSha
                version = $VersionDisplay
                pulledAt = (Get-Date).ToUniversalTime().ToString("o")
                archiveSucceeded = $archiveSucceeded
                missingArtifacts = @($missingArtifacts)
            }
            $metaJson = $meta | ConvertTo-Json -Depth 5
            [System.IO.File]::WriteAllText((Join-Path $IpaDir ".actions-monitor-meta.json"), $metaJson, [System.Text.Encoding]::UTF8)

            $PullState.result = @{
                runId = $RunId
                runNumber = $RunNumber
                pulledFiles = @($pulledFiles)
                missingArtifacts = @($missingArtifacts)
                archiveSucceeded = $archiveSucceeded
                archiveFailed = $archiveFailed
                lineCount = $lineCount
                summaryLine = $summaryLine
                ipaDir = $IpaDir
            }

            if ($missingArtifacts.Count -eq 0 -and $archiveSucceeded) {
                $PullState.status = "success"
                $PullState.message = "Pulled 3 artifacts & verified ** ARCHIVE SUCCEEDED **"
                $SharedApp.Notifications.Enqueue(@{
                    title = "RecallGlass IPA Ready (Run #$RunNumber)"
                    body = "Verified ** ARCHIVE SUCCEEDED ** -> _ipa\"
                    icon = "Info"
                })
            } elseif ($pulledFiles.Count -gt 0) {
                $PullState.status = "warning"
                $PullState.message = "Completed with warnings: $summaryLine"
                $SharedApp.Notifications.Enqueue(@{
                    title = "RecallGlass Pull Warning (Run #$RunNumber)"
                    body = "$summaryLine"
                    icon = "Warning"
                })
            } else {
                $PullState.status = "error"
                $PullState.message = "No matching artifacts available for Run #$RunId"
                $PullState.error = "No matching artifacts available"
            }
        } catch {
            $PullState.status = "error"
            $PullState.error = $_.Exception.Message
            $PullState.message = "Pull failed: $($_.Exception.Message)"
        } finally {
            $PullState.updatedAt = (Get-Date).ToUniversalTime().ToString("o")
            if (Test-Path $stageDir) {
                Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }).AddArgument($RunId).AddArgument($RunNumber).AddArgument($HeadSha).AddArgument($VersionDisplay).AddArgument($Repo).AddArgument($IpaDir).AddArgument($StagingRoot).AddArgument($tok).AddArgument($script:PullState).AddArgument($script:SharedApp)

    $script:ActivePullPowerShell = $ps
    [void]$ps.BeginInvoke()
    return (Get-PullStateSnapshot)
}

function Get-DashboardState {
    param(
        [string]$WorkflowIdParam = "",
        [string]$SelectedRunIdParam = "",
        [switch]$Force
    )

    $wfInfo = Ensure-Workflows -Force:$Force
    $activeWfId = if ($WorkflowIdParam) { $WorkflowIdParam } else { $wfInfo.defaultWorkflowId }
    if (-not $activeWfId) { $activeWfId = "all" }

    $runsUri = if ($activeWfId -eq "all") {
        "/repos/$Repo/actions/runs?per_page=15"
    } else {
        "/repos/$Repo/actions/workflows/$activeWfId/runs?per_page=15"
    }

    $runsResp = Invoke-GitHubJson -PathOrUrl $runsUri
    $rawRuns = @($runsResp.workflow_runs)

    # Update step baseline medians from completed successful Unsigned IPA runs
    $baselineCount = Update-BaselineDurations -Runs $rawRuns

    $ipaStatus = Get-IpaDirectoryStatus
    $syncedRunId = if ($ipaStatus.syncMeta -and $ipaStatus.syncMeta.runId) { [long]$ipaStatus.syncMeta.runId } else { 0 }

    $nowUtc = [datetime]::UtcNow
    $runsOut = New-Object System.Collections.ArrayList
    $defaultSelectedRaw = $null
    $explicitSelectedRaw = $null
    $latestSuccessUnsigned = $null

    foreach ($r in $rawRuns) {
        $rId = [long]$r.id
        $sha = [string]$r.head_sha
        $shortSha = if ($sha.Length -ge 7) { $sha.Substring(0, 7) } else { $sha }
        $cInfo = Resolve-CommitInfo -Sha $sha -HeadCommitObj $r.head_commit
        $verInfo = Resolve-CommitVersion -Sha $sha -CommitMessage $cInfo.title

        $status = [string]$r.status
        $conc = if ($r.conclusion) { [string]$r.conclusion } else { $null }
        $isActive = $status -in @("queued", "in_progress", "waiting", "requested", "pending")
        $isCompleted = ($status -eq "completed")

        $startIso = if ($r.run_started_at) { [string]$r.run_started_at } else { [string]$r.created_at }
        $endIso = if ($isCompleted) { [string]$r.updated_at } else { $null }
        $durSec = Parse-DurationSeconds -StartIso $startIso -EndIso $endIso -FallbackEndUtc $nowUtc

        if ($SelectedRunIdParam -and ([string]$rId -eq $SelectedRunIdParam)) {
            $explicitSelectedRaw = $r
        }
        if (-not $defaultSelectedRaw -and $isActive) {
            $defaultSelectedRaw = $r
        }
        if (-not $latestSuccessUnsigned -and $isCompleted -and $conc -eq "success" -and ($r.path -eq $TargetWorkflowPath -or $r.name -eq "Unsigned IPA")) {
            $latestSuccessUnsigned = $r
        }

        [void]$runsOut.Add(@{
            id = $rId
            runNumber = [int]$r.run_number
            name = [string]$r.name
            workflowId = [string]$r.workflow_id
            path = [string]$r.path
            status = $status
            conclusion = $conc
            event = [string]$r.event
            headBranch = [string]$r.head_branch
            headSha = $sha
            shortSha = $shortSha
            commitTitle = $cInfo.title
            commitBody = $cInfo.body
            commitAuthor = $cInfo.author
            commitUrl = $cInfo.url
            version = $verInfo.display
            versionMarketing = $verInfo.marketing
            versionBuild = $verInfo.build
            createdAt = [string]$r.created_at
            runStartedAt = $startIso
            updatedAt = [string]$r.updated_at
            durationSeconds = $durSec
            htmlUrl = [string]$r.html_url
            isActive = $isActive
            isSyncedToIpa = ($syncedRunId -eq $rId)
        })
    }

    $chosenRaw = if ($explicitSelectedRaw) {
        $explicitSelectedRaw
    } elseif ($defaultSelectedRaw) {
        $defaultSelectedRaw
    } elseif ($rawRuns.Count -gt 0) {
        $rawRuns[0]
    } else {
        $null
    }

    $selectedRunObj = $null
    if ($chosenRaw) {
        $chosenId = [long]$chosenRaw.id
        $summaryMatch = $runsOut | Where-Object { $_.id -eq $chosenId } | Select-Object -First 1
        $isUnsigned = ($chosenRaw.path -eq $TargetWorkflowPath) -or ($chosenRaw.name -eq "Unsigned IPA")
        $detail = Build-RunDetail -RawRun $chosenRaw -IsTargetUnsignedWorkflow $isUnsigned -BaselineRunsUsed $baselineCount
        $selectedRunObj = @{}
        foreach ($k in $summaryMatch.Keys) { $selectedRunObj[$k] = $summaryMatch[$k] }
        $selectedRunObj["jobs"] = $detail.jobs
        $selectedRunObj["artifacts"] = $detail.artifacts
        $selectedRunObj["progress"] = $detail.progress
    }

    $hasNewerRemoteSuccess = $false
    if ($latestSuccessUnsigned) {
        if (-not $ipaStatus.files.fullIpa.exists -or -not $ipaStatus.files.appOnlyIpa.exists -or -not $ipaStatus.files.archiveLog.exists -or ($syncedRunId -ne [long]$latestSuccessUnsigned.id)) {
            $hasNewerRemoteSuccess = $true
        }
    }
    $ipaStatus.hasNewerRemoteSuccess = $hasNewerRemoteSuccess
    if ($latestSuccessUnsigned) {
        $ipaStatus.latestSuccessRunId = [long]$latestSuccessUnsigned.id
        $ipaStatus.latestSuccessRunNumber = [int]$latestSuccessUnsigned.run_number
    }

    return @{
        serverTime = $nowUtc.ToString("o")
        repo = $Repo
        repoRoot = $RepoRoot
        ipaDir = $IpaDir
        targetWorkflowPath = $TargetWorkflowPath
        workflows = @($wfInfo.items)
        activeWorkflowId = $activeWfId
        defaultWorkflowId = $wfInfo.defaultWorkflowId
        rateLimit = $script:RateLimit
        runs = @($runsOut)
        selectedRun = $selectedRunObj
        ipaStatus = $ipaStatus
        pullState = (Get-PullStateSnapshot)
        error = $null
    }
}

function Find-EdgeOrChrome {
    $candidates = @(
        "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        "C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        (Join-Path $env:LOCALAPPDATA "Microsoft\Edge\Application\msedge.exe")
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path $p)) {
            return @{ exe = $p; kind = "edge" }
        }
    }
    try {
        $reg = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe" -ErrorAction SilentlyContinue
        if ($reg -and $reg.'(default)' -and (Test-Path $reg.'(default)')) {
            return @{ exe = $reg.'(default)'; kind = "edge" }
        }
    } catch {}
    $chrome = "C:\Program Files\Google\Chrome\Application\chrome.exe"
    if (Test-Path $chrome) {
        return @{ exe = $chrome; kind = "chrome" }
    }
    return $null
}

function Open-MonitorWindow {
    param([string]$Url)
    $browser = Find-EdgeOrChrome
    if ($browser) {
        Start-Process -FilePath $browser.exe -ArgumentList "--app=$Url", "--window-size=840,515" | Out-Null
    } else {
        Start-Process $Url | Out-Null
    }
}

function Start-TrayRunspace {
    param($SharedApp)
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = "STA"
    $rs.ThreadOptions = "ReuseThread"
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($SharedApp)
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing

        function U {
            param([string]$s)
            return [System.Text.RegularExpressions.Regex]::Unescape($s)
        }

        function Find-BrowserExe {
            $c = @(
                "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
                "C:\Program Files\Microsoft\Edge\Application\msedge.exe"
            )
            foreach ($p in $c) { if (Test-Path $p) { return $p } }
            return $null
        }

        # Programmatic 32x32 dark-glass + RecallGlass orange accent icon
        $bmp = New-Object System.Drawing.Bitmap 32, 32
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.Clear([System.Drawing.Color]::Transparent)
        $bgBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 16, 22, 36))
        $g.FillEllipse($bgBrush, 1, 1, 30, 30)
        $ringPen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 255, 107, 53)), 3.0
        $g.DrawArc($ringPen, 5, 5, 22, 22, -60, 290)
        $dotBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 56, 189, 248))
        $g.FillEllipse($dotBrush, 12, 12, 8, 8)
        $g.Dispose()
        $hIcon = $bmp.GetHicon()
        $sysIcon = [System.Drawing.Icon]::FromHandle($hIcon)

        $tray = New-Object System.Windows.Forms.NotifyIcon
        $tray.Icon = $sysIcon
        $tray.Text = "RecallGlass Actions Monitor"
        $tray.Visible = $true

        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        $miOpen = $menu.Items.Add((U "\u6253\u5f00\u72b6\u6001\u9762\u677f"))
        $miIpa = $menu.Items.Add((U "\u6253\u5f00 _ipa \u76ee\u5f55"))
        [void]$menu.Items.Add("-")
        $miExit = $menu.Items.Add((U "\u9000\u51fa\u76d1\u63a7\u670d\u52a1"))
        $tray.ContextMenuStrip = $menu

        $openAction = {
            $u = $SharedApp.Url
            if ($u) {
                $edge = Find-BrowserExe
                if ($edge) {
                    Start-Process -FilePath $edge -ArgumentList "--app=$u", "--window-size=840,515" | Out-Null
                } else {
                    Start-Process $u | Out-Null
                }
            }
        }
        $miOpen.add_Click($openAction)
        $tray.add_DoubleClick($openAction)
        $miIpa.add_Click({
            if (Test-Path $SharedApp.IpaDir) {
                Start-Process explorer.exe -ArgumentList $SharedApp.IpaDir | Out-Null
            }
        })
        $miExit.add_Click({
            $SharedApp.ShutdownRequested = $true
        })

        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = 300
        $timer.add_Tick({
            while ($SharedApp.Notifications.Count -gt 0) {
                try {
                    $n = $SharedApp.Notifications.Dequeue()
                    $tipIcon = switch ($n.icon) {
                        "Error" { [System.Windows.Forms.ToolTipIcon]::Error }
                        "Warning" { [System.Windows.Forms.ToolTipIcon]::Warning }
                        default { [System.Windows.Forms.ToolTipIcon]::Info }
                    }
                    $tray.ShowBalloonTip(5000, [string]$n.title, [string]$n.body, $tipIcon)
                } catch { break }
            }
            if ($SharedApp.ShutdownRequested) {
                $timer.Stop()
                $tray.Visible = $false
                $tray.Dispose()
                [System.Windows.Forms.Application]::ExitThread()
            }
        })
        $timer.Start()
        [System.Windows.Forms.Application]::Run()
    }).AddArgument($SharedApp)

    [void]$ps.BeginInvoke()
    return $ps
}

function Send-ResponseBytes {
    param(
        $Response,
        [int]$StatusCode,
        [string]$ContentType,
        [byte[]]$Bytes
    )
    $Response.StatusCode = $StatusCode
    $Response.ContentType = $ContentType
    $Response.Headers["Cache-Control"] = "no-store, no-cache, must-revalidate"
    $Response.ContentLength64 = $Bytes.Length
    $Response.OutputStream.Write($Bytes, 0, $Bytes.Length)
    $Response.OutputStream.Close()
}

function Send-JsonResponse {
    param(
        $Response,
        $Data,
        [int]$StatusCode = 200
    )
    $json = $Data | ConvertTo-Json -Depth 12
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-ResponseBytes -Response $Response -StatusCode $StatusCode -ContentType "application/json; charset=utf-8" -Bytes $bytes
}

function Read-RequestBodyJson {
    param($Request)
    if (-not $Request.HasEntityBody) { return @{} }
    $sr = New-Object System.IO.StreamReader($Request.InputStream, [System.Text.Encoding]::UTF8)
    $raw = $sr.ReadToEnd()
    $sr.Dispose()
    if (-not $raw) { return @{} }
    return ($raw | ConvertFrom-Json)
}

# Start HttpListener with automatic port fallback if busy
$listener = $null
$boundPort = $Port
for ($p = $Port; $p -le ($Port + 10); $p++) {
    $cand = New-Object System.Net.HttpListener
    $cand.Prefixes.Add("http://127.0.0.1:$p/")
    try {
        $cand.Start()
        $listener = $cand
        $boundPort = $p
        break
    } catch {
        $cand.Close()
    }
}
if (-not $listener) {
    throw "Failed to bind HttpListener on ports $Port..$($Port + 10)"
}

$baseUrl = "http://127.0.0.1:$boundPort/"
$script:SharedApp.Url = $baseUrl

# Persist runtime metadata outside repo
$runtimeObj = @{
    app = "recallglass-actions-monitor"
    port = $boundPort
    url = $baseUrl
    pid = $PID
    repo = $Repo
    startedAt = (Get-Date).ToUniversalTime().ToString("o")
}
[System.IO.File]::WriteAllText($RuntimeInfoPath, ($runtimeObj | ConvertTo-Json -Depth 4), [System.Text.Encoding]::UTF8)

$trayHandle = $null
if (-not $NoTray) {
    $trayHandle = Start-TrayRunspace -SharedApp $script:SharedApp
}

if ($OpenBrowser) {
    Open-MonitorWindow -Url $baseUrl
}

Write-Host "RecallGlass Actions Monitor listening on $baseUrl (Repo: $Repo)" -ForegroundColor Cyan

try {
    while ($listener.IsListening -and -not $script:SharedApp.ShutdownRequested) {
        $ctxTask = $listener.GetContextAsync()
        while (-not $ctxTask.AsyncWaitHandle.WaitOne(250)) {
            if ($script:SharedApp.ShutdownRequested) { break }
        }
        if ($script:SharedApp.ShutdownRequested) { break }
        if (-not $ctxTask.IsCompleted) { continue }

        $ctx = $ctxTask.GetAwaiter().GetResult()
        $req = $ctx.Request
        $res = $ctx.Response

        try {
            $path = $req.Url.AbsolutePath
            $method = $req.HttpMethod.ToUpperInvariant()

            if ($method -eq "GET" -and ($path -eq "/" -or $path -eq "/index.html")) {
                $htmlPath = Join-Path $UiRoot "index.html"
                $bytes = [System.IO.File]::ReadAllBytes($htmlPath)
                Send-ResponseBytes -Response $res -StatusCode 200 -ContentType "text/html; charset=utf-8" -Bytes $bytes
            }
            elseif ($method -eq "GET" -and $path -eq "/styles.css") {
                $cssPath = Join-Path $UiRoot "styles.css"
                $bytes = [System.IO.File]::ReadAllBytes($cssPath)
                Send-ResponseBytes -Response $res -StatusCode 200 -ContentType "text/css; charset=utf-8" -Bytes $bytes
            }
            elseif ($method -eq "GET" -and $path -eq "/app.js") {
                $jsPath = Join-Path $UiRoot "app.js"
                $bytes = [System.IO.File]::ReadAllBytes($jsPath)
                Send-ResponseBytes -Response $res -StatusCode 200 -ContentType "application/javascript; charset=utf-8" -Bytes $bytes
            }
            elseif ($method -eq "GET" -and $path -eq "/favicon.svg") {
                $svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#FF6B35"/><stop offset="100%" stop-color="#38BDF8"/></linearGradient></defs><rect width="64" height="64" rx="16" fill="#0B101B"/><circle cx="32" cy="32" r="20" fill="none" stroke="url(#g)" stroke-width="5"/><circle cx="32" cy="32" r="7" fill="#38BDF8"/></svg>'
                Send-ResponseBytes -Response $res -StatusCode 200 -ContentType "image/svg+xml; charset=utf-8" -Bytes ([System.Text.Encoding]::UTF8.GetBytes($svg))
            }
            elseif ($method -eq "GET" -and $path -eq "/api/health") {
                Send-JsonResponse -Response $res -Data @{
                    ok = $true
                    app = "recallglass-actions-monitor"
                    repo = $Repo
                    port = $boundPort
                    pid = $PID
                    startedAt = $runtimeObj.startedAt
                }
            }
            elseif ($method -eq "GET" -and $path -eq "/api/state") {
                $qs = [System.Web.HttpUtility]::ParseQueryString($req.Url.Query)
                $wfId = $qs["workflowId"]
                $selRunId = $qs["selectedRunId"]
                $forceFlag = ($qs["force"] -eq "1")
                try {
                    $state = Get-DashboardState -WorkflowIdParam $wfId -SelectedRunIdParam $selRunId -Force:$forceFlag
                    Send-JsonResponse -Response $res -Data $state
                } catch {
                    Send-JsonResponse -Response $res -StatusCode 500 -Data @{
                        error = $_.Exception.Message
                        ipaStatus = (Get-IpaDirectoryStatus)
                        pullState = (Get-PullStateSnapshot)
                    }
                }
            }
            elseif ($method -eq "POST" -and $path -match '^/api/runs/(\d+)/pull$') {
                $runId = [long]$matches[1]
                $body = Read-RequestBodyJson -Request $req
                $runNum = if ($body.runNumber) { [int]$body.runNumber } else { 0 }
                $headSha = if ($body.headSha) { [string]$body.headSha } else { "" }
                $verDisp = if ($body.version) { [string]$body.version } else { "-" }
                $pState = Start-ArtifactPullAsync -RunId $runId -RunNumber $runNum -HeadSha $headSha -VersionDisplay $verDisp
                Send-JsonResponse -Response $res -Data @{
                    started = $true
                    pullState = $pState
                }
            }
            elseif ($method -eq "GET" -and $path -eq "/api/pull-status") {
                Send-JsonResponse -Response $res -Data @{
                    pullState = (Get-PullStateSnapshot)
                    ipaStatus = (Get-IpaDirectoryStatus)
                }
            }
            elseif ($method -eq "GET" -and $path -eq "/api/ipa-log") {
                $qs = [System.Web.HttpUtility]::ParseQueryString($req.Url.Query)
                $tailCount = 300
                if ($qs["tail"] -and ($qs["tail"] -as [int])) {
                    $tailCount = [Math]::Min(2000, [Math]::Max(20, [int]$qs["tail"]))
                }
                $logPath = Join-Path $IpaDir "archive.log"
                if (-not (Test-Path $logPath)) {
                    Send-JsonResponse -Response $res -StatusCode 404 -Data @{ error = "archive.log does not exist in _ipa/" }
                } else {
                    $txt = [System.IO.File]::ReadAllText($logPath, [System.Text.Encoding]::UTF8)
                    $allLines = $txt -split "`r?`n"
                    $total = $allLines.Count
                    $startIdx = [Math]::Max(0, $total - $tailCount)
                    $tailLines = if ($total -gt 0) { $allLines[$startIdx..($total - 1)] } else { @() }
                    $succeeded = ($txt -match '\*\* ARCHIVE SUCCEEDED \*\*')
                    $failed = ($txt -match '\*\* ARCHIVE FAILED \*\*')
                    Send-JsonResponse -Response $res -Data @{
                        exists = $true
                        path = $logPath
                        totalLines = $total
                        showingFromLine = $startIdx + 1
                        archiveSucceeded = $succeeded
                        archiveFailed = $failed
                        content = ($tailLines -join "`n")
                    }
                }
            }
            elseif ($method -eq "POST" -and $path -eq "/api/open-ipa-dir") {
                if (-not (Test-Path $IpaDir)) {
                    New-Item -ItemType Directory -Path $IpaDir -Force | Out-Null
                }
                Start-Process explorer.exe -ArgumentList $IpaDir | Out-Null
                Send-JsonResponse -Response $res -Data @{ ok = $true; path = $IpaDir }
            }
            elseif ($method -eq "POST" -and $path -eq "/api/open-url") {
                $body = Read-RequestBodyJson -Request $req
                $targetUrl = [string]$body.url
                $escapedRepo = [regex]::Escape($Repo)
                if ($targetUrl -match "^https://github\.com/$escapedRepo(/|$)") {
                    Start-Process $targetUrl | Out-Null
                    Send-JsonResponse -Response $res -Data @{ ok = $true }
                } else {
                    Send-JsonResponse -Response $res -StatusCode 400 -Data @{ error = "URL rejected by repository whitelist" }
                }
            }
            elseif ($method -eq "POST" -and $path -eq "/api/notify") {
                $body = Read-RequestBodyJson -Request $req
                $title = if ($body.title) { [string]$body.title } else { "RecallGlass Actions Monitor" }
                $msg = if ($body.body) { [string]$body.body } else { "" }
                $icon = if ($body.icon) { [string]$body.icon } else { "Info" }
                $script:SharedApp.Notifications.Enqueue(@{
                    title = $title
                    body = $msg
                    icon = $icon
                })
                Send-JsonResponse -Response $res -Data @{ ok = $true }
            }
            elseif ($method -eq "POST" -and $path -eq "/api/shutdown") {
                Send-JsonResponse -Response $res -Data @{ ok = $true; shuttingDown = $true }
                $script:SharedApp.ShutdownRequested = $true
            }
            else {
                Send-JsonResponse -Response $res -StatusCode 404 -Data @{ error = "Not Found: $path" }
            }
        } catch {
            try {
                Send-JsonResponse -Response $res -StatusCode 500 -Data @{ error = $_.Exception.Message }
            } catch {}
        }
    }
} finally {
    $script:SharedApp.ShutdownRequested = $true
    if ($listener) {
        try { $listener.Stop() } catch {}
        try { $listener.Close() } catch {}
    }
    if (Test-Path $RuntimeInfoPath) {
        Remove-Item $RuntimeInfoPath -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 350
}
