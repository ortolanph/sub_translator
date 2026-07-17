# Subtitle Translator (pt-BR) — OpenCode Task Generator

Translates `.srt` subtitle files into Brazilian Portuguese using an
[OpenCode](https://opencode.ai) subagent, chunked into small tasks so each
run only touches a slice of the file — cheaper, more predictable, and easy
to re-run if one chunk comes out wrong.

## How it works

1. A **subagent** (`subtitle-translator-ptbr`) translates one range of SRT
   cues at a time — it never sees or touches the whole file.
2. A **generator script** reads a small config file, counts the cues in
   your source `.srt`, and creates one task file per chunk plus a "joiner"
   task that reassembles everything at the end.
3. You run each generated task as a prompt in OpenCode. It writes a
   translated chunk to `outputs/`. Once all chunks are done, run the
   joiner task to merge them into the final subtitle file.

## Project structure

```
translator/
├── .opencode/
│   └── agent/
│       └── subtitle-translator-ptbr.md   # the subagent definition
├── generate_tasks.sh                     # generator (macOS/Linux)
├── generate_tasks.ps1                    # generator (Windows)
├── generate_tasks.py                     # generator (any OS with Python 3, no dependencies)
├── run_translation.py                    # runs all generated tasks through OpenCode automatically (any OS w/ Python 3)
├── run_translation.sh                    # same, for macOS/Linux (bash only, no Python needed)
├── run_translation.ps1                   # same, for Windows (PowerShell only, no Python needed)
├── templates/
│   ├── task_template.md                  # template for translation tasks
│   └── joiner_task_template.md           # template for the joiner task
│
└── hackers/                              # one folder per movie/project
    ├── config.conf                       # this movie's settings
    ├── subtitle/
    │   └── hackers_en_us.srt             # your source subtitle file
    ├── RUN_ORDER.md                      # generated automatically — chunk table + prompts to paste into OpenCode
    ├── tasks/                            # generated automatically — do not edit by hand
    │   ├── task1/task01.md
    │   ├── task2/task02.md
    │   ├── task3/task03.md
    │   └── task-joiner/task-joiner.md
    └── outputs/                          # generated automatically
        ├── chunk_01_pt_br.srt
        ├── chunk_02_pt_br.srt
        ├── chunk_03_pt_br.srt
        └── hackers_pt_br.srt             # final merged result
```

`generate_tasks.sh` / `.ps1` / `.py` and `templates/` live once at the
project root and are reused for every movie — they're three equivalent
implementations of the same logic, pick whichever fits your setup (you
only need one). Each movie gets its own folder (like `hackers/` above)
with its own config, source file, and generated tasks/outputs. All three
scripts look for `templates/task_template.md` and
`templates/joiner_task_template.md` next to themselves, so keep that
folder alongside whichever script you use.

## Prerequisites

- [OpenCode](https://opencode.ai) installed and configured with a model
  provider (e.g. OpenAI) you have access to.
- One of: Bash (macOS/Linux), PowerShell (Windows), or Python 3 (any OS)
  — pick whichever generator script matches what you already have.
  `generate_tasks.py` uses only the standard library, no `pip install`
  needed.

## Setup

1. Place `subtitle-translator-ptbr.md` in `.opencode/agent/` at the
   project root (or in `~/.config/opencode/agent/` if you want it
   available globally, not just in this project).
2. For each movie, create a folder and drop the source subtitle inside:
   ```
   mkdir -p hackers/subtitle
   cp /path/to/your/file.srt hackers/subtitle/hackers_en_us.srt
   ```
3. Create a config file for that movie (see format below).

## Config file format

```
folder=hackers
subtitle=hackers_en_us.srt
target=hackers_pt_br.srt
cue_size=100
```

| Key        | Meaning                                                                  |
|------------|--------------------------------------------------------------------------|
| `folder`   | Project folder for this movie (relative path)                            |
| `subtitle` | Source `.srt` filename, must exist at `folder/subtitle/`, with extension |
| `target`   | Final merged filename, written to `folder/outputs/`                      |
| `cue_size` | How many cues per task (default 100 if omitted)                          |

Smaller `cue_size` = more, cheaper individual calls, more files to run
manually. Larger `cue_size` = fewer calls, but higher risk of a model
dropping/misnumbering a line inside a big batch. 100 is a reasonable
starting point.

## Generating tasks

```bash
./generate_tasks.sh hackers/config.conf      # macOS/Linux
```

```powershell
.\generate_tasks.ps1 -ConfigFile hackers\config.conf   # Windows
```

```bash
python3 generate_tasks.py hackers/config.conf   # any OS with Python 3
```

This will:

- Locate every cue in your source file by its actual **line position**
  (not by assuming index numbers are sequential — real subtitle files
  sometimes have gaps or reused numbers after edits)
- Create `hackers/tasks/task1/`, `task2/`, ... one per chunk of `cue_size` cues
- Create `hackers/tasks/task-joiner/` with the file list to merge
- Write `hackers/RUN_ORDER.md` — a table of every chunk (cue count,
  source index range, line range, output filename) plus the exact
  prompts to paste into OpenCode, in order, ready to copy out of the file
  instead of the terminal scrollback

Because chunk boundaries are computed from real line positions, gaps in
the source file's index numbering don't cause problems — a chunk might
end up covering index `23` to `37` instead of a clean `100` cues if
numbers were skipped upstream, and that's expected. Each task tells the
agent the **exact line range** to read, not "every index number between
X and Y", so it can't get confused by the gap.

**Before running on a real file**, sanity-check that cues were actually
found:

```bash
grep -c -- '-->' hackers/subtitle/hackers_en_us.srt
```

This should roughly match the "Found N cues" line the script prints. It
can be off if the file has unusual formatting (e.g. an arrow character
appearing inside dialogue text, which is rare but does happen with some
fansub styles).

## Running the tasks

**Automatically** (recommended): three equivalent scripts read the prompts
straight out of `RUN_ORDER.md` and call `opencode run` for each one, in
order, waiting for each to finish before starting the next — so the
joiner never runs before its inputs exist. Pick whichever matches your
setup, same flags on all three:

```bash
python3 run_translation.py hackers       # any OS with Python 3
./run_translation.sh hackers             # macOS/Linux, bash only
```

```powershell
.\run_translation.ps1 hackers            # Windows, PowerShell only
```

Both need `opencode` on your `PATH` and must be run from the project root
(the folder containing `.opencode/agent/`) — pass `--cwd`/`-Cwd` if
you're running from elsewhere. Useful options (Python/bash use
`--flag-name`, PowerShell uses `-FlagName`):

| Python / bash         | PowerShell          | Purpose                                                                                                     |
|-----------------------|---------------------|-------------------------------------------------------------------------------------------------------------|
| `--dry-run`           | `-DryRun`           | Print what would run without calling `opencode`                                                             |
| `--start-at N`        | `-StartAt N`        | Resume from task N (e.g. after a chunk fails and you want to retry from there without redoing earlier ones) |
| `--continue-on-error` | `-ContinueOnError`  | Keep going past a failed task instead of stopping                                                           |
| `--delay N`           | `-Delay N`          | Wait N seconds between tasks (useful if you're rate-limited)                                                |
| `--opencode-bin PATH` | `-OpencodeBin PATH` | Use a specific `opencode` executable instead of the one on `PATH`                                           |

By default, if a task exits with an error, the script **stops immediately**
and tells you exactly how to resume:

```
Stopping. Once fixed, resume with:
  python3 run_translation.py hackers --start-at 2
```

**Manually** (if you'd rather watch each step): open OpenCode yourself and
paste the prompts from `hackers/RUN_ORDER.md` one at a time:

```
Could you run the task hackers/tasks/task1/task01.md?
Could you run the task hackers/tasks/task2/task02.md?
Could you run the task hackers/tasks/task3/task03.md?
Could you run the task hackers/tasks/task-joiner/task-joiner.md?
```

Either way, each translation task writes one file to `hackers/outputs/`.
The joiner task reads them in order and concatenates them into
`hackers/outputs/hackers_pt_br.srt` — no renumbering needed, since every
chunk keeps its original SRT index numbers from the source file, gaps
and all.

## Verifying the result

Compare cue counts between source and final output — they should match:

```bash
grep -c -- '-->' hackers/subtitle/hackers_en_us.srt
grep -c -- '-->' hackers/outputs/hackers_pt_br.srt
```

Then do a manual spot-check in a media player, especially around jokes,
idioms, and any line the translator had to shorten to fit subtitle length
— those are the spots most likely to lose meaning.

## Notes / known limitations

- The `.ps1` generator mirrors the `.sh` logic but hasn't been run against
  a real Windows environment yet — do a dry run before trusting it fully.
- If a translated chunk comes back with a line skipped or misnumbered,
  just re-run that one task — it overwrites its own output file, so it
  won't affect the others.
- The subagent is configured with `bash: false` and `edit: false` — it can
  only read the source and write to its target file, nothing else.
- Chunk sizes may vary slightly from `cue_size` when the source has gaps
  in numbering — that's expected, since the split happens on actual cues
  found, not on index-number arithmetic. `RUN_ORDER.md` shows the real
  cue count per chunk.
- `generate_tasks.sh` requires bash (tested on bash 3.2, macOS's default,
  and should work on Linux distros' bash too); it does not depend on
  `awk` for multiline substitution, so it isn't affected by the
  gawk/mawk/BSD-awk differences that caused the earlier joiner bug.
- `generate_tasks.py` was diffed line-for-line against `generate_tasks.sh`
  on both the sequential and gapped test fixtures and produced byte-
  identical task files and RUN_ORDER.md output — it's not an approximation
  of the shell logic, it's the same algorithm.
- `run_translation.py` was tested end-to-end against a stub `opencode`
  binary standing in for the real one — verified dry-run output, a full
  successful chain, stopping on a simulated failure with the correct
  resume hint, resuming with `--start-at`, and `--continue-on-error`.
  `run_translation.sh` was tested the same way against the same stub, with
  identical results — both against the sequential and the gapped fixture.
  `run_translation.ps1` mirrors that logic but couldn't be executed here
  (no PowerShell in this sandbox); do a `-DryRun` pass before trusting it.
  None have been run against a real `opencode` install, so the first live
  run is worth watching rather than walking away from.