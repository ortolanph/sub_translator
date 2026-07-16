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

total_cues=$(grep -c -- '-->' "$SOURCE_PATH")
echo "Found $total_cues cues in $SOURCE_PATH"

mkdir -p "${folder}/tasks" "${folder}/outputs"

task_num=1
lower=1
source_list=""

while [ "$lower" -le "$total_cues" ]; do
  upper=$((lower + cue_size - 1))
  [ "$upper" -gt "$total_cues" ] && upper=$total_cues

  padded=$(printf "%02d" "$task_num")
  chunk_output="chunk_${padded}_pt_br.srt"
  task_dir="${folder}/tasks/task${task_num}"
  mkdir -p "$task_dir"

  sed \
    -e "s|\${task_number}|${task_num}|g" \
    -e "s|\${lower_bound}|${lower}|g" \
    -e "s|\${upper_bound}|${upper}|g" \
    -e "s|\${folder}|${folder}|g" \
    -e "s|\${subtitle}|${subtitle}|g" \
    -e "s|\${chunk_output}|${chunk_output}|g" \
    "$TASK_TEMPLATE" > "${task_dir}/task${padded}.md"

  echo "Created ${task_dir}/task${padded}.md (cues ${lower}-${upper})"

  source_list="${source_list}- \`${folder}/outputs/${chunk_output}\`
"

  task_num=$((task_num + 1))
  lower=$((upper + 1))
done

joiner_task_num=$task_num
joiner_dir="${folder}/tasks/task-joiner"
mkdir -p "$joiner_dir"

tmp_joiner="$(mktemp)"
sed \
  -e "s|\${task_number}|${joiner_task_num}|g" \
  -e "s|\${folder}|${folder}|g" \
  -e "s|\${target}|${target}|g" \
  "$JOINER_TEMPLATE" > "$tmp_joiner"

# Multiline substitution done in pure bash (portable across gawk/mawk/BSD awk
# quirks): walk the template line by line, and when the placeholder line is
# hit, drop in the whole (already newline-terminated) source list instead.
: > "${joiner_dir}/task-joiner.md"
while IFS= read -r line || [ -n "$line" ]; do
  if [[ "$line" == *'${source_list}'* ]]; then
    printf '%s' "$source_list" >> "${joiner_dir}/task-joiner.md"
  else
    printf '%s\n' "$line" >> "${joiner_dir}/task-joiner.md"
  fi
done < "$tmp_joiner"

rm -f "$tmp_joiner"

echo ""
echo "Done. Created $((task_num - 1)) translation task(s) + 1 joiner task in ${folder}/tasks/"
echo ""
echo "Run each in OpenCode, in order:"
for i in $(seq 1 $((task_num - 1))); do
  padded=$(printf "%02d" "$i")
  echo "  Could you run the task ${folder}/tasks/task${i}/task${padded}.md?"
done
echo "  Could you run the task ${joiner_dir}/task-joiner.md?"
