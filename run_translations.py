"""
run_translation.py — drives OpenCode through the generated translation
tasks automatically, in order, using `opencode run`.

It reads the "Prompts" block from a project's RUN_ORDER.md (written by
generate_tasks.sh / .ps1 / .py) and runs each prompt as a separate
`opencode run "<prompt>"` call, one at a time, in sequence — so each
chunk's output file exists before the next task (and the joiner) needs
it. If a task fails partway through, you can resume from that exact
point instead of starting over.

Usage:
    python3 run_translation.py hackers
    python3 run_translation.py hackers --dry-run
    python3 run_translation.py hackers --start-at 3
    python3 run_translation.py hackers --opencode-bin /usr/local/bin/opencode
    python3 run_translation.py hackers --delay 5 --continue-on-error
"""
import argparse
import re
import subprocess
import sys
import time
from pathlib import Path


def extract_prompts(run_order_path):
    text = run_order_path.read_text(encoding="utf-8")
    match = re.search(r"## Prompts.*?```\n(.*?)```", text, re.S)
    if not match:
        raise ValueError(f"Could not find a Prompts code block in {run_order_path}")
    prompts = [line.strip() for line in match.group(1).splitlines() if line.strip()]
    if not prompts:
        raise ValueError(f"Prompts block in {run_order_path} was empty")
    return prompts


def run_prompt(opencode_bin, prompt, cwd, dry_run):
    print(f"\n=== {prompt}")
    if dry_run:
        print("(dry run — not executed)")
        return 0
    result = subprocess.run([opencode_bin, "run", prompt], cwd=str(cwd))
    return result.returncode


def main():
    parser = argparse.ArgumentParser(
        description="Run all generated OpenCode translation tasks in order."
    )
    parser.add_argument("folder", help="Project folder (e.g. hackers) — must contain RUN_ORDER.md")
    parser.add_argument(
        "--run-order", default=None,
        help="Path to RUN_ORDER.md (default: <folder>/RUN_ORDER.md)"
    )
    parser.add_argument(
        "--opencode-bin", default="opencode",
        help="Path to the opencode executable (default: 'opencode' on PATH)"
    )
    parser.add_argument(
        "--cwd", default=".",
        help="Directory to run opencode from (default: current directory — should be the project root, "
             "the one containing .opencode/agent/)"
    )
    parser.add_argument(
        "--start-at", type=int, default=1,
        help="1-based prompt number to start from (for resuming after a failure)"
    )
    parser.add_argument(
        "--delay", type=float, default=0.0,
        help="Seconds to wait between tasks (useful for rate limits)"
    )
    parser.add_argument(
        "--continue-on-error", action="store_true",
        help="Keep going even if a task exits non-zero (default: stop immediately)"
    )
    parser.add_argument(
        "--dry-run", action="store_true",
        help="Print what would run without actually calling opencode"
    )
    args = parser.parse_args()

    folder = Path(args.folder)
    run_order_path = Path(args.run_order) if args.run_order else folder / "RUN_ORDER.md"
    if not run_order_path.is_file():
        print(f"RUN_ORDER.md not found at {run_order_path}. Run the task generator first.")
        sys.exit(1)

    try:
        prompts = extract_prompts(run_order_path)
    except ValueError as e:
        print(str(e))
        sys.exit(1)

    total = len(prompts)

    if args.start_at < 1 or args.start_at > total:
        print(f"--start-at must be between 1 and {total}")
        sys.exit(1)

    cwd = Path(args.cwd)

    print(f"{total} task(s) found in {run_order_path}. Starting at task {args.start_at}.")

    for i in range(args.start_at, total + 1):
        prompt = prompts[i - 1]
        print(f"\n[{i}/{total}]")
        code = run_prompt(args.opencode_bin, prompt, cwd, args.dry_run)
        if code != 0:
            print(f"\nTask {i} exited with status {code}.")
            if args.continue_on_error:
                print("Continuing anyway (--continue-on-error was set).")
            else:
                print(f"Stopping. Once fixed, resume with:\n"
                      f"  python3 run_translation.py {args.folder} --start-at {i}")
                sys.exit(code)
        if args.delay and i < total:
            time.sleep(args.delay)

    print("\nAll tasks completed.")


if __name__ == "__main__":
    main()