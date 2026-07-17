# Run order — example

Generated from `example.conf` on 2026-07-17 16:54:42.

Source: `example/subtitle/example_en_us.srt` — 1374 cues, 6184 lines, chunked at 200 cues/task.

| Task | Cues | Source index range | File lines      | Output file        |
|------|------|--------------------|-----------------|--------------------|
| 1    | 200  | 1–202              | lines 1–903     | chunk_01_pt_br.srt |
| 2    | 200  | 203–402            | lines 904–1810  | chunk_02_pt_br.srt |
| 3    | 200  | 403–605            | lines 1811–2726 | chunk_03_pt_br.srt |
| 4    | 200  | 606–822            | lines 2727–3606 | chunk_04_pt_br.srt |
| 5    | 200  | 823–1033           | lines 3607–4512 | chunk_05_pt_br.srt |
| 6    | 200  | 1034–1267          | lines 4513–5420 | chunk_06_pt_br.srt |
| 7    | 174  | 1268–1441          | lines 5421–6184 | chunk_07_pt_br.srt |

Final merged file: `example/outputs/example_pt_br.srt`

## Prompts (paste into OpenCode, in order)

```
Could you run the task example/tasks/task1/task01.md?
Could you run the task example/tasks/task2/task02.md?
Could you run the task example/tasks/task3/task03.md?
Could you run the task example/tasks/task4/task04.md?
Could you run the task example/tasks/task5/task05.md?
Could you run the task example/tasks/task6/task06.md?
Could you run the task example/tasks/task7/task07.md?
Could you run the task example/tasks/task-joiner/task-joiner.md?
```
