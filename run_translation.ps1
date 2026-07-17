# run_translation.ps1 — drives OpenCode through the generated translation
# tasks automatically, in order, using `opencode run`.
#
# Reads the "Prompts" fenced code block from a project's RUN_ORDER.md
# (written by generate_tasks.sh / .ps1 / .py) and runs each prompt as a
# separate `opencode run "<prompt>"` call, one at a time, in sequence.
#
# Usage:
#   .\run_translation.ps1 hackers
#   .\run_translation.ps1 hackers -DryRun
#   .\run_translation.ps1 hackers -StartAt 3
#   .\run_translation.ps1 hackers -OpencodeBin "C:\tools\opencode.exe"
#   .\run_translation.ps1 hackers -Delay 5 -ContinueOnError

param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$Folder,

    [string]$RunOrder,
    [string]$OpencodeBin = "opencode",
    [string]$Cwd = ".",
    [int]$StartAt = 1,
    [double]$Delay = 0,
    [switch]$ContinueOnError,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

if (-not $RunOrder) {
    $RunOrder = Join-Path $Folder "RUN_ORDER.md"
}

if (-not (Test-Path $RunOrder)) {
    Write-Error "RUN_ORDER.md not found at $RunOrder. Run the task generator first."
    exit 1
}

# --- Extract the fenced code block right after the "## Prompts" heading ---
$lines = Get-Content $RunOrder
$prompts = @()
$afterHeading = $false
$inBlock = $false

foreach ($line in $lines) {
    if ($line -match '^## Prompts') {
        $afterHeading = $true
        continue
    }
    if ($afterHeading -and $line.TrimStart().StartsWith('```')) {
        if (-not $inBlock) {
            $inBlock = $true
            continue
        } else {
            break
        }
    }
    if ($inBlock -and $line.Trim() -ne "") {
        $prompts += $line.Trim()
    }
}

$total = $prompts.Count
if ($total -eq 0) {
    Write-Error "Could not find a Prompts code block in $RunOrder"
    exit 1
}

if ($StartAt -lt 1 -or $StartAt -gt $total) {
    Write-Error "-StartAt must be between 1 and $total"
    exit 1
}

Write-Host "$total task(s) found in $RunOrder. Starting at task $StartAt."

for ($i = 1; $i -le $total; $i++) {
    if ($i -lt $StartAt) { continue }

    $prompt = $prompts[$i - 1]
    Write-Host ""
    Write-Host "[$i/$total]"
    Write-Host ""
    Write-Host "=== $prompt"

    if ($DryRun) {
        Write-Host "(dry run — not executed)"
        $code = 0
    } else {
        Push-Location $Cwd
        try {
            & $OpencodeBin run $prompt
            $code = $LASTEXITCODE
        } finally {
            Pop-Location
        }
    }

    if ($code -ne 0) {
        Write-Host ""
        Write-Host "Task $i exited with status $code."
        if ($ContinueOnError) {
            Write-Host "Continuing anyway (-ContinueOnError was set)."
        } else {
            Write-Host "Stopping. Once fixed, resume with:"
            Write-Host "  .\run_translation.ps1 $Folder -StartAt $i"
            exit $code
        }
    }

    if ($Delay -gt 0 -and $i -lt $total) {
        Start-Sleep -Seconds $Delay
    }
}

Write-Host ""
Write-Host "All tasks completed."