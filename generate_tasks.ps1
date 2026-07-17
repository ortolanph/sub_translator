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
$joinerTemplatePath = Join-Path $ScriptDir "templates/joiner_task_template.md"
if (-not (Test-Path $taskTemplatePath))   { Write-Error "Missing template: $taskTemplatePath"; exit 1 }
if (-not (Test-Path $joinerTemplatePath)) { Write-Error "Missing template: $joinerTemplatePath"; exit 1 }

$taskTemplate   = Get-Content $taskTemplatePath -Raw
$joinerTemplate = Get-Content $joinerTemplatePath -Raw

# --- Locate every cue by its actual line position in the file --------------
# Never assume index numbers are sequential/gap-free. Find every "-->" line,
# treat the line right before it as that cue's index line, and compute chunk
# boundaries as LINE ranges. Correct even with skipped/reused index numbers.

$allLines = Get-Content $sourcePath
$totalLines = $allLines.Count

$timingLineNumbers = @()
for ($i = 0; $i -lt $allLines.Count; $i++) {
    if ($allLines[$i] -match '-->') {
        $timingLineNumbers += ($i + 1)   # 1-based line number
    }
}

$totalCues = $timingLineNumbers.Count
if ($totalCues -eq 0) {
    Write-Error "No cues found (no '-->' lines) in $sourcePath"
    exit 1
}
Write-Host "Found $totalCues cues in $sourcePath"

$indexLines = @()
$indexNumbers = @()
foreach ($tl in $timingLineNumbers) {
    $il = $tl - 1
    $indexLines += $il
    $indexNumbers += ($allLines[$il - 1]).Trim()
}

New-Item -ItemType Directory -Force -Path (Join-Path $folder "tasks") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $folder "outputs") | Out-Null

$taskNum = 1
$pos = 0   # 0-based index into indexLines/indexNumbers
$sourceList = @()
$summaryRows = @()
$runPrompts = @()

while ($pos -lt $totalCues) {
    $endPos = [Math]::Min($pos + $cueSize - 1, $totalCues - 1)
    $cueCount = $endPos - $pos + 1

    $startLine = $indexLines[$pos]
    $firstCueIndex = $indexNumbers[$pos]
    $lastCueIndex = $indexNumbers[$endPos]

    $nextPos = $endPos + 1
    if ($nextPos -lt $totalCues) {
        $endLine = $indexLines[$nextPos] - 1
    } else {
        $endLine = $totalLines
    }

    $padded = "{0:D2}" -f $taskNum
    $chunkOutput = "chunk_${padded}_pt_br.srt"
    $taskDir = Join-Path $folder "tasks/task$taskNum"
    New-Item -ItemType Directory -Force -Path $taskDir | Out-Null

    $content = $taskTemplate `
        -replace '\$\{task_number\}',    $taskNum `
        -replace '\$\{cue_count\}',      $cueCount `
        -replace '\$\{first_cue_index\}',$firstCueIndex `
        -replace '\$\{last_cue_index\}', $lastCueIndex `
        -replace '\$\{start_line\}',     $startLine `
        -replace '\$\{end_line\}',       $endLine `
        -replace '\$\{folder\}',         $folder `
        -replace '\$\{subtitle\}',       $subtitle `
        -replace '\$\{chunk_output\}',   $chunkOutput

    Set-Content -Path (Join-Path $taskDir "task$padded.md") -Value $content -NoNewline
    Write-Host "Created $taskDir/task$padded.md ($cueCount cues, index $firstCueIndex-$lastCueIndex, lines $startLine-$endLine)"

    $sourceList  += "- ``$folder/outputs/$chunkOutput``"
    $summaryRows += "| $taskNum | $cueCount | $firstCueIndex–$lastCueIndex | lines $startLine–$endLine | $chunkOutput |"
    $runPrompts  += "Could you run the task $folder/tasks/task$taskNum/task$padded.md?"

    $taskNum++
    $pos = $endPos + 1
}

# --- Joiner task -------------------------------------------------------
$joinerTaskNum = $taskNum
$joinerDir = Join-Path $folder "tasks/task-joiner"
New-Item -ItemType Directory -Force -Path $joinerDir | Out-Null

$joinerContent = $joinerTemplate `
    -replace '\$\{task_number\}', $joinerTaskNum `
    -replace '\$\{folder\}',      $folder `
    -replace '\$\{target\}',      $target `
    -replace '\$\{source_list\}', ($sourceList -join "`n")

Set-Content -Path (Join-Path $joinerDir "task-joiner.md") -Value $joinerContent -NoNewline

$runPrompts += "Could you run the task $joinerDir/task-joiner.md?"

# --- Summary file --------------------------------------------------------
$summaryFile = Join-Path $folder "RUN_ORDER.md"
$summaryLines = @()
$summaryLines += "# Run order — $folder"
$summaryLines += ""
$summaryLines += "Generated from ``$ConfigFile`` on $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')."
$summaryLines += ""
$summaryLines += "Source: ``$sourcePath`` — $totalCues cues, $totalLines lines, chunked at $cueSize cues/task."
$summaryLines += ""
$summaryLines += "| Task | Cues | Source index range | File lines | Output file |"
$summaryLines += "|------|------|---------------------|------------|-------------|"
$summaryLines += $summaryRows
$summaryLines += ""
$summaryLines += "Final merged file: ``$folder/outputs/$target``"
$summaryLines += ""
$summaryLines += "## Prompts (paste into OpenCode, in order)"
$summaryLines += ""
$summaryLines += '```'
$summaryLines += $runPrompts
$summaryLines += '```'

Set-Content -Path $summaryFile -Value ($summaryLines -join "`n")

Write-Host ""
Write-Host "Done. Created $($taskNum - 1) translation task(s) + 1 joiner task in $folder/tasks/"
Write-Host "Summary written to $summaryFile"
Write-Host ""
Write-Host "Run each in OpenCode, in order:"
$runPrompts | ForEach-Object { Write-Host $_ }