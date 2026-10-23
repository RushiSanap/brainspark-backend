# Student API: exam taking, results, practice

Base path `/api/v1`. Every endpoint below `/student/...` is **students only** (a staff token gets `403`, no token `401`).
Send `Authorization: Bearer <token>`. JSON envelope, snake_case keys, ISO-8601 times with offset and numbers (never strings) for
marks follow `docs/ARCHITECTURE.md`. Examples are copied from real spec runs (`DOC_EXAMPLES=1 bundle exec rspec ...`); lists inside
examples may be shortened with `"..."` entries, and image URLs are `null` because the spec questions have no images.

## Contents
1. Concepts: server time, attempt life cycle, palette statuses
2. Errors and codes
3. Dashboard and instructions
4. Starting and the attempt payload
5. Answer sync (single, batch, offline queue)
6. Timer: heartbeat, pause, resume
7. Integrity events and submit
8. Results, review, rank list, objections, PDFs
9. Progress, bookmarks, wrong-question practice
10. Staff: publish / unpublish / re-evaluate
11. Marking rules, ranking, percentile
12. Background jobs and contracts for other areas

## 1. Concepts

* **Server time is the only time.** Every response that matters has `server_now` and `remaining_seconds`. Client timestamps are never
  accepted. The countdown shown in the browser must be re-synced from `remaining_seconds` on every response (heartbeat, answer sync,
  attempt fetch). Changing the device clock gives no extra time.
* **Questions are never sent before `POST /student/exams/:id/start`**, never to other students, never after the attempt is finished,
  and never while it is paused. Answer keys and solutions are never part of the attempt payload.
* **One attempt per student per exam.** Starting again while an attempt is open returns the same attempt (`resumed: true`), so the Start
  button is also the "resume after a crash" path. A second attempt exists only when staff granted a retest (see section 12).
* **Attempt `status`**: `in_progress`, `paused` (pause timer mode only), `submitted` (the student pressed Submit), `auto_submitted`
  (time up, hard end, too many violations or staff force submit). `submit_reason` is `student | timeout | hard_end | violations | forced`.
* **Palette statuses** (`response.status`): `not_visited` (white), `not_answered` (red, visited), `answered` (green),
  `marked` (purple, marked without an answer), `answered_marked` (purple with tick). Only `answered` and, when
  `exam.count_marked_answered`, `answered_marked` count in the marking.
* **End time of an attempt** = `min(started_at + duration + extra, hard end)`. Extra = the student's `extra_time_percent` of the duration
  plus the compensatory minutes staff gave. Example (window 14:00-15:00, 60 min, hard login 14:30, hard end 15:15):
  start 14:00 ends 15:00, start 14:10 ends 15:10, start 14:20 ends 15:15 (cut), start 14:35 is refused with `login_closed`.
* **Timer modes** (`exam.timer_mode`): `continuous` keeps running while the student is away. `pause` stops the clock as of the last
  heartbeat when no heartbeat arrived for `heartbeat_timeout_seconds` (detected lazily on the next request and by the sweeper), or when
  the browser sends `POST .../pause`. The student must press Resume (`POST .../resume`) to restart it. Even then the attempt can never run
  past the hard end. `max_pauses` / `max_paused_seconds`, once used up, turn the exam into continuous mode for that student.

## 2. Errors

`{ "errors": ["message"] }` plus HTTP status. Exam rule violations (`403`) carry a machine readable `code`:

`POST /api/v1/student/exams/1281/start` with body

```json
{
  "accepted_instructions": true
}
```

Response -> status 403

```json
{
  "errors": [
    "The time to start this exam is over."
  ],
  "code": "login_closed"
}
```

