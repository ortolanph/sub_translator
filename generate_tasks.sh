#!/usr/bin/env bash
# Generates OpenCode task files (translation chunks + joiner) from a config file.
# Usage: ./generate_tasks.sh <config.conf>
set -euo pipefail

CONFIG_FILE="${1:?Usage: ./generate_tasks.sh <config.conf>}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

folder=""
subtitle=""
target=""
cue_size=100

while IFS='=' read -r key value; do
  key="$(echo "$key" | xargs)"
  value="$(echo "$value" | xargs)"
  case "$key" in
    folder) folder="$value" ;;
    subtitle) subtitle="$value" ;;
    target) target="$value" ;;
    cue_size) cue_size="$value" ;;
  esac
done < "$CONFIG_FILE"

[ -z "$folder" ] && { echo "Missing 'folder' in config"; exit 1; }
[ -z "$subtitle" ] && { echo "Missing 'subtitle' in config"; exit 1; }
[ -z "$target" ] && { echo "Missing 'target' in config"; exit 1; }

SOURCE_PATH="${folder}/subtitle/${subtitle}"
[ -f "$SOURCE_PATH" ] || { echo "Source file not found: $SOURCE_PATH"; exit 1; }

TASK_TEMPLATE="${SCRIPT_DIR}/templates/task_template.md"
JOINER_TEMPLATE="${SCRIPT_DIR}/templates/joiner_task_template.md"
[ -f "$TASK_TEMPLATE" ] || { echo "Missing template: $TASK_TEMPLATE"; exit 1; }
[ -f "$JOINER_TEMPLATE" ] || { echo "Missing template: $JOINER_TEMPLATE"; exit 1; }

# --- Locate every cue by its actual line position in the file --------------
# We never assume index numbers are sequential or gap-free. Instead we find
# every "-->" timing line, treat the line right before it as that cue's
# index line, and chunk boundaries are computed as LINE ranges. This makes
# the whole thing correct even if the source file has skipped or reused
# index numbers.

total_lines=$(awk 'END{print NR}' "$SOURCE_PATH")

timing_lines=()
while IFS= read -r ln; do
  timing_lines+=("$ln")
done < <(grep -n -- '-->' "$SOURCE_PATH" | cut -d: -f1)

total_cues=${#timing_lines[@]}
[ "$total_cues" -eq 0 ] && { echo "No cues found (no '-->' lines) in $SOURCE_PATH"; exit 1; }

echo "Found $total_cues cues in $SOURCE_PATH"

index_lines=()
index_numbers=()
for tl in "${timing_lines[@]}"; do
  il=$((tl - 1))
  index_lines+=("$il")
  num="$(sed -n "${il}p" "$SOURCE_PATH" | tr -d '[:space:]')"
  index_numbers+=("$num")
done

mkdir -p "${folder}/tasks" "${folder}/outputs"

task_num=1
pos=1
source_list=""
summary_rows=""
run_prompts=""

while [ "$pos" -le "$total_cues" ]; do
  end_pos=$((pos + cue_size - 1))
  [ "$end_pos" -gt "$total_cues" ] && end_pos=$total_cues

  cue_count=$((end_pos - pos + 1))
  start_line=${index_lines[$((pos - 1))]}
  first_cue_index=${index_numbers[$((pos - 1))]}
  last_cue_index=${index_numbers[$((end_pos - 1))]}

  next_pos=$((end_pos + 1))
  if [ "$next_pos" -le "$total_cues" ]; then
    end_line=$(( index_lines[$((next_pos - 1))] - 1 ))
  else
    end_line=$total_lines
  fi

  padded=$(printf "%02d" "$task_num")
  chunk_output="chunk_${padded}_pt_br.srt"
  task_dir="${folder}/tasks/task${task_num}"
  mkdir -p "$task_dir"

  sed \
    -e "s|\${task_number}|${task_num}|g" \
    -e "s|\${cue_count}|${cue_count}|g" \
    -e "s|\${first_cue_index}|${first_cue_index}|g" \
    -e "s|\${last_cue_index}|${last_cue_index}|g" \
    -e "s|\${start_line}|${start_line}|g" \
    -e "s|\${end_line}|${end_line}|g" \
    -e "s|\${folder}|${folder}|g" \
    -e "s|\${subtitle}|${subtitle}|g" \
    -e "s|\${chunk_output}|${chunk_output}|g" \
    "$TASK_TEMPLATE" > "${task_dir}/task${padded}.md"

  echo "Created ${task_dir}/task${padded}.md (${cue_count} cues, index ${first_cue_index}-${last_cue_index}, lines ${start_line}-${end_line})"

  source_list="${source_list}- \`${folder}/outputs/${chunk_output}\`
"
  summary_rows="${summary_rows}| ${task_num} | ${cue_count} | ${first_cue_index}–${last_cue_index} | lines ${start_line}–${end_line} | ${chunk_output} |
"
  run_prompts="${run_prompts}Could you run the task ${folder}/tasks/task${task_num}/task${padded}.md?
"

  task_num=$((task_num + 1))
  pos=$((end_pos + 1))
done

# --- Joiner task -------------------------------------------------------
joiner_task_num=$task_num
joiner_dir="${folder}/tasks/task-joiner"
mkdir -p "$joiner_dir"

tmp_joiner="$(mktemp)"
sed \
  -e "s|\${task_number}|${joiner_task_num}|g" \
  -e "s|\${folder}|${folder}|g" \
  -e "s|\${target}|${target}|g" \
  "$JOINER_TEMPLATE" > "$tmp_joiner"

: > "${joiner_dir}/task-joiner.md"
while IFS= read -r line || [ -n "$line" ]; do
  if [[ "$line" == *'${source_list}'* ]]; then
    printf '%s' "$source_list" >> "${joiner_dir}/task-joiner.md"
  else
    printf '%s\n' "$line" >> "${joiner_dir}/task-joiner.md"
  fi
done < "$tmp_joiner"
rm -f "$tmp_joiner"

run_prompts="${run_prompts}Could you run the task ${joiner_dir}/task-joiner.md?
"

# --- Summary file --------------------------------------------------------
summary_file="${folder}/RUN_ORDER.md"
{
  echo "# Run order — ${folder}"
  echo ""
  echo "Generated from \`${CONFIG_FILE}\` on $(date '+%Y-%m-%d %H:%M:%S')."
  echo ""
  echo "Source: \`${SOURCE_PATH}\` — ${total_cues} cues, ${total_lines} lines, chunked at ${cue_size} cues/task."
  echo ""
  echo "| Task | Cues | Source index range | File lines | Output file |"
  echo "|------|------|---------------------|------------|-------------|"
  printf '%s' "$summary_rows"
  echo ""
  echo "Final merged file: \`${folder}/outputs/${target}\`"
  echo ""
  echo "## Prompts (paste into OpenCode, in order)"
  echo ""
  echo '```'
  printf '%s' "$run_prompts"
  echo '```'
} > "$summary_file"

echo ""
echo "Done. Created $((task_num - 1)) translation task(s) + 1 joiner task in ${folder}/tasks/"
echo "Summary written to ${summary_file}"
echo ""
echo "Run each in OpenCode, in order:"
printf '%s' "$run_prompts"