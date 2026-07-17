# Task ${task_number} — ${cue_count} cues (source index ${first_cue_index} to ${last_cue_index})

Source file: `${folder}/subtitle/${subtitle}`
Target file: `${folder}/outputs/${chunk_output}`

TASK: Using the subtitle-translator-ptbr agent, translate the cues found
between **line ${start_line} and line ${end_line}** (inclusive) of the
source file. This is the block containing cue index ${first_cue_index}
through ${last_cue_index}.

Note: cue index numbers in the source file are not guaranteed to be
sequential (there can be gaps). The line range above is the authoritative
boundary — read exactly those lines, not "every index number between
${first_cue_index} and ${last_cue_index}".

Write the translated cues to the target file.