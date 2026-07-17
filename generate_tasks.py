"""
generate_tasks.py — Python version of the OpenCode task generator for
subtitle translation. Same behavior as generate_tasks.sh / generate_tasks.ps1:
splits an .srt file into per-chunk translation tasks by actual line
position (gap-safe against non-sequential cue index numbers), creates a
joiner task, and writes a RUN_ORDER.md summary.

No third-party dependencies — standard library only.

Usage:
    python3 generate_tasks.py <config.conf>
"""
import os
import sys
from datetime import datetime


def load_config(path):
    config = {"cue_size": "100"}
    with open(path, encoding="utf-8") as f:
        for raw_line in f:
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            config[key.strip()] = value.strip()
    return config


def render(template_text, mapping):
    """Literal ${key} substitution — mirrors the sed-based approach in the
    shell/PowerShell versions, so behavior stays identical across all three."""
    for key, value in mapping.items():
        template_text = template_text.replace("${" + key + "}", str(value))
    return template_text


def find_cues(lines):
    """Locate every cue by its actual line position, never assuming index
    numbers are sequential or gap-free. For every line containing '-->',
    the line right before it is treated as that cue's index line.

    Returns (index_lines, index_numbers), both 0-indexed-by-position lists,
    but the line numbers stored inside are 1-based (matching how humans and
    editors count lines, and what OpenCode will be told to read).
    """
    index_lines = []
    index_numbers = []
    for i, line in enumerate(lines):
        if "-->" in line:
            timing_line_no = i + 1  # 1-based
            index_line_no = timing_line_no - 1
            index_lines.append(index_line_no)
            content = lines[index_line_no - 1].strip() if index_line_no >= 1 else ""
            index_numbers.append(content)
    return index_lines, index_numbers


def main():
    if len(sys.argv) != 2:
        print("Usage: python3 generate_tasks.py <config.conf>")
        sys.exit(1)

    config_path = sys.argv[1]
    script_dir = os.path.dirname(os.path.abspath(__file__))

    if not os.path.isfile(config_path):
        print(f"Config file not found: {config_path}")
        sys.exit(1)

    config = load_config(config_path)
    for required in ("folder", "subtitle", "target"):
        if required not in config:
            print(f"Missing '{required}' in config")
            sys.exit(1)

    folder = config["folder"]
    subtitle = config["subtitle"]
    target = config["target"]
    try:
        cue_size = int(config["cue_size"])
    except ValueError:
        print(f"Invalid cue_size: {config['cue_size']!r} (must be an integer)")
        sys.exit(1)

    source_path = os.path.join(folder, "subtitle", subtitle)
    if not os.path.isfile(source_path):
        print(f"Source file not found: {source_path}")
        sys.exit(1)

    task_template_path = os.path.join(script_dir, "templates", "task_template.md")
    joiner_template_path = os.path.join(script_dir, "templates", "joiner_task_template.md")
    for p in (task_template_path, joiner_template_path):
        if not os.path.isfile(p):
            print(f"Missing template: {p}")
            sys.exit(1)

    with open(task_template_path, encoding="utf-8") as f:
        task_template = f.read()
    with open(joiner_template_path, encoding="utf-8") as f:
        joiner_template = f.read()

    with open(source_path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    total_lines = len(lines)

    index_lines, index_numbers = find_cues(lines)
    total_cues = len(index_lines)
    if total_cues == 0:
        print(f"No cues found (no '-->' lines) in {source_path}")
        sys.exit(1)

    print(f"Found {total_cues} cues in {source_path}")

    tasks_dir = os.path.join(folder, "tasks")
    outputs_dir = os.path.join(folder, "outputs")
    os.makedirs(tasks_dir, exist_ok=True)
    os.makedirs(outputs_dir, exist_ok=True)

    task_num = 1
    pos = 0  # 0-based position into index_lines / index_numbers
    source_list_lines = []
    summary_rows = []
    run_prompts = []

    while pos < total_cues:
        end_pos = min(pos + cue_size - 1, total_cues - 1)
        cue_count = end_pos - pos + 1

        start_line = index_lines[pos]
        first_cue_index = index_numbers[pos]
        last_cue_index = index_numbers[end_pos]

        next_pos = end_pos + 1
        end_line = (index_lines[next_pos] - 1) if next_pos < total_cues else total_lines

        padded = f"{task_num:02d}"
        chunk_output = f"chunk_{padded}_pt_br.srt"
        task_dir = os.path.join(tasks_dir, f"task{task_num}")
        os.makedirs(task_dir, exist_ok=True)

        mapping = {
            "task_number": task_num,
            "cue_count": cue_count,
            "first_cue_index": first_cue_index,
            "last_cue_index": last_cue_index,
            "start_line": start_line,
            "end_line": end_line,
            "folder": folder,
            "subtitle": subtitle,
            "chunk_output": chunk_output,
        }
        rendered = render(task_template, mapping)
        task_file_path = os.path.join(task_dir, f"task{padded}.md")
        with open(task_file_path, "w", encoding="utf-8") as f:
            f.write(rendered)

        print(
            f"Created {task_file_path} ({cue_count} cues, "
            f"index {first_cue_index}-{last_cue_index}, lines {start_line}-{end_line})"
        )

        source_list_lines.append(f"- `{folder}/outputs/{chunk_output}`")
        summary_rows.append(
            f"| {task_num} | {cue_count} | {first_cue_index}\u2013{last_cue_index} "
            f"| lines {start_line}\u2013{end_line} | {chunk_output} |"
        )
        run_prompts.append(f"Could you run the task {folder}/tasks/task{task_num}/task{padded}.md?")

        task_num += 1
        pos = end_pos + 1

    # --- Joiner task ---------------------------------------------------
    joiner_task_num = task_num
    joiner_dir = os.path.join(tasks_dir, "task-joiner")
    os.makedirs(joiner_dir, exist_ok=True)

    joiner_mapping = {
        "task_number": joiner_task_num,
        "folder": folder,
        "target": target,
        "source_list": "\n".join(source_list_lines),
    }
    joiner_rendered = render(joiner_template, joiner_mapping)
    joiner_file_path = os.path.join(joiner_dir, "task-joiner.md")
    with open(joiner_file_path, "w", encoding="utf-8") as f:
        f.write(joiner_rendered)

    run_prompts.append(f"Could you run the task {joiner_dir}/task-joiner.md?")

    # --- Summary file ----------------------------------------------------
    summary_path = os.path.join(folder, "RUN_ORDER.md")
    now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    summary_lines = [
        f"# Run order — {folder}",
        "",
        f"Generated from `{config_path}` on {now}.",
        "",
        f"Source: `{source_path}` — {total_cues} cues, {total_lines} lines, chunked at {cue_size} cues/task.",
        "",
        "| Task | Cues | Source index range | File lines | Output file |",
        "|------|------|---------------------|------------|-------------|",
        *summary_rows,
        "",
        f"Final merged file: `{folder}/outputs/{target}`",
        "",
        "## Prompts (paste into OpenCode, in order)",
        "",
        "```",
        *run_prompts,
        "```",
    ]
    with open(summary_path, "w", encoding="utf-8") as f:
        f.write("\n".join(summary_lines) + "\n")

    print("")
    print(f"Done. Created {task_num - 1} translation task(s) + 1 joiner task in {tasks_dir}/")
    print(f"Summary written to {summary_path}")
    print("")
    print("Run each in OpenCode, in order:")
    for p in run_prompts:
        print(p)


if __name__ == "__main__":
    main()