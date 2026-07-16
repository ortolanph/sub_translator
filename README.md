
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
├── task_template.md                      # template for translation tasks
├── joiner_task_template.md               # template for the joiner task
│
└── hackers/                              # one folder per movie/project
    ├── config.conf                       # this movie's settings
    ├── subtitle/
    │   └── hackers_en_us.srt             # your source subtitle file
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

`generate_tasks.sh` / `.ps1` and the two `*_template.md` files live once at
the project root and are reused for every movie. Each movie gets its own
folder (like `hackers/` above) with its own config, source file, and
generated tasks/outputs.

## Prerequisites

- [OpenCode](https://opencode.ai) installed and configured with a model
  provider (e.g. OpenAI) you have access to.
- Bash (macOS/Linux) or PowerShell (Windows) — no other dependencies.
  Nothing to install, no Python required.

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

| Key          | Meaning                                                                     |
| ------------ | --------------------------------------------------------------------------- |
| `folder`   | Project folder for this movie (relative path)                               |
| `subtitle` | Source`.srt` filename, must exist at `folder/subtitle/`, with extension |
| `target`   | Final merged filename, written to`folder/outputs/`                        |
| `cue_size` | How many cues per task (default 100 if omitted)                             |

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

This will:

- Count the cues in your source file (`grep`/`Select-String` for `-->`)
- Create `hackers/tasks/task1/`, `task2/`, ... one per chunk of `cue_size` cues
- Create `hackers/tasks/task-joiner/` with the file list to merge
- Print the exact prompts to paste into OpenCode, in order

**Before running on a real file**, sanity-check the cue count against the
subtitle's actual last index number:

```bash
grep -c -- '-->' hackers/subtitle/hackers_en_us.srt
```

This should match the last cue number in the file. It can be off if the
file has unusual formatting (e.g. an arrow character appearing inside
dialogue text, which is rare but does happen with some fansub styles).

## Running the tasks

Open OpenCode in the project root and run each task in order, exactly as
printed by the generator:

```
Could you run the task hackers/tasks/task1/task01.md?
Could you run the task hackers/tasks/task2/task02.md?
Could you run the task hackers/tasks/task3/task03.md?
Could you run the task hackers/tasks/task-joiner/task-joiner.md?
```

Each translation task writes one file to `hackers/outputs/`. The joiner
task reads them in order and concatenates them into
`hackers/outputs/hackers_pt_br.srt` — no renumbering needed, since every
chunk keeps its original SRT index numbers from the source file.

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