| Status | When |
|---|---|
| 401 | missing/expired token |
| 403 | wrong role, or `code` below |
| 404 | not your attempt/exam/result (other students' records are always "not found"), or unknown question |
| 409 | duplicate objection |
| 422 | bad input (answer shape, unknown option, missing `accepted_instructions`, bad filter ...) |

| `code` | Meaning |
|---|---|
| `exam_cancelled`, `exam_not_published`, `exam_not_scheduled` | the exam cannot be started |
| `not_on_roster` | student is not assigned to the exam |
| `not_started_yet` | before the window start (also for the student's own override) |
| `login_closed` | after the hard login time |
| `exam_ended` | nothing would be left of the exam |
| `already_attempted` | the student already submitted and has no retest |
| `exam_has_no_questions` | misconfigured exam |
| `attempt_finished` | the attempt is submitted/auto-submitted (also returned when the timer ran out during the request) |
| `attempt_paused` | pause mode: the timer is stopped, call `resume` first |
| `navigation_not_allowed` | sequential navigation: jump ahead or back when back is disallowed |
| `part_locked`, `part_time_over`, `part_closed` | part-wise timing / fixed part switching |
| `early_submit_not_allowed` | submit before the allowed time |
| `results_not_published`, `result_pending` | results not visible yet / still being calculated |
| `rank_list_hidden`, `answers_hidden` | the exam's visibility settings forbid it |
| `objections_disabled`, `objection_deadline_passed` | objection rules |
| `question_not_available` | bookmark of a question from an exam without published results |

## 3. Dashboard and instructions

### GET /student/exams
Roster exams grouped in `live` (window open and the student can start or resume; the demo exam is always here), `upcoming`
(window not open yet) and `completed` (finished, timed out, absent, cancelled). No exam content. `can_start_reason` is `{code, message}`
when `can_start` is false (codes as in section 2). `attempt_status`: `not_started | in_progress | paused | submitted | auto_submitted | absent`.
`result_status`: `awaiting | published | null`. `result` (score/max_score, plus rank and percentile when the exam's visibility allows)
appears only after publication. Times are the student's own (overrides applied).

`GET /api/v1/student/exams` -> status 200

```json
{
  "data": {
    "live": [
      {
        "id": 1261,
        "title": "NEET Mock 12",
        "description": null,
        "category": "custom",
        "is_demo": false,
        "subjects": [
          "Physics",
          "Chemistry"
        ],
        "duration_minutes": 60,
        "total_marks": 20.0,
        "total_questions": 5,
        "window_start_at": "2026-11-02T14:00:00+05:30",
        "window_end_at": "2026-11-02T15:00:00+05:30",
        "hard_login_at": "2026-11-02T14:30:00+05:30",
        "hard_end_at": "2026-11-02T15:15:00+05:30",
        "phase": "open",
        "can_start": true,
        "can_start_reason": null,
        "can_resume": false,
        "attempt_id": null,
        "attempt_status": "not_started",
        "result_status": null,
        "result": null,
        "seconds_until_start": 0,
        "server_now": "2026-11-02T14:10:00+05:30"
      }
    ],
    "upcoming": [],
    "completed": [],
    "server_now": "2026-11-02T14:10:00+05:30"
  }
}
```

### GET /student/exams/:id
Instructions page data: everything in the list payload plus `instructions`, `practice_only` (demo exam), `marking_scheme`, `palette_legend`,
`navigation`, `timer`, `parts` (per-part question count, marks, negative marks and, with part-wise timing, minutes), `calculator`,
`scratchpad`, `proctoring` flags and `my_schedule`: when the exam would end if the student started now (`ends_at`), `actual_minutes`,
`extra_minutes` and, if the hard end cuts the exam, `shortened: true` with `shortened_minutes` (show a warning).
`404` when the student is not on the roster (demo exams excepted).

`GET /api/v1/student/exams/1272` -> status 200

```json
{
  "data": {
    "id": 1272,
    "title": "NEET Mock 12",
    "description": null,
    "category": "custom",
    "is_demo": false,
    "subjects": [
      "Physics",
      "Chemistry"
    ],
    "duration_minutes": 60,
    "total_marks": 20.0,
    "total_questions": 5,
    "window_start_at": "2026-11-02T14:00:00+05:30",
    "window_end_at": "2026-11-02T15:00:00+05:30",
    "hard_login_at": "2026-11-02T14:30:00+05:30",
    "hard_end_at": "2026-11-02T15:15:00+05:30",
    "phase": "open",
    "can_start": true,
    "can_start_reason": null,
    "can_resume": false,
    "attempt_id": null,
    "attempt_status": "not_started",
    "result_status": null,
    "result": null,
    "seconds_until_start": 0,
    "server_now": "2026-11-02T14:00:00+05:30",
    "instructions": "Read carefully.",
    "practice_only": false,
    "marking_scheme": {
      "marks_per_question": 1.0,
      "negative_marking": true,
      "negative_marks": 1.0,
      "multiple_scheme": "all_or_nothing",
      "numerical_negative": false,
      "count_marked_answered": true,
      "multiple_partial_rule": null
    },
    "palette_legend": [
      {
        "status": "not_visited",
        "label": "Not visited",
        "counted": false,
        "color": "white"
      },
      {
        "status": "not_answered",
        "label": "Visited, not answered",
        "counted": false,
        "color": "red"
      },
      {
        "status": "answered",
        "label": "Answered and saved",
        "counted": true,
        "color": "green"
      },
      "... (2 more)"
    ],
    "navigation": {
      "navigation": "free",
      "allow_back": true,
      "early_submit": "allowed",
      "early_submit_after_minutes": null,
      "part_wise_timing": false,
      "part_switching": "free",
      "shuffle_questions": false,
      "shuffle_options": false
    },
    "timer": {
      "mode": "continuous",
      "heartbeat_timeout_seconds": 30,
      "max_pauses": null,
      "max_paused_seconds": null
    },
    "parts": [
      {
        "id": 1768,
        "name": "Physics",
        "subject": "Physics",
        "question_count": 3,
        "duration_minutes": null,
        "marks": [
          4.0
        ],
        "negative_marks": [
          1.0
        ]
      },
      {
        "id": 1769,
        "name": "Chemistry",
        "subject": "Chemistry",
        "question_count": 2,
        "duration_minutes": null,
        "marks": [
          4.0
        ],
        "negative_marks": [
          1.0
        ]
      }
    ],
    "calculator": "basic",
    "scratchpad": true,
    "proctoring": {
      "fullscreen_required": true,
      "tab_switch_limit": null,
      "auto_submit_on_violations": false,
      "watermark": true
    },
    "my_schedule": {
      "starts_at": "2026-11-02T14:00:00+05:30",
      "ends_at": "2026-11-02T15:00:00+05:30",
      "duration_minutes": 60,
      "extra_minutes": 0.0,
      "full_minutes": 60.0,
      "actual_minutes": 60.0,
      "shortened": false,
      "shortened_minutes": 0
    }
  }
}
```

## 4. Start and attempt payload

### POST /student/exams/:id/start
Body `{ "accepted_instructions": true }` (required). `201` for a new attempt, `200` with `"resumed": true` when an open attempt exists.
Returns the attempt payload (below). The first question counts as visited.

`POST /api/v1/student/exams/1278/start` with body

```json
{
  "accepted_instructions": true
}
```

Response -> status 201

```json
{
  "data": {
    "id": 1700,
    "exam_id": 1278,
    "attempt_number": 1,
    "status": "in_progress",
    "started_at": "2026-11-02T14:10:00+05:30",
    "effective_end_at": "2026-11-02T15:10:00+05:30",
    "submitted_at": null,
    "submit_reason": null,
    "remaining_seconds": 3600,
    "server_now": "2026-11-02T14:10:00+05:30",
    "hard_end_at": "2026-11-02T15:15:00+05:30",
    "paused": {
      "is_paused": false,
      "paused_at": null,
      "can_resume": false,
      "pause_count": 0,
      "total_paused_seconds": 0,
      "max_pauses": null,
      "max_paused_seconds": null,
      "pausing_allowed": false
    },
    "exam": {
      "id": 1278,
      "title": "NEET Mock 12",
      "is_demo": false,
      "duration_minutes": 60,
      "total_marks": 20.0,
      "total_questions": 5,
      "navigation": "free",
      "allow_back": true,
      "early_submit": "allowed",
      "early_submit_after_minutes": null,
      "can_submit_now": true,
      "submit_allowed_at": null,
      "part_wise_timing": false,
      "part_switching": "free",
      "timer_mode": "continuous",
      "heartbeat_timeout_seconds": 30,
      "heartbeat_interval_seconds": 10,
      "warning_thresholds_seconds": [
        600,
        300
      ],
      "count_marked_answered": true,
      "calculator": "basic",
      "scratchpad": true,
      "fullscreen_required": true,
      "tab_switch_limit": null,
      "auto_submit_on_violations": false,
      "watermark": true
    },
    "student": {
      "name": "Engine Student 189",
      "roll_number": "R3573"
    },
    "parts": [
      {
        "id": 1779,
        "name": "Physics",
        "position": 1,
        "subject_id": 6010,
        "question_count": 3,
        "question_ids": [
          5268,
          5269,
          5270
        ],
        "duration_minutes": null,
        "status": "open",
        "remaining_seconds": null
      },
      {
        "id": 1780,
        "name": "Chemistry",
        "position": 2,
        "subject_id": 6011,
        "question_count": 2,
        "question_ids": [
          5271,
          5272
        ],
        "duration_minutes": null,
        "status": "open",
        "remaining_seconds": null
      }
    ],
    "current_exam_question_id": 5268,
    "palette": {
      "overall": {
        "not_visited": 4,
        "not_answered": 1,
        "answered": 0,
        "marked": 0,
        "answered_marked": 0
      },
      "parts": [
        {
          "part_id": 1779,
          "counts": {
            "not_visited": 2,
            "not_answered": 1,
            "answered": 0,
            "marked": 0,
            "answered_marked": 0
          }
        },
        {
          "part_id": 1780,
          "counts": {
            "not_visited": 2,
            "not_answered": 0,
            "answered": 0,
            "marked": 0,
            "answered_marked": 0
          }
        }
      ]
    },
    "violations": {
      "count": 0,
      "limit": null,
      "auto_submit": false
    },
    "questions": [
      {
        "question_id": 8126,
        "question_version_id": 8137,
        "exam_question_id": 5268,
        "part_id": 1779,
        "number": 1,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "response": {
          "exam_question_id": 5268,
          "status": "not_answered",
          "selected_options": [],
          "numeric_value": null,
          "time_spent_seconds": 0,
          "client_seq": 0
        }
      },
      "... (4 more)"
    ],
    "questions_hidden": false,
    "resumed": false
  }
}
```

### GET /student/attempts/:id
Same payload any time (also used after a refresh). `?question_ids=1,2` limits `questions` (parts, palette etc. are always complete).
Fields:

* `status`, `remaining_seconds`, `server_now`, `started_at`, `effective_end_at`, `hard_end_at`, `submitted_at`, `submit_reason`.
* `paused`: `is_paused`, `paused_at`, `can_resume`, `pause_count`, `total_paused_seconds`, `max_pauses`, `max_paused_seconds`, `pausing_allowed`.
* `exam`: settings the screen needs: `navigation` (`free|sequential`), `allow_back`, `early_submit`, `can_submit_now`, `submit_allowed_at`,
  `part_wise_timing`, `part_switching`, `timer_mode`, `heartbeat_interval_seconds` (call heartbeat that often),
  `warning_thresholds_seconds` (`[600, 300]`), `calculator`, `scratchpad`, `fullscreen_required`, `tab_switch_limit`,
  `auto_submit_on_violations`, `watermark`.
* `student`: `name`, `roll_number` (for the watermark).
* `parts`: id, name, `question_ids` (exam_question ids in this student's order), and with part-wise timing `status`
  (`active | locked | over`) and `remaining_seconds` per part.
* `questions`: in this attempt's order (shuffled per student within each part if the exam shuffles). Each item is the
  `StudentQuestionSerializer` payload (`exam_question_id`, `number`, `answer_type`, `marks`, `negative_marks`, image/text, `options`
  with `label` = the value to send and `display_label` = the letter to show, which differs when options are shuffled) plus `response`
  (`status`, `selected_options`, `numeric_value`, `time_spent_seconds`, `client_seq`).
* `current_exam_question_id`: where to return after a resume. `palette`: counts per status overall and per part.
* `violations`: `count`, `limit`, `auto_submit`. `questions_hidden: true` and `questions: []` when the attempt is paused or finished.

`GET /api/v1/student/attempts/1665` -> status 200

```json
{
  "data": {
    "id": 1665,
    "exam_id": 1225,
    "attempt_number": 1,
    "status": "in_progress",
    "started_at": "2026-11-02T14:00:00+05:30",
    "effective_end_at": "2026-11-02T15:00:00+05:30",
    "submitted_at": null,
    "submit_reason": null,
    "remaining_seconds": 3000,
    "server_now": "2026-11-02T14:10:00+05:30",
    "hard_end_at": "2026-11-02T15:15:00+05:30",
    "paused": {
      "is_paused": false,
      "paused_at": null,
      "can_resume": false,
      "pause_count": 0,
      "total_paused_seconds": 0,
      "max_pauses": null,
      "max_paused_seconds": null,
      "pausing_allowed": false
    },
    "exam": {
      "id": 1225,
      "title": "Engine Exam 122",
      "is_demo": false,
      "duration_minutes": 60,
      "total_marks": 16.0,
      "total_questions": 4,
      "navigation": "free",
      "allow_back": true,
      "early_submit": "allowed",
      "early_submit_after_minutes": null,
      "can_submit_now": true,
      "submit_allowed_at": null,
      "part_wise_timing": false,
      "part_switching": "free",
      "timer_mode": "continuous",
      "heartbeat_timeout_seconds": 30,
      "heartbeat_interval_seconds": 10,
      "warning_thresholds_seconds": [
        600,
        300
      ],
      "count_marked_answered": true,
      "calculator": "none",
      "scratchpad": true,
      "fullscreen_required": true,
      "tab_switch_limit": null,
      "auto_submit_on_violations": false,
      "watermark": true
    },
    "student": {
      "name": "Engine Student 135",
      "roll_number": "R3464"
    },
    "parts": [
      {
        "id": 1679,
        "name": "Physics",
        "position": 1,
        "subject_id": 5690,
        "question_count": 3,
        "question_ids": [
          5048,
          5049,
          5050
        ],
        "duration_minutes": 30,
        "status": "open",
        "remaining_seconds": null
      },
      {
        "id": 1680,
        "name": "Chemistry",
        "position": 2,
        "subject_id": 5694,
        "question_count": 1,
        "question_ids": [
          5051
        ],
        "duration_minutes": 30,
        "status": "open",
        "remaining_seconds": null
      }
    ],
    "current_exam_question_id": 5048,
    "palette": {
      "overall": {
        "not_visited": 3,
        "not_answered": 1,
        "answered": 0,
        "marked": 0,
        "answered_marked": 0
      },
      "parts": [
        {
          "part_id": 1679,
          "counts": {
            "not_visited": 2,
            "not_answered": 1,
            "answered": 0,
            "marked": 0,
            "answered_marked": 0
          }
        },
        {
          "part_id": 1680,
          "counts": {
            "not_visited": 1,
            "not_answered": 0,
            "answered": 0,
            "marked": 0,
            "answered_marked": 0
          }
        }
      ]
    },
    "violations": {
      "count": 0,
      "limit": null,
      "auto_submit": false
    },
    "questions": [
      {
        "question_id": 7906,
        "question_version_id": 7917,
        "exam_question_id": 5048,
        "part_id": 1679,
        "number": 1,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 0.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "response": {
          "exam_question_id": 5048,
          "status": "not_answered",
          "selected_options": [],
          "numeric_value": null,
          "time_spent_seconds": 0,
          "client_seq": 0
        }
      },
      "... (3 more)"
    ],
    "questions_hidden": false
  }
}
```

## 5. Answer sync

### PUT /student/attempts/:attempt_id/responses/:exam_question_id
Body fields: `action` (`visit | save | clear | mark | save_and_mark`), `selected_options` (array of labels, MCQ), `numeric_value`
(numerical), `time_spent_seconds` (seconds spent on this question **since the last sync**, a delta), `client_seq` (integer, see below).

| action | result status |
|---|---|
| `visit` | `not_visited` becomes `not_answered`; otherwise unchanged |
| `save` | with a value: `answered`; without: `not_answered` (removes a mark and an answer) |
| `save_and_mark` | with a value: `answered_marked`; without: `marked` |
| `mark` | keeps the stored answer: `answered_marked` if there is one, else `marked` |
| `clear` | removes the answer: `marked` if it was marked, else `not_answered` |

Answer shape: single needs exactly one label; multiple one or more distinct labels; numerical a finite number below 1e13 in
`numeric_value`; labels must exist for the question (`A`..`F` up to `option_count`), otherwise `422`.
Always send the **original** labels (`label`), not the shuffled display letters.

`client_seq` must increase for each change you send (a single counter per attempt is fine). The server ignores an item whose
`client_seq` is not larger than the stored one for that question and answers `"applied": false` with the current stored response, so late
retries can never overwrite newer answers. Repeating the same request is safe.

Rules enforced (all `403` with a code): the attempt is finished (`attempt_finished`; the server finalizes first when time is up) or paused
(`attempt_paused`); sequential navigation (`navigation_not_allowed`: you may revisit the current question and move to the next; earlier ones
only when `allow_back`); part-wise timing (`part_locked`, `part_time_over`); fixed part switching (`part_closed`: once you moved to a later
part you cannot return).

The response also carries `remaining_seconds`, `server_now`, `status`, `current_exam_question_id` and per-part clocks, so no extra call is
needed to re-sync the timer.

`PUT /api/v1/student/attempts/1672/responses/5076` with body

```json
{
  "action": "save",
  "selected_options": [
    "B"
  ],
  "time_spent_seconds": 12,
  "client_seq": 1
}
```

Response -> status 200

```json
{
  "data": {
    "applied": true,
    "response": {
      "exam_question_id": 5076,
      "status": "answered",
      "selected_options": [
        "B"
      ],
      "numeric_value": null,
      "time_spent_seconds": 12,
      "client_seq": 1
    },
    "remaining_seconds": 3420,
    "server_now": "2026-11-02T14:03:00+05:30",
    "status": "in_progress",
    "current_exam_question_id": 5076,
    "parts": [],
    "attempt_status": "in_progress"
  }
}
```

`PUT /api/v1/student/attempts/1675/responses/5088` with body

```json
{
  "action": "save",
  "selected_options": [
    "A",
    "B"
  ],
  "client_seq": 1
}
```

Response -> status 422

```json
{
  "errors": [
    "Choose exactly one option for a single-correct question."
  ]
}
```

### PUT /student/attempts/:attempt_id/responses  (offline queue flush)
Body `{ "items": [ {exam_question_id, action, selected_options, numeric_value, time_spent_seconds, client_seq}, ... ] }`, at most 200.
Items are applied in `client_seq` order. Each item gets its own entry in `results`: `applied: true/false`, the stored `response`, or
`error: {code, message}` (the other items still apply). Whole-request errors (`attempt_paused`, `attempt_finished`, ...) fail the call.
Client guidance: keep every change in a local queue with its `client_seq`; send, on success drop it; on network failure retry (same
`client_seq`); after `attempt_paused` show the Resume screen and flush after resuming; show "Saved / Saving... / Offline - will sync".

`PUT /api/v1/student/attempts/1681/responses` with body

```json
{
  "items": [
    {
      "exam_question_id": 5115,
      "action": "save",
      "selected_options": [
        "C"
      ],
      "client_seq": 2
    },
    {
      "exam_question_id": 5115,
      "action": "save",
      "selected_options": [
        "B"
      ],
      "client_seq": 1
    },
    {
      "exam_question_id": 5116,
      "action": "save",
      "selected_options": [
        "Z"
      ],
      "client_seq": 3
    }
  ]
}
```

Response -> status 200

```json
{
  "data": {
    "results": [
      {
        "exam_question_id": 5115,
        "client_seq": 1,
        "applied": true,
        "response": {
          "exam_question_id": 5115,
          "status": "answered",
          "selected_options": [
            "C"
          ],
          "numeric_value": null,
          "time_spent_seconds": 0,
          "client_seq": 2
        }
      },
      {
        "exam_question_id": 5115,
        "client_seq": 2,
        "applied": true,
        "response": {
          "exam_question_id": 5115,
          "status": "answered",
          "selected_options": [
            "C"
          ],
          "numeric_value": null,
          "time_spent_seconds": 0,
          "client_seq": 2
        }
      },
      {
        "exam_question_id": 5116,
        "client_seq": 3,
        "applied": false,
        "error": {
          "code": "invalid_answer",
          "message": "Unknown option(s): Z"
        }
      }
    ],
    "remaining_seconds": 3120,
    "server_now": "2026-11-02T14:08:00+05:30",
    "status": "in_progress",
    "current_exam_question_id": 5115,
    "parts": [],
    "attempt_status": "in_progress"
  }
}
```

## 6. Timer

### POST /student/attempts/:id/heartbeat
Call every `exam.heartbeat_interval_seconds`. Returns the light state (also used by pause, events and submit): `status`,
`remaining_seconds`, `server_now`, `effective_end_at`, `can_submit_now`, `violation_count`, `parts` (per-part clocks when part-wise).
A heartbeat never resumes a paused attempt. If `status` is `auto_submitted`, the time ran out: show the "submitted" screen.

`POST /api/v1/student/attempts/1683/heartbeat` -> status 200

```json
{
  "data": {
    "id": 1683,
    "status": "in_progress",
    "remaining_seconds": 3580,
    "server_now": "2026-11-02T14:00:20+05:30",
    "effective_end_at": "2026-11-02T15:00:00+05:30",
    "submitted_at": null,
    "submit_reason": null,
    "current_exam_question_id": 5123,
    "can_submit_now": true,
    "violation_count": 0,
    "parts": []
  }
}
```

### POST /student/attempts/:id/pause
Pause mode only (no-op `pause_applied: false` in continuous mode or once the pause limits are used up). Intended for
`navigator.sendBeacon` when the tab closes: the beacon cannot set headers, so send the token in a `text/plain` body, either
`{"token":"<bearer token>"}` or `token=<token>`, or as `?token=`. Returns the light state with `pause_applied`. The clock stops at that moment.

### POST /student/attempts/:id/resume
When paused: restarts the clock. `effective_end_at` moves out by the paused time, but never beyond the hard end (and the remaining
`max_paused_seconds` allowance). `resume` in the response says what happened: `paused_seconds`, `credited_seconds`, `time_cut_seconds`,
`time_cut` (warn the student when true). In continuous mode, or when the attempt is running, it just returns the attempt with
`resume.resumed: false` (student re-entering). A finished attempt is returned as is. Returns the full attempt payload.
Resuming (or any attempt call) from a new login moves the attempt to the new session.

`POST /api/v1/student/attempts/1684/resume` -> status 200

```json
{
  "data": {
    "id": 1684,
    "exam_id": 1245,
    "attempt_number": 1,
    "status": "in_progress",
    "started_at": "2026-11-02T14:00:00+05:30",
    "effective_end_at": "2026-11-02T15:12:00+05:30",
    "submitted_at": null,
    "submit_reason": null,
    "remaining_seconds": 3600,
    "server_now": "2026-11-02T14:12:00+05:30",
    "hard_end_at": "2026-11-02T15:15:00+05:30",
    "paused": {
      "is_paused": false,
      "paused_at": null,
      "can_resume": false,
      "pause_count": 1,
      "total_paused_seconds": 720,
      "max_pauses": null,
      "max_paused_seconds": null,
      "pausing_allowed": true
    },
    "exam": {
      "id": 1245,
      "title": "Engine Exam 142",
      "is_demo": false,
      "duration_minutes": 60,
      "total_marks": 16.0,
      "total_questions": 4,
      "navigation": "free",
      "allow_back": true,
      "early_submit": "allowed",
      "early_submit_after_minutes": null,
      "can_submit_now": true,
      "submit_allowed_at": null,
      "part_wise_timing": false,
      "part_switching": "free",
      "timer_mode": "pause",
      "heartbeat_timeout_seconds": 30,
      "heartbeat_interval_seconds": 10,
      "warning_thresholds_seconds": [
        600,
        300
      ],
      "count_marked_answered": true,
      "calculator": "none",
      "scratchpad": true,
      "fullscreen_required": true,
      "tab_switch_limit": null,
      "auto_submit_on_violations": false,
      "watermark": true
    },
    "student": {
      "name": "Engine Student 156",
      "roll_number": "R3506"
    },
    "parts": [
      {
        "id": 1718,
        "name": "Physics",
        "position": 1,
        "subject_id": 5808,
        "question_count": 3,
        "question_ids": [
          5127,
          5128,
          5129
        ],
        "duration_minutes": 30,
        "status": "open",
        "remaining_seconds": null
      },
      {
        "id": 1719,
        "name": "Chemistry",
        "position": 2,
        "subject_id": 5812,
        "question_count": 1,
        "question_ids": [
          5130
        ],
        "duration_minutes": 30,
        "status": "open",
        "remaining_seconds": null
      }
    ],
    "current_exam_question_id": 5127,
    "palette": {
      "overall": {
        "not_visited": 3,
        "not_answered": 1,
        "answered": 0,
        "marked": 0,
        "answered_marked": 0
      },
      "parts": [
        {
          "part_id": 1718,
          "counts": {
            "not_visited": 2,
            "not_answered": 1,
            "answered": 0,
            "marked": 0,
            "answered_marked": 0
          }
        },
        {
          "part_id": 1719,
          "counts": {
            "not_visited": 1,
            "not_answered": 0,
            "answered": 0,
            "marked": 0,
            "answered_marked": 0
          }
        }
      ]
    },
    "violations": {
      "count": 0,
      "limit": null,
      "auto_submit": false
    },
    "questions": [
      {
        "question_id": 7985,
        "question_version_id": 7996,
        "exam_question_id": 5127,
        "part_id": 1718,
        "number": 1,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 0.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "response": {
          "exam_question_id": 5127,
          "status": "not_answered",
          "selected_options": [],
          "numeric_value": null,
          "time_spent_seconds": 0,
          "client_seq": 0
        }
      },
      "... (3 more)"
    ],
    "questions_hidden": false,
    "resume": {
      "resumed": true,
      "paused_seconds": 720,
      "credited_seconds": 720,
      "time_cut_seconds": 0,
      "time_cut": false
    }
  }
}
```

## 7. Integrity events and submit

### POST /student/attempts/:id/events
Body `{ "kind": "...", "data": {} }`. `kind` is one of `fullscreen_exit, fullscreen_enter, tab_switch, window_blur, copy_attempt,
paste_attempt, context_menu, print_attempt, network_offline, network_online, devtools_open` (else `422`). `data` is stored (at most 20
keys, values cut to 200 characters). `tab_switch` and, when `fullscreen_required`, `fullscreen_exit` count as violations. When
`exam.auto_submit_on_violations` and `violation_count` reaches `tab_switch_limit`, the attempt is auto-submitted with reason `violations`
(`auto_submitted: true`). Events on a finished or paused attempt are ignored (`recorded: false`, status `200`).

`POST /api/v1/student/attempts/1689/events` with body

```json
{
  "kind": "tab_switch",
  "data": {
    "hidden_ms": 3000
  }
}
```

Response -> status 200

```json
{
  "data": {
    "id": 1689,
    "status": "in_progress",
    "remaining_seconds": 3300,
    "server_now": "2026-11-02T14:05:00+05:30",
    "effective_end_at": "2026-11-02T15:00:00+05:30",
    "submitted_at": null,
    "submit_reason": null,
    "current_exam_question_id": 5147,
    "can_submit_now": true,
    "violation_count": 1,
    "parts": [],
    "recorded": true,
    "counted": true,
    "violation_limit": 2,
    "auto_submitted": false
  }
}
```

### POST /student/attempts/:id/submit
Idempotent. `early_submit`: `allowed` always; `not_allowed` refused with `early_submit_not_allowed` until time runs out (the server
auto-submits then); `after_minutes` allowed after `early_submit_after_minutes` of used exam time. The confirmation summary
(answered / not answered / marked / not visited per part) is built client side from the `palette`. Evaluation runs in the background.

`POST /api/v1/student/attempts/1695/submit` -> status 200

```json
{
  "data": {
    "id": 1695,
    "status": "submitted",
    "remaining_seconds": 0,
    "server_now": "2026-11-02T14:20:00+05:30",
    "effective_end_at": "2026-11-02T15:00:00+05:30",
    "submitted_at": "2026-11-02T14:20:00+05:30",
    "submit_reason": "student",
    "current_exam_question_id": 5171,
    "can_submit_now": false,
    "violation_count": 0,
    "parts": []
  }
}
```

## 8. Results

Nothing is visible before `exam.results_published_at` (scheduled, immediate or manual publishing). Afterwards the exam's
`result_visibility` decides: `own` (marks only), `own_rank` (+ rank and percentile + comparison), `full_list` (+ rank list).
Before publication all result endpoints answer `403 results_not_published`; students who did not take the exam get `404`.

### GET /student/results
All the student's results (latest attempt per exam). Before publication `result_status` is `awaiting` and the numbers are `null`.

`GET /api/v1/student/results` -> status 200

```json
{
  "data": [
    {
      "exam_id": 1286,
      "title": "Engine Exam 160",
      "category": "custom",
      "date": "2026-11-02T14:00:00+05:30",
      "attempt_id": 1708,
      "attempt_status": "submitted",
      "submitted_at": "2026-11-02T14:35:00+05:30",
      "result_status": "published",
      "results_published_at": "2026-11-02T17:00:00+05:30",
      "score": 7.0,
      "max_score": 16.0,
      "percentage": 43.75,
      "rank": 2,
      "percentile": 0.0
    }
  ]
}
```

### GET /student/results/:exam_id
`rank`, `percentile` and `comparison` (topper score, batch/overall average, per part/section/chapter/topic batch averages) are present
only for `own_rank` and `full_list`. `breakdown` has `parts`, `sections`, `chapters`, `topics`; each entry has `id, name, questions,
correct, wrong, partial, unattempted, dropped, score, max_score, accuracy, avg_time_seconds` (topics also `chapter_id`).
`question_times` is the per-question time list for the chart. `downloads` are the PDF paths (`response_sheet_pdf` is `null` when
the exam shows neither answers nor solutions).

`GET /api/v1/student/results/1289` -> status 200

```json
{
  "data": {
    "exam": {
      "id": 1289,
      "title": "Engine Exam 163",
      "category": "custom",
      "total_questions": 4,
      "total_marks": 16.0,
      "duration_minutes": 60,
      "date": "2026-11-02T14:00:00+05:30",
      "results_published_at": "2026-11-02T17:00:00+05:30"
    },
    "attempt": {
      "id": 1714,
      "attempt_number": 1,
      "status": "submitted",
      "submit_reason": "student",
      "started_at": "2026-11-02T14:05:00+05:30",
      "submitted_at": "2026-11-02T14:35:00+05:30"
    },
    "score": 7.0,
    "max_score": 16.0,
    "percentage": 43.75,
    "accuracy": 66.67,
    "correct_count": 2,
    "wrong_count": 1,
    "partial_count": 0,
    "unattempted_count": 1,
    "time_taken_seconds": 1800,
    "evaluated_at": "2026-11-02T14:35:00+05:30",
    "visibility": "own_rank",
    "breakdown": {
      "parts": [
        {
          "id": 1795,
          "name": "Physics",
          "score": 7.0,
          "wrong": 1,
          "correct": 2,
          "dropped": 0,
          "partial": 0,
          "accuracy": 66.67,
          "max_score": 16.0,
          "questions": 4,
          "unattempted": 1,
          "avg_time_seconds": 30.0
        }
      ],
      "topics": [
        {
          "id": 4599,
          "name": "Topic 731",
          "score": 7.0,
          "wrong": 1,
          "correct": 2,
          "dropped": 0,
          "partial": 0,
          "accuracy": 66.67,
          "max_score": 16.0,
          "questions": 4,
          "chapter_id": 4501,
          "unattempted": 1,
          "avg_time_seconds": 30.0
        }
      ],
      "chapters": [
        {
          "id": 4501,
          "name": "Chapter 731",
          "score": 7.0,
          "wrong": 1,
          "correct": 2,
          "dropped": 0,
          "partial": 0,
          "accuracy": 66.67,
          "max_score": 16.0,
          "questions": 4,
          "unattempted": 1,
          "avg_time_seconds": 30.0
        }
      ],
      "sections": [
        {
          "id": 10324,
          "name": "Section 731",
          "score": 7.0,
          "wrong": 1,
          "correct": 2,
          "dropped": 0,
          "partial": 0,
          "accuracy": 66.67,
          "max_score": 16.0,
          "questions": 4,
          "unattempted": 1,
          "avg_time_seconds": 30.0
        }
      ]
    },
    "question_times": [
      {
        "number": 1,
        "exam_question_id": 5317,
        "part_id": 1795,
        "time_spent_seconds": 30,
        "outcome": "correct",
        "marks_awarded": 4.0
      },
      {
        "number": 2,
        "exam_question_id": 5318,
        "part_id": 1795,
        "time_spent_seconds": 30,
        "outcome": "wrong",
        "marks_awarded": -1.0
      },
      "... (2 more)"
    ],
    "review": {
      "show_answers": true,
      "show_solutions": true
    },
    "objections": {
      "allowed": true,
      "deadline_at": "2026-11-05T23:00:00+05:30",
      "open": true
    },
    "downloads": {
      "scorecard_pdf": "/api/v1/student/results/1289/scorecard.pdf",
      "summary_pdf": "/api/v1/student/results/1289/summary.pdf",
      "response_sheet_pdf": "/api/v1/student/results/1289/response_sheet.pdf"
    },
    "rank": {
      "overall": 2,
      "location": 2,
      "batch": 2,
      "overall_total": 2,
      "location_total": 2,
      "batch_total": 2
    },
    "percentile": 0.0,
    "comparison": {
      "topper_score": 8.0,
      "overall_average": 7.5,
      "batch_average": 7.5,
      "breakdown_batch_average": {
        "parts": {
          "1795": {
            "avg_score": 7.5,
            "avg_accuracy": 83.34
          }
        },
        "sections": {
          "10324": {
            "avg_score": 7.5,
            "avg_accuracy": 83.34
          }
        },
        "chapters": {
          "4501": {
            "avg_score": 7.5,
            "avg_accuracy": 83.34
          }
        },
        "topics": {
          "4599": {
            "avg_score": 7.5,
            "avg_accuracy": 83.34
          }
        }
      }
    }
  }
}
```

### GET /student/results/:exam_id/review?filter=all|correct|wrong|partial|skipped|marked&page=&per_page=
Paginated (`meta`), in the order the student saw the questions. `question` is the question payload; it contains the key
(`correct_options`, ...) only when `exam.show_answers` and the solution (`solution_text`, `solution_image_url`) only when
`exam.show_solutions`. `correct_answer` likewise only with `show_answers`. `objection` is the student's objection for that question or null.
`skipped` = unattempted (including marked without an answer); `wrong` excludes partial credit (use `partial`).

`GET /api/v1/student/results/1295/review` -> status 200

```json
{
  "data": [
    {
      "number": 1,
      "exam_question_id": 5340,
      "part_id": 1801,
      "question": {
        "question_id": 8198,
        "question_version_id": 8209,
        "exam_question_id": 5340,
        "part_id": 1801,
        "number": 1,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": "Because.",
        "solution_image_url": null
      },
      "your_answer": {
        "selected_options": [
          "A"
        ],
        "numeric_value": null
      },
      "status": "answered",
      "outcome": "correct",
      "marks_awarded": 4.0,
      "max_marks": 4.0,
      "time_spent_seconds": 30,
      "dropped_mode": "none",
      "objection": null,
      "correct_answer": {
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      }
    },
    {
      "number": 2,
      "exam_question_id": 5341,
      "part_id": 1801,
      "question": {
        "question_id": 8199,
        "question_version_id": 8210,
        "exam_question_id": 5341,
        "part_id": 1801,
        "number": 2,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "correct_options": [
          "B"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": "Because.",
        "solution_image_url": null
      },
      "your_answer": {
        "selected_options": [
          "C"
        ],
        "numeric_value": null
      },
      "status": "answered",
      "outcome": "wrong",
      "marks_awarded": -1.0,
      "max_marks": 4.0,
      "time_spent_seconds": 30,
      "dropped_mode": "none",
      "objection": null,
      "correct_answer": {
        "correct_options": [
          "B"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      }
    },
    "... (2 more)"
  ],
  "meta": {
    "page": 1,
    "per_page": 20,
    "total": 4,
    "pages": 1,
    "filter": "all"
  }
}
```

### GET /student/results/:exam_id/rank_list
Only for `result_visibility: full_list` (else `403 rank_list_hidden`). Paginated; only students assigned to the exam, with names; `is_me`.

`GET /api/v1/student/results/1301/rank_list` -> status 200

```json
{
  "data": [
    {
      "rank": 1,
      "student_id": 3640,
      "name": "Engine Student 232",
      "roll_number": "R3640",
      "batch": "Batch 206",
      "score": 8.0,
      "max_score": 16.0,
      "percentile": 50.0,
      "accuracy": 100.0,
      "time_taken_seconds": 1800,
      "is_me": false
    },
    {
      "rank": 2,
      "student_id": 3639,
      "name": "Engine Student 231",
      "roll_number": "R3639",
      "batch": "Batch 206",
      "score": 7.0,
      "max_score": 16.0,
      "percentile": 0.0,
      "accuracy": 66.67,
      "time_taken_seconds": 1800,
      "is_me": true
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 20,
    "total": 2,
    "pages": 1
  }
}
```

### POST /student/results/:exam_id/objections
Body `{ "exam_question_id": 1, "reason": "..." }` (reason up to 2000 characters). Only when `allow_objections`, results published and before
`objection_deadline_at` (no deadline when null); one objection per question (`409` on a second); the question must be in the student's
attempt. Admin and the exam's creator get an in-app `objection_raised` notification.

`POST /api/v1/student/results/1303/objections` with body

```json
{
  "exam_question_id": 5372,
  "reason": "The key is wrong"
}
```

Response -> status 201

```json
{
  "data": {
    "id": 14,
    "exam_question_id": 5372,
    "status": "pending",
    "reason": "The key is wrong",
    "created_at": "2026-11-02T18:00:00+05:30"
  }
}
```

### PDFs (send the Bearer header and save the response as a file)
* `GET /student/results/:exam_id/scorecard.pdf`: student and exam details, score, accuracy, rank (when visible), part-wise table.
* `GET /student/results/:exam_id/summary.pdf`: the scorecard plus drawn bar charts of section/chapter/topic accuracy and weak areas (< 50 %).
* `GET /student/results/:exam_id/response_sheet.pdf`: every question with your answer, the correct answer (if `show_answers`), marks and
  the solution (if `show_solutions`); `403 answers_hidden` when neither is allowed.

Responses are `application/pdf` with `Content-Disposition: attachment`.

## 9. Progress and practice

### GET /student/progress
`exams`: score % and percentile (own_rank/full_list only) per published exam, oldest first, with the batch average % when comparison is
allowed. `weak_topics`: topics with accuracy below 50 % over the last 5 published exams, weakest first.

`GET /api/v1/student/progress` -> status 200

```json
{
  "data": {
    "exams": [
      {
        "exam_id": 1317,
        "title": "Engine Exam 191",
        "date": "2026-11-02T14:00:00+05:30",
        "score": 2.0,
        "max_score": 12.0,
        "percentage": 16.67,
        "percentile": 0.0,
        "batch_average_percentage": 16.67
      }
    ],
    "weak_topics": [
      {
        "topic_id": 4634,
        "name": "Tissues",
        "chapter_id": 4536,
        "attempted": 2,
        "correct": 0,
        "accuracy": 0.0
      }
    ]
  }
}
```

### Bookmarks
* `GET /student/bookmarks`: paginated, newest first. `question` is `null` when the exam's results are no longer published.
* `POST /student/bookmarks` body `{ question_id, exam_id?, note? }`: only questions from exams with published results the student took
  (`403 question_not_available` otherwise). Idempotent: an existing bookmark is updated (`200`), a new one returns `201`.
* `DELETE /student/bookmarks/:id` -> `204`.

`POST /api/v1/student/bookmarks` with body

```json
{
  "question_id": 8292,
  "note": "revise"
}
```

Response -> status 201

```json
{
  "data": {
    "id": 13,
    "question_id": 8292,
    "exam_id": 1320,
    "exam_title": "Engine Exam 194",
    "note": "revise",
    "created_at": "2026-11-02T18:00:00+05:30",
    "question": {
      "question_id": 8292,
      "question_version_id": 8303,
      "exam_question_id": 5434,
      "part_id": 1826,
      "number": null,
      "answer_type": "single",
      "difficulty": "medium",
      "marks": 4.0,
      "negative_marks": 1.0,
      "display_mode": "image",
      "question_text": null,
      "question_image_url": null,
      "reference_image_urls": [],
      "option_mode": "in_image",
      "option_count": 4,
      "options": [
        {
          "label": "A",
          "display_label": "A"
        },
        {
          "label": "B",
          "display_label": "B"
        },
        {
          "label": "C",
          "display_label": "C"
        },
        "... (1 more)"
      ],
      "correct_options": [
        "A"
      ],
      "numeric_answer": null,
      "numeric_min": null,
      "numeric_max": null,
      "solution_text": "Because.",
      "solution_image_url": null
    }
  }
}
```

`GET /api/v1/student/bookmarks` -> status 200

```json
{
  "data": [
    {
      "id": 13,
      "question_id": 8292,
      "exam_id": 1320,
      "exam_title": "Engine Exam 194",
      "note": "again",
      "created_at": "2026-11-02T18:00:00+05:30",
      "question": {
        "question_id": 8292,
        "question_version_id": 8303,
        "exam_question_id": 5434,
        "part_id": 1826,
        "number": null,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": "Because.",
        "solution_image_url": null
      }
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 50,
    "total": 1,
    "pages": 1
  }
}
```

### GET /student/practice/wrong_questions?subject_id=&topic_id=&page=
Questions answered wrong or partly right in exams with published results. Same item shape as the review (answer and solution only when
the exam allows it) plus `exam`, `subject_id`, `topic_id`. Untimed and never ranked.

`GET /api/v1/student/practice/wrong_questions` -> status 200

```json
{
  "data": [
    {
      "number": 1,
      "exam_question_id": 5449,
      "part_id": 1831,
      "question": {
        "question_id": 8307,
        "question_version_id": 8318,
        "exam_question_id": 5449,
        "part_id": 1831,
        "number": 1,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": "Because.",
        "solution_image_url": null
      },
      "your_answer": {
        "selected_options": [
          "B"
        ],
        "numeric_value": null
      },
      "status": "answered",
      "outcome": "wrong",
      "marks_awarded": -1.0,
      "max_marks": 4.0,
      "time_spent_seconds": 30,
      "dropped_mode": "none",
      "objection": null,
      "correct_answer": {
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      },
      "exam": {
        "id": 1325,
        "title": "Engine Exam 199"
      },
      "subject_id": 6144,
      "topic_id": 4650
    },
    {
      "number": 2,
      "exam_question_id": 5450,
      "part_id": 1831,
      "question": {
        "question_id": 8308,
        "question_version_id": 8319,
        "exam_question_id": 5450,
        "part_id": 1831,
        "number": 2,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "image",
        "question_text": null,
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          },
          {
            "label": "B",
            "display_label": "B"
          },
          {
            "label": "C",
            "display_label": "C"
          },
          "... (1 more)"
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": "Because.",
        "solution_image_url": null
      },
      "your_answer": {
        "selected_options": [
          "C"
        ],
        "numeric_value": null
      },
      "status": "answered",
      "outcome": "wrong",
      "marks_awarded": -1.0,
      "max_marks": 4.0,
      "time_spent_seconds": 30,
      "dropped_mode": "none",
      "objection": null,
      "correct_answer": {
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      },
      "exam": {
        "id": 1325,
        "title": "Engine Exam 199"
      },
      "subject_id": 6144,
      "topic_id": 4650
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 20,
    "total": 2,
    "pages": 1
  }
}
```

## 10. Staff: result publishing

Admin (any exam) or teacher (own exams). `403` otherwise.

* `POST /exams/:exam_id/results/publish`: re-evaluates and re-ranks first, sets `results_published_at`, notifies the students
  (`result_published`, in-app and email) and their parents (`parents: true`). Idempotent (`already_published: true`, nobody notified twice).
* `POST /exams/:exam_id/results/unpublish`: hides the results again and switches the exam to `manual` publishing so the scheduled
  publisher does not undo it.
* `POST /exams/:exam_id/results/reevaluate`: re-marks every finished attempt with the current keys / dropped modes and recomputes ranks.

`POST /api/v1/exams/1329/results/publish` -> status 200

```json
{
  "data": {
    "exam_id": 1329,
    "results_published": true,
    "results_published_at": "2026-11-02T18:00:00+05:30",
    "result_publish_mode": "manual",
    "results_count": 1,
    "pending_attempts": 0,
    "already_published": false,
    "notified": 1
  }
}
```

`POST /api/v1/exams/1333/results/unpublish` -> status 200

```json
{
  "data": {
    "exam_id": 1333,
    "results_published": false,
    "results_published_at": null,
    "result_publish_mode": "manual",
    "results_count": 1,
    "pending_attempts": 0
  }
}
```

`POST /api/v1/exams/1334/results/reevaluate` -> status 200

```json
{
  "data": {
    "exam_id": 1334,
    "results_published": false,
    "results_published_at": null,
    "result_publish_mode": "manual",
    "results_count": 1,
    "pending_attempts": 0,
    "evaluated": 1
  }
}
```

## 11. Marking rules, ranking

Marks per question come from the ExamQuestion (`marks`, `negative_marks`; when the question's `negative_marks` is 0 the exam-wide
`negative_marks` is used) and only apply when `exam.negative_marking`.

| Type | Rule |
|---|---|
| single | correct `+marks`; wrong `-negative`; unattempted 0. An objection may accept several keys: any of them is correct. |
| multiple, `all_or_nothing` | exactly the key set: `+marks`; anything else attempted: `-negative`. |
| multiple, `partial` (JEE Advanced style) | exactly the key set: `+marks`. Any wrong option chosen: `-negative`. Only correct options chosen, but not all: **+1 per correct option chosen, capped at `marks - 1`** (so a 4-mark question gives 1, 2 or 3; with `marks <= 1` partial credit is 0). Outcome `partial`. |
| numerical | correct if `numeric_min <= value <= numeric_max`, or `abs(value - numeric_answer) <= 0.000001`; wrong costs `-negative` only when `numerical_negative` is on. |
| not counted | `not_visited`, `not_answered`, `marked`, and `answered_marked` when `count_marked_answered` is false: unattempted, 0 marks. |
| `dropped_mode: full_marks` | every student gets full marks (outcome `dropped`), counted in `max_score`, not in correct/wrong counts. |
| `dropped_mode: excluded` | removed from score, max score and all counts (outcome `dropped`, 0 marks). |

Result: `score`, `max_score`, `correct/wrong/partial/unattempted` counts, `accuracy = correct / (correct + wrong + partial) * 100`,
`time_taken_seconds` (submit time minus start minus credited pauses), batch/location snapshot, `breakdown`.
`Question#attempt_count/correct_count` are maintained incrementally; re-evaluation backs out the previous outcome first (no double counting).

Ranks (overall, per location, per batch): score descending, then fewer wrong answers, then less time; students equal on all three share
a rank (1, 1, 3). `percentile` = share of ranked students strictly below you, `0..100`. A student's counted attempt is their latest
finished attempt with a result (a retest replaces the earlier one). Students without an attempt are absent and not ranked. Demo exams are
never evaluated or ranked.

## 12. Background jobs and contracts for other areas

* `AttemptSweeperJob` (every minute): finalizes attempts past `effective_end_at` (`timeout`) or the hard end (`hard_end`) and pauses
  attempts that lost their heartbeat (pause mode). Every request does the same lazily, so Sidekiq is never required for correctness.
* `EvaluateAttemptJob`: enqueued by the finalizer (inline in the test environment); evaluates, re-ranks (immediately for `immediate`
  exams, in tests, and after the last open attempt) and, for `immediate` exams, publishes at the first result and notifies the student.
* `ResultPublisherJob` (every minute): publishes `scheduled` exams when `result_publish_at` has passed (re-evaluates, notifies once).
* `Attempts::Clock.new(attempt, now:)`: `remaining_seconds`, `expired?` (true for finished attempts too), `paused?`, `hard_end_at`,
  `elapsed_active_seconds`, `grant_time!(minutes:, allow_past_hard_end:)` (also stores the exception on the student's ExamStudent row).
* `Attempts::Finalizer.call(attempt:, reason:, ip: nil, user_agent: nil, now:)`: idempotent; reasons `student | timeout | hard_end |
  forced | violations`; everything but `student` becomes `auto_submitted`.
* `Attempts::Refresh.call(attempt:)`, `Attempts::Pause`, `Attempts::Resume`, `Attempts::Start`, `Attempts::Submit`: the building blocks used above.
* `Evaluation::EvaluateAttempt.call(attempt:, bump_version: false)`, `Evaluation::ReevaluateExam.call(exam:)` (bumps
  `evaluation_version`, then ranks), `Evaluation::RankExam.call(exam:)`, `Evaluation::Scorer`.
* `Results::Publish`, `Results::Unpublish`, `Results::Visibility`, `Results::Stats`.
* **Retests**: the engine starts attempt number `ExamStudent#retest_attempt_number` when it is greater than the student's last finished
  attempt number (and clears it on start); the normal window rules apply, so staff should also set the student's
  `window_start_override_at / hard_login_override_at / hard_end_override_at`.
* Roster: students are assigned to an exam through `ExamStudent` rows only (created by publishing in the exam builder).
