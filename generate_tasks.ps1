# Generates OpenCode task files (translation chunks + joiner) from a config file.
# Usage: .\generate_tasks.ps1 -ConfigFile sample.conf

param(
    [Parameter(Mandatory=$true)]
    [string]$ConfigFile
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$config = @{ cue_size = "100" }
Get-Content $ConfigFile | ForEach-Object {
    if ($_ -match '^\s*([^=]+)=(.*)$') {
        $config[$matches[1].Trim()] = $matches[2].Trim()
    }
}

foreach ($key in @('folder', 'subtitle', 'target')) {
    if (-not $config.ContainsKey($key)) {
        Write-Error "Missing '$key' in config"
        exit 1
    }
}

$folder   = $config['folder']
$subtitle = $config['subtitle']
$target   = $config['target']
$cueSize  = [int]$config['cue_size']

$sourcePath = Join-Path $folder "subtitle/$subtitle"
if (-not (Test-Path $sourcePath)) {
    Write-Error "Source file not found: $sourcePath"
    exit 1
}

$taskTemplatePath   = Join-Path $ScriptDir "templates/task_template.md"
$joinerTemplatePath = Join-Path $ScriptDir "joiner_task_template.md"
if (-not (Test-Path $taskTemplatePath))   { Write-Error "Missing template: $taskTemplatePath"; exit 1 }
if (-not (Test-Path $joinerTemplatePath)) { Write-Error "Missing template: $joinerTemplatePath"; exit 1 }

$taskTemplate   = Get-Content $taskTemplatePath -Raw
$joinerTemplate = Get-Content $joinerTemplatePath -Raw

$totalCues = (Select-String -Path $sourcePath -Pattern '-->' -AllMatches).Matches.Count
Write-Host "Found $totalCues cues in $sourcePath"

New-Item -ItemType Directory -Force -Path (Join-Path $folder "tasks") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $folder "outputs") | Out-Null

$taskNum = 1
$lower = 1
$sourceList = @()

while ($lower -le $totalCues) {
    $upper = [Math]::Min($lower + $cueSize - 1, $totalCues)
    $padded = "{0:D2}" -f $taskNum
    $chunkOutput = "chunk_${padded}_pt_br.srt"
    $taskDir = Join-Path $folder "tasks/task$taskNum"
    New-Item -ItemType Directory -Force -Path $taskDir | Out-Null

    $content = $taskTemplate `
        -replace '\$\{task_number\}',  $taskNum `
        -replace '\$\{lower_bound\}',  $lower `
        -replace '\$\{upper_bound\}',  $upper `
        -replace '\$\{folder\}',       $folder `
        -replace '\$\{subtitle\}',     $subtitle `
        -replace '\$\{chunk_output\}', $chunkOutput

    Set-Content -Path (Join-Path $taskDir "task$padded.md") -Value $content -NoNewline
    Write-Host "Created $taskDir/task$padded.md (cues $lower-$upper)"

    $sourceList += "- ``$folder/outputs/$chunkOutput``"

    $taskNum++
    $lower = $upper + 1
}

$joinerTaskNum = $taskNum
$joinerDir = Join-Path $folder "tasks/task-joiner"
New-Item -ItemType Directory -Force -Path $joinerDir | Out-Null

$joinerContent = $joinerTemplate `
    -replace '\$\{task_number\}', $joinerTaskNum `
    -replace '\$\{folder\}',      $folder `
    -replace '\$\{target\}',      $target `
    -replace '\$\{source_list\}', ($sourceList -join "`n")

Set-Content -Path (Join-Path $joinerDir "task-joiner.md") -Value $joinerContent -NoNewline

Write-Host ""
Write-Host "Done. Created $($taskNum - 1) translation task(s) + 1 joiner task in $folder/tasks/"
Write-Host ""
Write-Host "Run each in OpenCode, in order:"
for ($i = 1; $i -le ($taskNum - 1); $i++) {
    $padded = "{0:D2}" -f $i
    Write-Host "  Could you run the task $folder/tasks/task$i/task$padded.md?"
}
Write-Host "  Could you run the task $joinerDir/task-joiner.md?"
