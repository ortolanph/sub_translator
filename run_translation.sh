#!/usr/bin/env bash
# run_translation.sh — drives OpenCode through the generated translation
# tasks automatically, in order, using `opencode run`.
#
# Reads the "Prompts" fenced code block from a project's RUN_ORDER.md
# (written by generate_tasks.sh / .ps1 / .py) and runs each prompt as a
# separate `opencode run "<prompt>"` call, one at a time, in sequence.
#
# Usage:
#   ./run_translation.sh hackers
#   ./run_translation.sh hackers --dry-run
#   ./run_translation.sh hackers --start-at 3
#   ./run_translation.sh hackers --opencode-bin /usr/local/bin/opencode
#   ./run_translation.sh hackers --delay 5 --continue-on-error
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: ./run_translation.sh <folder> [options]

Options:
  --run-order PATH      Path to RUN_ORDER.md (default: <folder>/RUN_ORDER.md)
  --opencode-bin PATH    Path to the opencode executable (default: 'opencode' on PATH)
  --cwd DIR              Directory to run opencode from (default: current directory —
                         should be the project root, the one containing .opencode/agent/)
  --start-at N           1-based prompt number to start from (for resuming after a failure)
  --delay N              Seconds to wait between tasks (useful for rate limits)
  --continue-on-error    Keep going even if a task exits non-zero (default: stop immediately)
  --dry-run              Print what would run without actually calling opencode
  -h, --help             Show this help
EOF
}

if [ $# -lt 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  usage
  exit 1
fi

FOLDER="$1"
shift

RUN_ORDER=""
OPENCODE_BIN="opencode"
CWD="."
START_AT=1
DELAY=0
CONTINUE_ON_ERROR=0
DRY_RUN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --run-order) RUN_ORDER="${2:?--run-order requires a value}"; shift 2 ;;
    --opencode-bin) OPENCODE_BIN="${2:?--opencode-bin requires a value}"; shift 2 ;;
    --cwd) CWD="${2:?--cwd requires a value}"; shift 2 ;;
    --start-at) START_AT="${2:?--start-at requires a value}"; shift 2 ;;
    --delay) DELAY="${2:?--delay requires a value}"; shift 2 ;;
    --continue-on-error) CONTINUE_ON_ERROR=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1"; usage; exit 1 ;;
  esac
done

[ -z "$RUN_ORDER" ] && RUN_ORDER="${FOLDER}/RUN_ORDER.md"

if [ ! -f "$RUN_ORDER" ]; then
  echo "RUN_ORDER.md not found at $RUN_ORDER. Run the task generator first."
  exit 1
fi

# --- Extract the fenced code block right after the "## Prompts" heading ---
prompts=()
after_heading=0
in_block=0
while IFS= read -r line; do
  if [[ "$line" == "## Prompts"* ]]; then
    after_heading=1
    continue
  fi
  if [ "$after_heading" -eq 1 ] && [[ "$line" == '```'* ]]; then
    if [ "$in_block" -eq 0 ]; then
      in_block=1
      continue
    else
      break
    fi
  fi
  if [ "$in_block" -eq 1 ] && [ -n "$line" ]; then
    prompts+=("$line")
  fi
done < "$RUN_ORDER"

total=${#prompts[@]}
if [ "$total" -eq 0 ]; then
  echo "Could not find a Prompts code block in $RUN_ORDER"
  exit 1
fi

if [ "$START_AT" -lt 1 ] || [ "$START_AT" -gt "$total" ]; then
  echo "--start-at must be between 1 and $total"
  exit 1
fi

echo "$total task(s) found in $RUN_ORDER. Starting at task $START_AT."

i=1
for prompt in "${prompts[@]}"; do
  if [ "$i" -lt "$START_AT" ]; then
    i=$((i + 1))
    continue
  fi

  echo ""
  echo "[$i/$total]"
  echo ""
  echo "=== $prompt"

  if [ "$DRY_RUN" -eq 1 ]; then
    echo "(dry run — not executed)"
    code=0
  else
    (cd "$CWD" && "$OPENCODE_BIN" run "$prompt")
    code=$?
  fi

  if [ "$code" -ne 0 ]; then
    echo ""
    echo "Task $i exited with status $code."
    if [ "$CONTINUE_ON_ERROR" -eq 1 ]; then
      echo "Continuing anyway (--continue-on-error was set)."
    else
      echo "Stopping. Once fixed, resume with:"
      echo "  ./run_translation.sh $FOLDER --start-at $i"
      exit "$code"
    fi
  fi

  if [ "$DELAY" != "0" ] && [ "$i" -lt "$total" ]; then
    sleep "$DELAY"
  fi

  i=$((i + 1))
done

echo ""
echo "All tasks completed."