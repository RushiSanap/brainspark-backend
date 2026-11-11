# Exam builder API

Base path: `/api/v1`. Every endpoint needs `Authorization: Bearer <token>` and returns JSON in the envelope described in
`docs/ARCHITECTURE.md`: success `{ "data": ... }`, lists add `"meta": { page, per_page, total, pages }`, errors `{ "errors": ["..."] }`.
Times are ISO-8601 strings with offset (send the same format), decimals are JSON numbers, booleans are real booleans.

Status codes: `401` not signed in, `403` not allowed (role or ownership), `404` unknown record, `422` validation / business rule
(`{ "errors": [...] }`, sometimes with an extra `"code"`, see "Error codes"), `409` conflict.

Examples are copied from the request specs (`spec/requests/exams/*`). Regenerate them with
`DOC_EXAMPLES=1 bundle exec rspec spec/requests/exams` (they land in `tmp/api_examples/exams_*.json`).

## Who may do what

| Role | Access |
| --- | --- |
| admin | everything |
| teacher | only exams they created (other exams: 403, and they are hidden from the list). Parts, questions and selection scopes only inside their `teacher_subjects`; assignment only to the batches they work with (the batches of the classes they are assigned to that study their subject, see Teaching assignments in organisation.md), or students of those batches. Teachers cannot assign whole classes or locations. The roster shows only students of their batches. |
| student | nothing in this document (403) |

Every mutation is written to the audit log (`exam.created`, `exam.updated`, `exam.published`, ...).

## The wizard in one glance

1. `POST /exams` (optionally with `template_id`) - basic details, pattern and marking, parts.
2. `PUT /exams/:id/parts` - one part per subject (single-subject exams have exactly one).
3. Select questions: manual `POST /exams/:id/questions`, random `POST /exams/:id/selection/pool_preview` then `/generate`, or both (hybrid).
4. Review: `GET /exams/:id/questions`, `GET /exams/:id/selection/summary`, replace / lock / reorder / fix key, `POST /selection/regenerate`.
5. `PATCH /exams/:id` - settings (behaviour, results) and schedule. `PUT /exams/:id/assignments` - who sits the exam.
6. `GET /exams/:id/validation`, then `POST /exams/:id/publish`.

## Concepts

**Phase** (`phase` on every exam, derived from status and the clock): `draft`, `upcoming` (published, before `window_start_at`),
`open` (window started, not past `hard_end_at`), `closed`, `cancelled`. `status` is the stored value: `draft | published | cancelled`.

**Enums.** `category`: `full_mock | subject_test | section_test | chapter_test | topic_test | custom`. `selection_mode` (kept up to date automatically from
how the paper was built): `manual | random | hybrid`. `multiple_scheme`: `all_or_nothing | partial`. `navigation`: `free | sequential`.
`early_submit`: `allowed | not_allowed | after_minutes`. `part_switching`: `free | fixed`. `timer_mode`: `continuous | pause`.
`calculator`: `none | basic | scientific`. `result_publish_mode`: `immediate | scheduled | manual`. `result_visibility`: `own | own_rank | full_list`.

**Marks.** `total_marks = total_questions * marks_per_question` (or the sum over parts when parts carry their own `marks_per_question`).
Either input recalculates the other: send `total_marks` alone and `marks_per_question = total_marks / total_questions`; send
`total_questions` and/or `marks_per_question` alone and `total_marks` is recalculated. If you send both `total_marks` and `marks_per_question`
and they disagree, both are stored and the response carries a warning (`warnings`, see validation key `marks_consistent`): it is never an error.
Each exam question gets `marks = part.marks_per_question || exam.marks_per_question` and
`negative_marks = exam.negative_marking ? (part.negative_marks || exam.negative_marks) : 0` (numerical questions get 0 while `numerical_negative` is false).
Changing the marking of a draft exam re-applies it to every question whose marks were not edited by hand.

**Schedule.** `window_start_at` (earliest start), `window_end_at` (planned end of the slot), `duration_minutes`, `hard_login_at` (last moment a student can start),
`hard_end_at` (everyone still writing is auto-submitted). Rules: `window_start < hard_login <= hard_end`, `hard_end >= window_start + duration`, `window_end > window_start`.
When you send only `window_start_at`, missing values default to: `window_end_at = start + duration`, `hard_end_at = window_end + 15 min`, `hard_login_at = start + 30 min`.
Publishing needs every field set and the start in the future.

**After publishing.** Before the window starts: details (title, description, instructions, target exam), schedule, behaviour settings and result settings can change
(students get an `exam_rescheduled` notification when a time changes). Questions, marks, pattern, parts and category are frozen (422). Once the window has opened only `hard_end_at`
(extension only) and the result / objection settings may change. A cancelled exam cannot be changed.

**Notifications** (in-app + email) written by this area: `exam_scheduled` (publish, late additions), `exam_rescheduled`, `exam_cancelled` (cancel, unpublish),
`exam_reminder` (24 h and 1 h before the start, once per student; `data.window` is `day_before` or `hour_before`). All carry `data: { exam_id }`.

---

## Exam object

List rows (`GET /exams`) and the first part of the detail contain:

`id, title, category, status, phase, is_demo, selection_mode, target_exam {id,name,code}|null, total_questions, total_marks, marks_per_question, negative_marking, negative_marks,
duration_minutes, window_start_at, window_end_at, hard_login_at, hard_end_at, counts {parts, questions, manual, random, locked}, roster_size, creator {id,name},
published_at, created_at, updated_at`.

`GET /exams/:id` (and every endpoint that returns "the exam") adds: `description, instructions, pattern {...}, settings {...}, results {...}, schedule {...},
parts [...], assignments {...}, selection_rules [{id, part_id, config}], validation {can_publish, error_count, warning_count}, warnings [string],
editable {details, pattern, questions, parts, schedule, settings, assignments, hard_end_extension, result_settings}` (what the wizard may still change now).

`roster_size` is the resolved number of students (draft exams) or the stored roster (published).

---

## Exams

### GET /exams
Role: admin, teacher (teachers only see their own exams). Paginated.
Query: `page`, `per_page` (max 200), `status`, `phase` (`draft|upcoming|open|closed|cancelled`), `category`, `target_exam_id`, `q` (title contains),
`mine=true` (only exams created by the caller), `from` / `to` (window start between; date or ISO time), `sort` (`created_at|updated_at|title|window_start_at|total_questions`, default `created_at`), `dir` (`asc|desc`, default `desc`).

Example (`GET /api/v1/exams` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": [
    {
      "id": 2168,
      "title": "Live one",
      "category": "full_mock",
      "status": "published",
      "phase": "upcoming",
      "is_demo": false,
      "selection_mode": "manual",
      "target_exam": null,
      "total_questions": 0,
      "total_marks": 0.0,
      "marks_per_question": 4.0,
      "negative_marking": false,
      "negative_marks": 0.0,
      "duration_minutes": 60,
      "window_start_at": "2026-10-18T00:24:52+05:30",
      "window_end_at": "2026-10-18T01:24:52+05:30",
      "hard_login_at": "2026-10-18T00:54:52+05:30",
      "hard_end_at": "2026-10-18T01:39:52+05:30",
      "counts": {
        "parts": 0,
        "questions": 0,
        "manual": 0,
        "random": 0,
        "locked": 0
      },
      "roster_size": 0,
      "creator": {
        "id": 6462,
        "name": "User 92"
      },
      "published_at": "2026-10-16T00:24:52+05:30",
      "created_at": "2026-10-16T00:24:52+05:30",
      "updated_at": "2026-10-16T00:24:52+05:30"
    },
    {
      "id": 2167,
      "title": "Draft one",
      "category": "full_mock",
      "status": "draft",
      "phase": "draft",
      "is_demo": false,
      "selection_mode": "manual",
      "target_exam": null,
      "total_questions": 0,
      "total_marks": 0.0,
      "marks_per_question": 4.0,
      "negative_marking": false,
      "negative_marks": 0.0,
      "duration_minutes": 60,
      "window_start_at": null,
      "window_end_at": null,
      "hard_login_at": null,
      "hard_end_at": null,
      "counts": {
        "parts": 1,
        "questions": 0,
        "manual": 0,
        "random": 0,
        "locked": 0
      },
      "roster_size": 0,
      "creator": {
        "id": 6461,
        "name": "User 91"
      },
      "published_at": null,
      "created_at": "2026-10-16T00:24:52+05:30",
      "updated_at": "2026-10-16T00:24:52+05:30"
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

### GET /exams/:id
Role: admin, teacher (own exam). Full detail.

Example (`GET /api/v1/exams/2178` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2178,
    "title": "Mock Test 87",
    "category": "full_mock",
    "status": "draft",
    "phase": "draft",
    "is_demo": false,
    "selection_mode": "manual",
    "target_exam": null,
    "total_questions": 3,
    "total_marks": 12.0,
    "marks_per_question": 4.0,
    "negative_marking": false,
    "negative_marks": 0.0,
    "duration_minutes": 60,
    "window_start_at": "2026-10-18T00:24:52+05:30",
    "window_end_at": "2026-10-18T01:24:52+05:30",
    "hard_login_at": "2026-10-18T00:54:52+05:30",
    "hard_end_at": "2026-10-18T01:39:52+05:30",
    "counts": {
      "parts": 1,
      "questions": 3,
      "manual": 3,
      "random": 0,
      "locked": 0
    },
    "roster_size": 2,
    "creator": {
      "id": 6469,
      "name": "User 98"
    },
    "published_at": null,
    "created_at": "2026-10-16T00:24:52+05:30",
    "updated_at": "2026-10-16T00:24:52+05:30",
    "description": null,
    "instructions": null,
    "pattern": {
      "total_questions": 3,
      "total_marks": 12.0,
      "marks_per_question": 4.0,
      "negative_marking": false,
      "negative_marks": 0.0,
      "multiple_scheme": "all_or_nothing",
      "numerical_negative": false,
      "selection_mode": "manual"
    },
    "settings": {
      "navigation": "free",
      "allow_back": true,
      "shuffle_questions": false,
      "shuffle_options": false,
      "early_submit": "allowed",
      "early_submit_after_minutes": null,
      "part_wise_timing": false,
      "part_switching": "free",
      "timer_mode": "continuous",
      "heartbeat_timeout_seconds": 30,
      "max_pauses": null,
      "max_paused_seconds": null,
      "count_marked_answered": true,
      "calculator": "none",
      "scratchpad": true,
      "fullscreen_required": true,
      "tab_switch_limit": null,
      "auto_submit_on_violations": false,
      "watermark": true
    },
    "results": {
      "result_publish_mode": "scheduled",
      "result_visibility": "own_rank",
      "show_solutions": true,
      "show_answers": true,
      "allow_objections": false,
      "result_publish_at": null,
      "results_published_at": null,
      "objection_deadline_at": null
    },
    "schedule": {
      "window_start_at": "2026-10-18T00:24:52+05:30",
      "window_end_at": "2026-10-18T01:24:52+05:30",
      "hard_login_at": "2026-10-18T00:54:52+05:30",
      "hard_end_at": "2026-10-18T01:39:52+05:30",
      "duration_minutes": 60
    },
    "parts": [
      {
        "id": 1927,
        "name": "Part 69",
        "position": 0,
        "subject": {
          "id": 2842,
          "name": "Subject 66"
        },
        "question_count": 3,
        "duration_minutes": null,
        "marks_per_question": null,
        "negative_marks": null,
        "selected_count": 3
      }
    ],
    "assignments": {
      "grade_ids": [],
      "location_ids": [],
      "batch_ids": [
        1791
      ],
      "student_ids": [],
      "rows": [
        {
          "id": 650,
          "type": "Batch",
          "assignable_id": 1791,
          "location_id": null,
          "label": "Location 30 \u00b7 Class 6 \u00b7 Batch 30"
        }
      ]
    },
    "selection_rules": [],
    "validation": {
      "can_publish": true,
      "error_count": 0,
      "warning_count": 0
    },
    "warnings": [],
    "editable": {
      "details": true,
      "pattern": true,
      "questions": true,
      "parts": true,
      "schedule": true,
      "settings": true,
      "assignments": true,
      "hard_end_extension": false,
      "result_settings": true
    }
  }
}
```

### POST /exams
Role: admin, teacher. Creates a draft owned by the caller, returns the detail with HTTP 201.
Body (all optional except `title`): `title`, `description`, `instructions`, `category`, `target_exam_id`, `selection_mode`,
`total_questions`, `total_marks`, `marks_per_question`, `negative_marking`, `negative_marks`, `multiple_scheme`, `numerical_negative`,
`duration_minutes`, any behaviour setting, result setting or schedule field (see "PATCH /exams/:id"), plus:

* `parts`: `[{ name, subject_id, question_count, duration_minutes, position, marks_per_question, negative_marks }]` (same as `PUT /exams/:id/parts`)
* `template_id`: id of a saved template or a built-in one (`builtin:neet`, `builtin:mht_cet_pcm`, `builtin:jee_main`). The template fills the pattern, settings and parts; anything you send overrides it. Parts get their subject by name when a subject with that name exists.
* `subject_id`: for single-subject categories (`subject_test`, `chapter_test`, `topic_test`) creates the one part for you (named after the subject, with `total_questions`).

Teachers: part subjects must be in their `teacher_subjects` (403 otherwise; nothing is created).

Example (`POST /api/v1/exams` -> HTTP 201, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2180,
    "title": "Weekly test",
    "status": "draft",
    "phase": "draft",
    "total_questions": 30,
    "total_marks": 120.0,
    "marks_per_question": 4.0,
    "warnings": [],
    "creator": {
      "id": 6474,
      "name": "User 101"
    }
  }
}
```

The response is the full exam detail (see GET /exams/:id); only the relevant keys are shown here.

### PATCH /exams/:id
Role: admin, teacher (own exam). Body: any of

* basic details: `title, description, instructions, category, target_exam_id`
* pattern & marking: `selection_mode, total_questions, total_marks, marks_per_question, negative_marking, negative_marks, multiple_scheme, numerical_negative`
* schedule: `duration_minutes, window_start_at, window_end_at, hard_login_at, hard_end_at`
* behaviour: `navigation, allow_back, shuffle_questions, shuffle_options, early_submit, early_submit_after_minutes, part_wise_timing, part_switching, timer_mode, heartbeat_timeout_seconds, max_pauses, max_paused_seconds, count_marked_answered, calculator, scratchpad, fullscreen_required, tab_switch_limit, auto_submit_on_violations, watermark`
* results & objections: `result_publish_mode, result_publish_at, result_visibility, show_solutions, show_answers, allow_objections, objection_deadline_at`
* admin only: `is_demo`

Returns the detail. Draft: everything. Published: see "After publishing" above; sending a frozen field with a different value gives 422 and changes nothing.

Example (`PATCH /api/v1/exams/2189` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2189,
    "title": "Renamed",
    "settings": {
      "navigation": "sequential",
      "allow_back": false,
      "shuffle_questions": false,
      "shuffle_options": false,
      "early_submit": "after_minutes",
      "early_submit_after_minutes": 30,
      "part_wise_timing": false,
      "part_switching": "free",
      "timer_mode": "pause",
      "heartbeat_timeout_seconds": 30,
      "max_pauses": null,
      "max_paused_seconds": null,
      "count_marked_answered": true,
      "calculator": "scientific",
      "scratchpad": true,
      "fullscreen_required": true,
      "tab_switch_limit": null,
      "auto_submit_on_violations": false,
      "watermark": true
    },
    "schedule": {
      "window_start_at": "2026-10-19T00:24:53+05:30",
      "window_end_at": "2026-10-19T01:54:53+05:30",
      "hard_login_at": "2026-10-19T00:54:53+05:30",
      "hard_end_at": "2026-10-19T02:09:53+05:30",
      "duration_minutes": 90
    },
    "warnings": []
  }
}
```

The response is the full exam detail (see GET /exams/:id); only the relevant keys are shown here.

Frozen field after publishing (HTTP 422):

Example (`PATCH /api/v1/exams/2119` -> HTTP 422, from the request spec; ids are illustrative):

```json
{
  "errors": [
    "These fields cannot be changed now: selection_mode. Questions and marks are frozen once an exam is published; after the window opens only the hard end (extension), result and objection settings can change."
  ]
}
```

Rescheduling a published exam (before the window opens) notifies the roster with `exam_rescheduled`:

Example (`PATCH /api/v1/exams/2117` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2117,
    "title": "Renamed mock",
    "status": "published",
    "phase": "upcoming",
    "schedule": {
      "window_start_at": "2026-10-20T00:24:50+05:30",
      "window_end_at": "2026-10-20T01:24:50+05:30",
      "hard_login_at": "2026-10-20T00:44:50+05:30",
      "hard_end_at": "2026-10-20T01:44:50+05:30",
      "duration_minutes": 60
    }
  }
}
```

The response is the full exam detail (see GET /exams/:id); only the relevant keys are shown here.

### DELETE /exams/:id
Role: admin, teacher (own exam). Drafts only (422 otherwise: cancel a published exam instead). HTTP 204, no body.

### PUT /exams/:id/parts
Role: admin, teacher (own exam). Replaces the part list of a draft exam. Body `{ "parts": [{ "id"?, "name", "subject_id"?, "question_count", "duration_minutes"?, "position"?, "marks_per_question"?, "negative_marks"? }] }`.

* Parts are matched by `id`, otherwise by name (case-insensitive), so their questions stay attached when you send the list again.
* A part that is left out must have no questions (422 otherwise).
* A single-subject category (`subject_test`, `chapter_test`, `topic_test`) must have exactly one part; others at least one.
* `exam.total_questions` becomes the sum of the part counts and `total_marks` follows (while it was consistent).
* `marks_per_question` / `negative_marks` on a part override the exam values for that part (e.g. MHT-CET Mathematics at +2).
* `duration_minutes` per part is used when `part_wise_timing` is on (parts must add up to the exam duration).
* Teachers: `subject_id` must be in their `teacher_subjects` (403).

Example (`PUT /api/v1/exams/2198/parts` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2198,
    "pattern": {
      "total_questions": 90,
      "total_marks": 360.0,
      "marks_per_question": 4.0,
      "negative_marking": false,
      "negative_marks": 0.0,
      "multiple_scheme": "all_or_nothing",
      "numerical_negative": false,
      "selection_mode": "manual"
    },
    "parts": [
      {
        "id": 1938,
        "name": "Physics",
        "position": 0,
        "subject": {
          "id": 2852,
          "name": "Physics"
        },
        "question_count": 45,
        "duration_minutes": null,
        "marks_per_question": null,
        "negative_marks": null,
        "selected_count": 0
      },
      {
        "id": 1939,
        "name": "Chemistry",
        "position": 1,
        "subject": {
          "id": 2853,
          "name": "Chemistry"
        },
        "question_count": 45,
        "duration_minutes": 60,
        "marks_per_question": null,
        "negative_marks": null,
        "selected_count": 0
      }
    ]
  }
}
```

The response is the full exam detail (see GET /exams/:id); only the relevant keys are shown here.

### POST /exams/:id/clone
Role: admin, teacher (own exam). Body (optional): `title` (default "Copy of ..."), `include_questions` (default true). Creates a new draft owned by the caller with the same
details, settings, parts, questions (with locks, sources, rule keys, key overrides and marks), and selection rules. Schedule, assignments and results are not copied.
Question versions are refreshed to each question's current version. HTTP 201 with the detail.

### POST /exams/:id/cancel
Role: admin, teacher (own exam). Body (optional): `reason`. Sets status `cancelled`; a published exam notifies its roster with `exam_cancelled`. 422 when already cancelled or finished.

Example (`POST /api/v1/exams/2208/cancel` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2208,
    "status": "cancelled",
    "phase": "cancelled"
  }
}
```

The response is the full exam detail (see GET /exams/:id); only the relevant keys are shown here.

### POST /exams/:id/publish
Role: admin, teacher (own exam). Runs the validation (errors block, warnings do not), freezes the paper (each exam question points at its question's **current** version),
sets `status: published` and `published_at`, builds the roster from the assignments, records question usage (`Questions::UsageTracker`) and sends `exam_scheduled` to every rostered student.
Returns the detail. 422 if not a draft, or if validation fails (see below).

Example (`POST /api/v1/exams/2105/publish` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 2105,
    "status": "published",
    "phase": "upcoming",
    "published_at": "2026-10-16T00:24:49+05:30",
    "roster_size": 2,
    "validation": {
      "can_publish": true,
      "error_count": 0,
      "warning_count": 0
    },
    "warnings": []
  }
}
```

The response is the full exam detail (see GET /exams/:id); only the relevant keys are shown here.

Blocked by errors (HTTP 422, `code: "validation_failed"`, `errors` lists the failing messages, `checks` is the full checklist):

Example (`POST /api/v1/exams/2107/publish` -> HTTP 422, from the request spec; ids are illustrative):

```json
{
  "errors": [
    "The exam needs 4 questions but has 3.",
    "Part 11 needs 4 questions but has 3."
  ],
  "code": "validation_failed",
  "checks": [
    {
      "key": "parts",
      "ok": true,
      "message": "1 part(s)",
      "severity": "error"
    },
    {
      "key": "question_count",
      "ok": false,
      "message": "The exam needs 4 questions but has 3.",
      "severity": "error"
    },
    {
      "key": "part_count:1866",
      "ok": false,
      "message": "Part 11 needs 4 questions but has 3.",
      "severity": "error"
    }
  ]
}
```

Long lists are shortened to two entries in this example.

### POST /exams/:id/unpublish
Role: admin, teacher (own exam). Back to draft; only before `window_start_at` and while no attempt exists (422 otherwise). Students get `exam_cancelled` ("withdrawn"). The roster rows are kept and reconciled when the exam is published again.

### GET /exams/:id/validation
Role: admin, teacher (own exam). The pre-publish checklist. `severity: "error"` checks block publishing when `ok` is false; `warning` checks never do.

Check keys: `parts` (at least one; exactly one for single-subject categories), `question_count` (selected equals `total_questions`), `part_count:<part_id>` (one per part),
`parts_total` (only when the part counts do not add up to the exam total), `no_duplicates`, `question_status` (no subjective / not-ready questions), `answer_keys` (every question has a valid key: one option for single-correct, at least one for multiple, an answer or a range for numerical; `key_override` counts),
`marks_consistent` and `question_marks` (warnings), `part_timing` (only with part-wise timing), `schedule` (all four times set and valid, start in the future while draft), `roster` (at least one student).

Example (`GET /api/v1/exams/2101/validation` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "can_publish": false,
    "error_count": 6,
    "warning_count": 2,
    "checks": [
      {
        "key": "parts",
        "ok": true,
        "message": "1 part(s)",
        "severity": "error"
      },
      {
        "key": "question_count",
        "ok": false,
        "message": "The exam needs 5 questions but has 4.",
        "severity": "error"
      },
      {
        "key": "part_count:1859",
        "ok": false,
        "message": "Part 4 needs 5 questions but has 4.",
        "severity": "error"
      },
      {
        "key": "no_duplicates",
        "ok": true,
        "message": "No duplicate questions",
        "severity": "error"
      },
      {
        "key": "question_status",
        "ok": false,
        "message": "Questions that cannot be used: #49735 subjective.",
        "severity": "error"
      },
      {
        "key": "answer_keys",
        "ok": false,
        "message": "Questions without a valid answer key: #49732.",
        "severity": "error"
      },
      {
        "key": "marks_consistent",
        "ok": false,
        "message": "Total marks (99.0) differ from questions x marks (20.0).",
        "severity": "warning"
      },
      {
        "key": "question_marks",
        "ok": false,
        "message": "The questions carry 16.0 marks in total but the exam total is 99.0.",
        "severity": "warning"
      },
      {
        "key": "schedule",
        "ok": false,
        "message": "The window must start in the future.",
        "severity": "error"
      },
      {
        "key": "roster",
        "ok": false,
        "message": "Assign the exam to at least one student, batch or class.",
        "severity": "error"
      }
    ]
  }
}
```

---

## Assignment and roster

### PUT /exams/:id/assignments
Role: admin, teacher (own exam; teachers: `batch_ids` among the batches they work with and `student_ids` of students in those batches only, never `grade_ids` / `location_ids`: 403).
Body `{ "grade_ids": [], "batch_ids": [], "student_ids": [], "location_ids": [] }`. Only the keys that are present are replaced (send `[]` to clear one kind).
`grade_ids` are whole classes (all their batches); `location_ids` limit the class rows to those locations (one row per class and location); `batch_ids` are specific batches;
`student_ids` are individuals (re-tests). Students are merged and de-duplicated; inactive users and non-students are rejected (422). `location_ids` without `grade_ids` is 422.
On a published exam the roster is re-synced immediately: new students are added (and notified with `exam_scheduled`), students that no longer match are removed unless they already have an attempt.
Not possible for cancelled or finished exams.

Example (`PUT /api/v1/exams/2085/assignments` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "grade_ids": [
      1234
    ],
    "location_ids": [],
    "batch_ids": [
      1738
    ],
    "student_ids": [
      6287
    ],
    "rows": [
      {
        "id": 601,
        "type": "Grade",
        "assignable_id": 1234,
        "location_id": null,
        "label": "Class 11"
      },
      {
        "id": 602,
        "type": "Batch",
        "assignable_id": 1738,
        "location_id": null,
        "label": "Pune \u00b7 Class 11 \u00b7 A1"
      }
    ],
    "roster_size": 4
  }
}
```

Long lists are shortened to two entries in this example.

### GET /exams/:id/assignments
Same shape as the `assignments` object of the detail: `{ grade_ids, location_ids, batch_ids, student_ids, rows: [{ id, type: "Grade|Batch|User", assignable_id, location_id, label }] }`.

### GET /exams/:id/roster
Role: admin, teacher (own exam; teachers only see students of their batches). Paginated. Query: `q` (name or username), `batch_id`, `page`, `per_page`.
The final student list: for a draft exam it is resolved from the assignments (class + batch + individual, de-duplicated, active students only); for a published exam it is the stored roster.
`via` shows how the student was reached (`grade`, `batch`, `individual`); `on_roster` / `overrides` are set for published exams (compensatory minutes and per-student times).

Example (`GET /api/v1/exams/2094/roster` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": [
    {
      "student_id": 6319,
      "name": "Student 27",
      "username": "student27",
      "roll_number": "6319",
      "active": true,
      "batch": {
        "id": 1756,
        "name": "A1",
        "batch_type": "standard"
      },
      "grade": {
        "id": 1244,
        "level": 11,
        "name": "Class 11"
      },
      "location": {
        "id": 1487,
        "name": "Pune"
      },
      "via": [
        "individual",
        "batch",
        "grade"
      ],
      "on_roster": false,
      "overrides": null
    },
    {
      "student_id": 6320,
      "name": "Student 28",
      "username": "student28",
      "roll_number": "6320",
      "active": true,
      "batch": {
        "id": 1756,
        "name": "A1",
        "batch_type": "standard"
      },
      "grade": {
        "id": 1244,
        "level": 11,
        "name": "Class 11"
      },
      "location": {
        "id": 1487,
        "name": "Pune"
      },
      "via": [
        "batch",
        "grade"
      ],
      "on_roster": false,
      "overrides": null
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 20,
    "total": 3,
    "pages": 1
  }
}
```

Long lists are shortened to two entries in this example.

`Exams::SyncRoster` (used by this endpoint, by publishing and by the user-management area) keeps `exam_students` in step with the assignments: it adds students who joined an assigned batch/class after publishing
(only while the hard login time has not passed), removes students that no longer match, never removes a student with an attempt or a row added manually (e.g. a re-test), and never touches per-student overrides.

---

## Questions of an exam

Questions and marks can only change while the exam is a draft (422 afterwards). Every item below is the **review item**: the question exactly as a student sees it (same payload as the student exam screen,
plus `correct_options` / `numeric_*` and the solution) together with builder data.

Review item fields: `exam_question_id, position, part {id,name}, locked, source (manual|random), rule_key, marks, negative_marks, marks_overridden, key_overridden,
question {...StudentQuestionSerializer with include_key and include_solution...}, tags {subject, section, chapter, topic ({id,name}), difficulty, answer_type, source, year, labels[]},
accuracy (percent|null), usage_count, last_used_at`.

### GET /exams/:id/questions
Role: admin, teacher (own exam). All questions in exam order (parts in order, then position). Optional `part_id`. Not paginated; `meta.total` is the count. While the exam is a draft, each question follows its question's current version.

Example (`GET /api/v1/exams/2131/questions` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": [
    {
      "exam_question_id": 8808,
      "position": 1,
      "part": {
        "id": 1889,
        "name": "Part 34"
      },
      "locked": false,
      "source": "manual",
      "rule_key": null,
      "marks": 4.0,
      "negative_marks": 0.0,
      "marks_overridden": false,
      "key_overridden": false,
      "question": {
        "question_id": 49812,
        "question_version_id": 49859,
        "exam_question_id": 8808,
        "part_id": 1889,
        "number": 1,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 0.0,
        "display_mode": "text",
        "question_text": "Question 49812",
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
          }
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": null,
        "solution_image_url": null
      },
      "tags": {
        "subject": {
          "id": 2807,
          "name": "Subject 33"
        },
        "section": {
          "id": 3893,
          "name": "General"
        },
        "chapter": {
          "id": 3466,
          "name": "Chapter 39"
        },
        "topic": {
          "id": 3804,
          "name": "Topic 39"
        },
        "difficulty": "medium",
        "answer_type": "single",
        "source": null,
        "year": null,
        "labels": []
      },
      "accuracy": null,
      "usage_count": 0,
      "last_used_at": null
    },
    {
      "exam_question_id": 8807,
      "position": 2,
      "part": {
        "id": 1889,
        "name": "Part 34"
      },
      "locked": false,
      "source": "manual",
      "rule_key": null,
      "marks": 4.0,
      "negative_marks": 0.0,
      "marks_overridden": false,
      "key_overridden": false,
      "question": {
        "question_id": 49811,
        "question_version_id": 49858,
        "exam_question_id": 8807,
        "part_id": 1889,
        "number": 2,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 0.0,
        "display_mode": "text",
        "question_text": "Question 49811",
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
          }
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": null,
        "solution_image_url": null
      },
      "tags": {
        "subject": {
          "id": 2807,
          "name": "Subject 33"
        },
        "section": {
          "id": 3893,
          "name": "General"
        },
        "chapter": {
          "id": 3466,
          "name": "Chapter 39"
        },
        "topic": {
          "id": 3804,
          "name": "Topic 39"
        },
        "difficulty": "medium",
        "answer_type": "single",
        "source": "NEET 2021",
        "year": null,
        "labels": [
          "pyq"
        ]
      },
      "accuracy": 40.0,
      "usage_count": 3,
      "last_used_at": "2026-10-14T00:24:51+05:30"
    }
  ],
  "meta": {
    "total": 2
  }
}
```

Long lists are shortened to two entries in this example.

### POST /exams/:id/questions
Role: admin, teacher (own exam, questions of their subjects). Body `{ "part_id": 1, "question_ids": [11, 12] }`. Only `ready` objective questions; subjective, draft, unknown, duplicated (in the request or already in the exam)
and different-subject-than-the-part questions are rejected with 422 (nothing is added). New questions are `source: "manual"` with default marks. HTTP 201, `data` is the list of the new review items.

Example (`POST /api/v1/exams/2124/questions` -> HTTP 201, from the request spec; ids are illustrative):

```json
{
  "data": [
    {
      "exam_question_id": 8800,
      "position": 1,
      "part": {
        "id": 1882,
        "name": "Part 27"
      },
      "locked": false,
      "source": "manual",
      "rule_key": null,
      "marks": 4.0,
      "negative_marks": 1.0,
      "marks_overridden": false,
      "key_overridden": false,
      "question": {
        "question_id": 49800,
        "question_version_id": 49847,
        "exam_question_id": 8800,
        "part_id": 1882,
        "number": 1,
        "answer_type": "single",
        "difficulty": "easy",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "text",
        "question_text": "Question 49800",
        "question_image_url": null,
        "reference_image_urls": [],
        "option_mode": "in_image",
        "option_count": 4,
        "options": [
          {
            "label": "A",
            "display_label": "A"
          }
        ],
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null,
        "solution_text": null,
        "solution_image_url": null
      },
      "tags": {
        "subject": {
          "id": 2800,
          "name": "Subject 26"
        },
        "section": {
          "id": 3885,
          "name": "General"
        },
        "chapter": {
          "id": 3453,
          "name": "Chapter 26"
        },
        "topic": {
          "id": 3791,
          "name": "Topic 26"
        },
        "difficulty": "easy",
        "answer_type": "single",
        "source": null,
        "year": null,
        "labels": []
      },
      "accuracy": null,
      "usage_count": 0,
      "last_used_at": null
    }
  ]
}
```

Long lists are shortened to two entries in this example.

### DELETE /exams/:id/questions/:exam_question_id
HTTP 204. Positions close up.

### PATCH /exams/:id/questions/:exam_question_id
Marks overrides: `{ "marks": 2.5, "negative_marks": 0.25 }` (not negative; sets `marks_overridden`), or `{ "reset": true }` to go back to the defaults. Returns the review item.

### PATCH /exams/:id/questions/reorder
Body `{ "ids": [exam_question_id, ...], "moves": [{ "id": exam_question_id, "part_id": 2 }] }`. `ids` is the wanted order (left-out ids keep their relative order at the end); the paper is always grouped by part.
`moves` optionally moves a question to another part. Returns `data: [{ exam_question_id, position, part_id }]` in the new order.

Example (`PATCH /api/v1/exams/2137/questions/reorder` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": [
    {
      "exam_question_id": 8818,
      "position": 1,
      "part_id": 1896
    },
    {
      "exam_question_id": 8816,
      "position": 2,
      "part_id": 1896
    }
  ]
}
```

Long lists are shortened to two entries in this example.

### POST /exams/:id/questions/:exam_question_id/lock and /unlock
Locked random questions survive `regenerate`. Returns the review item.

### PUT /exams/:id/questions/:exam_question_id/key
Fix the answer key. Body: `{ "correct_options": ["B"] }` (single / multiple) or `{ "numeric_answer": 9.8 }` / `{ "numeric_min": 9.5, "numeric_max": 10.5 }` (numerical), and optionally `"also_update_question": true`.

* Without `also_update_question` the fix is stored only on this exam question (`key_override`); the question bank is untouched and other exams keep their key. The student payload and evaluation use the override.
* With `also_update_question=true` a new `QuestionVersion` (next version number, copy of the current content with the corrected key, note "Answer key fixed from exam #id") is created and becomes the question's current version; the exam question points at it.

422 when the key does not fit the question (e.g. two options for a single-correct question, an option the question does not have, a minimum above the maximum).

Example (`PUT /api/v1/exams/2144/questions/8829/key` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "exam_question_id": 8829,
    "position": 11,
    "part": {
      "id": 1904,
      "name": "Part 49"
    },
    "locked": false,
    "source": "manual",
    "rule_key": null,
    "marks": 4.0,
    "negative_marks": 0.0,
    "marks_overridden": false,
    "key_overridden": true,
    "question": {
      "question_id": 49833,
      "question_version_id": 49881,
      "exam_question_id": 8829,
      "part_id": 1904,
      "number": 11,
      "answer_type": "single",
      "difficulty": "easy",
      "marks": 4.0,
      "negative_marks": 0.0,
      "display_mode": "text",
      "question_text": "Question 49833",
      "question_image_url": null,
      "reference_image_urls": [],
      "option_mode": "in_image",
      "option_count": 4,
      "options": [
        {
          "label": "A",
          "display_label": "A"
        }
      ],
      "correct_options": [
        "C"
      ],
      "numeric_answer": null,
      "numeric_min": null,
      "numeric_max": null,
      "solution_text": null,
      "solution_image_url": null
    },
    "tags": {
      "subject": {
        "id": 2822,
        "name": "Subject 48"
      },
      "section": {
        "id": 3911,
        "name": "General"
      },
      "chapter": {
        "id": 3493,
        "name": "Chapter 66"
      },
      "topic": {
        "id": 3831,
        "name": "Topic 66"
      },
      "difficulty": "easy",
      "answer_type": "single",
      "source": null,
      "year": null,
      "labels": []
    },
    "accuracy": null,
    "usage_count": 0,
    "last_used_at": null
  }
}
```

Long lists are shortened to two entries in this example.

### POST /exams/:id/questions/:exam_question_id/replace
Body `{ "mode": "random" }` or `{ "mode": "manual", "question_id": 55 }`. Position, part and lock are kept; the exam question row is reused.

* `random`: another question from the **same rule cell** (the question's `rule_key`: same chapter/topic and difficulty, with all the filters of the stored selection rule). If the cell has nothing left (or the question was picked by hand), it falls back to the same topic and then the same chapter, with the same difficulty. 422 when nothing else matches. Questions already in the exam are never chosen. The result is `source: "random"`.
* `manual`: swaps in the given question (ready, objective, not already in the exam, same subject as the part). The result is `source: "manual"` with no `rule_key`.

A manual or random swap resets the key override and keeps the marks (unless they were never edited, then the defaults are re-applied). Returns the review item.

Example (`POST /api/v1/exams/2148/questions/8834/replace` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "exam_question_id": 8834,
    "position": 16,
    "part": {
      "id": 1908,
      "name": "Part 53"
    },
    "locked": true,
    "source": "random",
    "rule_key": "topic:3839|easy",
    "marks": 4.0,
    "negative_marks": 1.0,
    "marks_overridden": false,
    "key_overridden": false,
    "question": {
      "question_id": 49841,
      "question_version_id": 49890,
      "exam_question_id": 8834,
      "part_id": 1908,
      "number": 16,
      "answer_type": "single",
      "difficulty": "easy",
      "marks": 4.0,
      "negative_marks": 1.0,
      "display_mode": "text",
      "question_text": "Question 49841",
      "question_image_url": null,
      "reference_image_urls": [],
      "option_mode": "in_image",
      "option_count": 4,
      "options": [
        {
          "label": "A",
          "display_label": "A"
        }
      ],
      "correct_options": [
        "A"
      ],
      "numeric_answer": null,
      "numeric_min": null,
      "numeric_max": null,
      "solution_text": null,
      "solution_image_url": null
    },
    "tags": {
      "subject": {
        "id": 2826,
        "name": "Subject 52"
      },
      "section": {
        "id": 3915,
        "name": "General"
      },
      "chapter": {
        "id": 3501,
        "name": "Chapter 74"
      },
      "topic": {
        "id": 3839,
        "name": "Topic 74"
      },
      "difficulty": "easy",
      "answer_type": "single",
      "source": null,
      "year": null,
      "labels": []
    },
    "accuracy": null,
    "usage_count": 0,
    "last_used_at": null
  }
}
```

Long lists are shortened to two entries in this example.

---

## Random selection

### The `selection` JSON (one per part)

```
{
  part_id:   integer, required, a part of this exam
  count:     integer, total questions wanted in the part (default: the part's question_count)
  scope:     { level: "subject"|"section"|"chapter"|"topic", ids: [integer] }   // default: the part's subject
  distribution: {                                 // optional; omit or mode "none" = pick from the whole scope
    level: "section"|"chapter"|"topic",           // must be below the scope level
    mode:  "count"|"percent"|"none",
    items: [ { id: integer, value: number, children?: { level, mode, items } } ]   // children split the item's share at the next level
  }
  distribution_basis: "gap" (default) | "whole_exam"
  difficulty_mix: { mode: "count"|"percent", easy: n, medium: n, hard: n }   // optional
  filters: {
    target_exam_ids: [integer],                    // questions tagged with any of these target exams
    answer_type_mix: { mode: "count"|"percent", single: n, multiple: n, numerical: n },
    sources: [string],                             // question.source in the list
    tags: [string], exclude_tags: [string],        // any / none of the tags
    grade_ids: [integer],                          // question tagged with the class, or untagged and its chapter mapped to it
    exclude_recently_used: { days: n, exams: n, batch_ids: [integer] },
    exclude_question_ids: [integer],
    prefer_least_used: boolean                     // lowest usage_count first, random within the same count
  }
  fallback: "none" (default) | "neighbour_difficulty" | "same_chapter" | "accept_fewer"
}
```

Request bodies take `selections: [ ... ]` (several parts at once) or `selection: { ... }` (one part), and `keep_existing_random` (boolean, generate / pool_preview only). Example:

```json
{
  "selections": [
    {
      "part_id": 12,
      "count": 45,
      "scope": { "level": "subject", "ids": [3] },
      "distribution": {
        "level": "chapter",
        "mode": "percent",
        "items": [
          { "id": 101, "value": 40 },
          { "id": 102, "value": 35,
            "children": { "level": "topic", "mode": "count",
                          "items": [{ "id": 1021, "value": 10 }, { "id": 1022, "value": 6 }] } },
          { "id": 103, "value": 25 }
        ]
      },
      "distribution_basis": "gap",
      "difficulty_mix": { "mode": "percent", "easy": 30, "medium": 50, "hard": 20 },
      "filters": {
        "target_exam_ids": [1],
        "answer_type_mix": { "mode": "count", "single": 40, "numerical": 5 },
        "sources": ["NEET 2021"],
        "tags": ["pyq"],
        "exclude_tags": [],
        "grade_ids": [11],
        "exclude_recently_used": { "days": 30, "exams": null, "batch_ids": [7] },
        "exclude_question_ids": [555],
        "prefer_least_used": true
      },
      "fallback": "neighbour_difficulty"
    }
  ],
  "keep_existing_random": false
}
```

**Only questions that are `ready`, objective and have a current version are ever picked.** Teachers can only use scopes inside their `teacher_subjects` (403) and the part's own subject limits the pool of that part.

**Counts, percentages and rounding.** Every `value` is a count (`mode: "count"`) or a percentage (`"percent"`) of the amount being distributed. Percentages become whole numbers with the **largest remainder** method, so totals are exact:
45 questions at 40 / 35 / 25 % are 18.0 / 15.75 / 11.25, rounded down 18 + 15 + 11 = 44, and the leftover 1 goes to the largest fraction: **18 / 16 / 11**.
Counts that add up to less than the amount leave the remainder to an "other" slice (the rest of the scope, excluding the listed items); percentages that add up to less than 100 do the same;
counts above the amount are scaled down (a warning is returned); percentages above 100 are a 422. Nested `children` split their parent's number the same way.
The difficulty mix (and answer-type mix) is applied inside every distribution slice; the totals per difficulty are exact over the whole part (a two-way controlled rounding), e.g. 30/50/20 % of 45 is 14 easy, 22 medium, 9 hard. A mix that adds up to less than the amount leaves the rest unconstrained.

**Rule cells and `rule_key`.** Each (slice x difficulty x answer type) is a *rule cell*; generated questions carry its key as `rule_key`: `chapter:12|hard`, `topic:55|easy`, `scope|medium` (no distribution), `scope~other_chapter|hard` (the "rest" slice), with `|single` etc. appended for an answer-type mix.

**Hybrid.** Questions already in the part (manual, locked, or random ones when `keep_existing_random` is true) are excluded from the pool and count toward `count`; only the gap is generated (`to_generate = count - existing`).
With `distribution_basis: "gap"` (default) the distribution applies to the generated questions only. With `"whole_exam"` the numbers/percentages are measured on the whole part: the manual picks are counted first (by chapter/topic/difficulty) and only the gap per cell is generated
(e.g. "40% Plant Kingdom overall" with 6 already picked out of 18 -> 12 more).

**Fallback** when a cell has fewer matching questions than needed ("Algae / Hard: need 3, available 2"):
`none` refuses (422, nothing is saved); `neighbour_difficulty` fills from the nearest difficulty in the same slice (easy <-> medium <-> hard); `same_chapter` additionally widens a topic slice to its chapter (never outside the scope);
`accept_fewer` picks what exists and reports the shortage. If the fallback still cannot fill the cell and it is not `accept_fewer`, the call is refused with the shortages. Fallback questions keep the `rule_key` of the cell they filled.

### POST /exams/:id/selection/pool_preview
Role: admin, teacher (own exam). Nothing is picked or saved. For every part: `existing_in_part`, `to_generate`, `pool_size` (distinct questions that pass the filters), `feasible`, `shortages`, `warnings`,
and per rule cell `needed`, `available` (matching questions), `picked` (what a generate would manage with the requested fallback) and `shortfall`.

Example (`POST /api/v1/exams/2150/selection/pool_preview` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "parts": [
      {
        "part_id": 1910,
        "part_name": "Part 55",
        "count": 45,
        "existing_in_part": 0,
        "to_generate": 45,
        "distribution_basis": "gap",
        "fallback": "none",
        "cells": [
          {
            "key": "chapter:3505|easy",
            "label": "Chapter 78 / Easy",
            "level": "chapter",
            "id": 3505,
            "other": null,
            "difficulty": "easy",
            "answer_type": null,
            "target": 6,
            "needed": 6,
            "available": 20,
            "picked": 6,
            "shortfall": 0
          },
          {
            "key": "chapter:3505|medium",
            "label": "Chapter 78 / Medium",
            "level": "chapter",
            "id": 3505,
            "other": null,
            "difficulty": "medium",
            "answer_type": null,
            "target": 9,
            "needed": 9,
            "available": 25,
            "picked": 9,
            "shortfall": 0
          },
          {
            "key": "chapter:3505|hard",
            "label": "Chapter 78 / Hard",
            "level": "chapter",
            "id": 3505,
            "other": null,
            "difficulty": "hard",
            "answer_type": null,
            "target": 3,
            "needed": 3,
            "available": 15,
            "picked": 3,
            "shortfall": 0
          }
        ],
        "total_needed": 45,
        "pool_size": 180,
        "fallback_filled": 0,
        "shortages": [],
        "feasible": true,
        "warnings": []
      }
    ]
  }
}
```

Long lists are shortened to two entries in this example.

### POST /exams/:id/selection/generate
Role: admin, teacher (own exam). Draft exams only. Picks randomly honouring every rule, stores the rule as the part's `SelectionRule`, creates the exam questions (`source: "random"`, `rule_key`, current version, default marks) and returns HTTP 201.
Before picking, the part's **unlocked random questions are removed** (so generating again with new rules replaces the previous random pick; manual and locked questions stay); pass `keep_existing_random: true` to keep them and only fill the gap.
All parts succeed or none does. Response per part: `requested, existing_kept, generated, replaced_unlocked, shortages, questions [{exam_question_id, question_id, position, rule_key}], cells, warnings`.

Example (`POST /api/v1/exams/2153/selection/generate` -> HTTP 201, from the request spec; ids are illustrative):

```json
{
  "data": {
    "parts": [
      {
        "part_id": 1913,
        "requested": 45,
        "existing_kept": 0,
        "generated": 45,
        "replaced_unlocked": 0,
        "shortages": [],
        "questions": [
          {
            "exam_question_id": 8836,
            "question_id": 50392,
            "position": 1000000,
            "rule_key": "chapter:3514|easy"
          },
          {
            "exam_question_id": 8837,
            "question_id": 50401,
            "position": 1000001,
            "rule_key": "chapter:3514|easy"
          }
        ],
        "cells": [
          {
            "key": "chapter:3514|easy",
            "label": "Chapter 87 / Easy",
            "level": "chapter",
            "id": 3514,
            "other": null,
            "difficulty": "easy",
            "answer_type": null,
            "target": 6,
            "needed": 6
          },
          {
            "key": "chapter:3514|medium",
            "label": "Chapter 87 / Medium",
            "level": "chapter",
            "id": 3514,
            "other": null,
            "difficulty": "medium",
            "answer_type": null,
            "target": 9,
            "needed": 9
          }
        ],
        "warnings": []
      }
    ]
  }
}
```

Long lists are shortened to two entries in this example.

Rule cannot be met (HTTP 422, `code: "insufficient_pool"`; `shortages[]` has `key, label, needed, available, picked, missing`):

Example (`POST /api/v1/exams/2154/selection/generate` -> HTTP 422, from the request spec; ids are illustrative):

```json
{
  "errors": [
    "Rest of scope / Easy: need 150, available 60",
    "Rest of scope / Medium: need 250, available 75",
    "Rest of scope / Hard: need 100, available 45"
  ],
  "code": "insufficient_pool",
  "shortages": [
    {
      "key": "scope|easy",
      "label": "Rest of scope / Easy",
      "needed": 150,
      "available": 60,
      "picked": 60,
      "missing": 90
    },
    {
      "key": "scope|medium",
      "label": "Rest of scope / Medium",
      "needed": 250,
      "available": 75,
      "picked": 75,
      "missing": 175
    }
  ]
}
```

Long lists are shortened to two entries in this example.

### POST /exams/:id/selection/regenerate
Role: admin, teacher (own exam). Body (optional): `part_ids: []`. Re-picks every **unlocked random** question using the stored rules: each one is swapped for another question from its own rule cell (so distribution, difficulty mix and positions stay as generated),
avoiding questions used before in this paper when the pool allows. Manual and locked questions stay. A slot with no alternative keeps its question (`unchanged`). 422 without stored rules.

Example (`POST /api/v1/exams/2159/selection/regenerate` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "parts": [
      {
        "part_id": 1919,
        "regenerated": 35,
        "unchanged": 0,
        "kept_locked": 10,
        "kept_manual": 0,
        "questions": [
          {
            "exam_question_id": 8956,
            "question_id": 51314,
            "position": 11,
            "rule_key": "chapter:3529|medium"
          },
          {
            "exam_question_id": 8957,
            "question_id": 51327,
            "position": 12,
            "rule_key": "chapter:3529|medium"
          }
        ]
      }
    ]
  }
}
```

Long lists are shortened to two entries in this example.

### GET /exams/:id/selection/summary
Role: admin, teacher (own exam). Current counts versus the stored rules, per part: `target_count` (the part's question count), `selected_count`, `manual_count`, `random_count`, `rule` (null for hand-made papers),
`by_difficulty [{difficulty, selected, target}]`, `by_section / by_chapter / by_topic [{id, name, selected, target}]` (`target` is null where the rules say nothing; chapter targets roll up to their section),
and `cells [{key, label, difficulty, answer_type, target, selected, status: ok|short|over}]`.

Example (`GET /api/v1/exams/2161/selection/summary` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": {
    "parts": [
      {
        "part_id": 1921,
        "name": "Part 66",
        "target_count": 45,
        "selected_count": 45,
        "manual_count": 0,
        "random_count": 45,
        "rule": {
          "count": 45,
          "fallback": "none",
          "distribution_basis": "gap"
        },
        "by_difficulty": [
          {
            "difficulty": "easy",
            "selected": 14,
            "target": 14
          },
          {
            "difficulty": "medium",
            "selected": 22,
            "target": 22
          },
          {
            "difficulty": "hard",
            "selected": 9,
            "target": 9
          }
        ],
        "by_section": [
          {
            "id": 3927,
            "name": "General",
            "selected": 45,
            "target": 45
          }
        ],
        "by_chapter": [
          {
            "id": 3535,
            "name": "Chapter 108",
            "selected": 18,
            "target": 18
          },
          {
            "id": 3536,
            "name": "Chapter 109",
            "selected": 16,
            "target": 16
          },
          {
            "id": 3537,
            "name": "Chapter 110",
            "selected": 11,
            "target": 11
          }
        ],
        "by_topic": [
          {
            "id": 3873,
            "name": "Topic 108",
            "selected": 18,
            "target": 0
          },
          {
            "id": 3874,
            "name": "Topic 109",
            "selected": 16,
            "target": 0
          },
          {
            "id": 3875,
            "name": "Topic 110",
            "selected": 11,
            "target": 0
          }
        ],
        "cells": [
          {
            "key": "chapter:3535|easy",
            "label": "Chapter 108 / Easy",
            "difficulty": "easy",
            "answer_type": null,
            "target": 6,
            "selected": 6,
            "status": "ok"
          },
          {
            "key": "chapter:3535|medium",
            "label": "Chapter 108 / Medium",
            "difficulty": "medium",
            "answer_type": null,
            "target": 9,
            "selected": 9,
            "status": "ok"
          },
          {
            "key": "chapter:3535|hard",
            "label": "Chapter 108 / Hard",
            "difficulty": "hard",
            "answer_type": null,
            "target": 3,
            "selected": 3,
            "status": "ok"
          }
        ],
        "warnings": []
      }
    ],
    "selected_total": 45,
    "target_total": 45
  }
}
```

Long lists are shortened to two entries in this example.

---

## Templates

A template stores the *pattern* of an exam: category, marking, duration, behaviour/result settings, instructions and parts (no questions, schedule or assignments).

### GET /exam_templates
Role: admin, teacher. Built-in templates first (`builtin: true`, ids `builtin:neet`, `builtin:mht_cet_pcm`, `builtin:jee_main`), then saved ones (numeric ids). Not paginated.

* NEET: 180 questions, 720 marks, +4 / -1, 200 minutes, parts Physics 45, Chemistry 45, Biology 90.
* MHT-CET (PCM): +1 / 0, 180 minutes, Physics 50, Chemistry 50, Mathematics 50 at +2 (200 marks).
* JEE Main: +4 / -1 MCQ with a numerical part per subject (+4, no negative): per subject 20 MCQ + 5 numerical, 75 questions, 300 marks, 180 minutes.

Example (`GET /api/v1/exam_templates` -> HTTP 200, from the request spec; ids are illustrative):

```json
{
  "data": [
    {
      "id": "builtin:neet",
      "name": "NEET (UG) full mock",
      "builtin": true,
      "description": "NEET pattern: 180 questions, 720 marks, +4 / -1, 200 minutes.",
      "config": {
        "category": "full_mock",
        "target_exam_code": "NEET",
        "total_questions": 180,
        "total_marks": 720,
        "marks_per_question": 4,
        "negative_marking": true,
        "negative_marks": 1,
        "numerical_negative": false,
        "duration_minutes": 200,
        "parts": [
          {
            "name": "Physics",
            "subject_name": "Physics",
            "question_count": 45,
            "duration_minutes": null,
            "marks_per_question": null,
            "negative_marks": null
          }
        ]
      },
      "creator": null,
      "created_at": null
    }
  ]
}
```

Long lists are shortened to two entries in this example.

### POST /exam_templates
Role: admin, teacher (an exam they manage). Body `{ "exam_id": 1, "name": "Weekly physics test" }`. HTTP 201. Use it with `POST /exams { template_id }`.

Example (`POST /api/v1/exam_templates` -> HTTP 201, from the request spec; ids are illustrative):

```json
{
  "data": {
    "id": 51,
    "name": "Weekly physics",
    "builtin": false,
    "description": null,
    "config": {
      "category": "full_mock",
      "total_questions": 20,
      "total_marks": 80.0,
      "marks_per_question": 4.0,
      "negative_marking": true,
      "negative_marks": 1.0,
      "multiple_scheme": "all_or_nothing",
      "numerical_negative": false,
      "duration_minutes": 60,
      "selection_mode": "manual",
      "instructions": "Read carefully",
      "target_exam_code": null,
      "settings": {
        "navigation": "sequential",
        "allow_back": true,
        "shuffle_questions": false,
        "shuffle_options": false,
        "early_submit": "allowed",
        "early_submit_after_minutes": null,
        "part_wise_timing": false,
        "part_switching": "free",
        "timer_mode": "continuous",
        "heartbeat_timeout_seconds": 30,
        "max_pauses": null,
        "max_paused_seconds": null,
        "count_marked_answered": true,
        "calculator": "basic",
        "scratchpad": true,
        "fullscreen_required": true,
        "tab_switch_limit": null,
        "auto_submit_on_violations": false,
        "watermark": true,
        "result_publish_mode": "scheduled",
        "result_visibility": "own_rank",
        "show_solutions": true,
        "show_answers": true,
        "allow_objections": false
      },
      "parts": [
        {
          "name": "Physics",
          "subject_id": 2840,
          "subject_name": "Physics",
          "question_count": 20,
          "duration_minutes": null,
          "marks_per_question": 4.0,
          "negative_marks": null
        }
      ]
    },
    "creator": {
      "id": 6451,
      "name": "User 81"
    },
    "created_at": "2026-10-16T00:24:52+05:30"
  }
}
```

### PATCH /exam_templates/:id
Role: admin, or the template's creator. Body `{ "name"?, "config"? }`. Returns the template.

### DELETE /exam_templates/:id
Role: admin, or the template's creator. HTTP 204. Built-in templates cannot be deleted (they have no numeric id: 404).

---

## Error codes

| HTTP | `code` | When |
| --- | --- | --- |
| 422 | `validation_failed` | `POST /exams/:id/publish` blocked by errors; `checks` has the checklist |
| 422 | `insufficient_pool` | generate cannot meet a rule with the chosen fallback; `shortages` explains |
| 422 | (none) | frozen after publishing, invalid values, duplicate / unusable questions, etc.; `errors` has the messages |
| 403 | (none) | not staff, teacher on someone else's exam, subject / batch outside the teacher's assignments |

## Reminders (background job)

`ExamReminderJob` runs every 5 minutes (`config/schedule.yml`) and calls `Exams::SendReminders`. For every rostered student of a published exam it sends an `exam_reminder` notification about 24 hours before the student's start (23 h to 24 h window) and about 1 hour before (up to 1 h), using the student's own start override when they have one.
Each reminder is claimed with an atomic update on `exam_students.reminder_24h_sent_at` / `reminder_1h_sent_at`, so it is sent exactly once per student even if runs overlap or repeat. An exam published less than 24 h before it starts gets only the 1 h reminder.

## Class and scope of an exam

An exam is for one or more classes and, for the single-subject categories, goes down the syllabus as far as its category says. It is sent with
`POST /exams` and `PATCH /exams/:id` (draft only) and returned on the exam detail as `grade_ids` and `scope`.

| Category | Classes | Scope fields to send |
| --- | --- | --- |
| `full_mock`, `custom` | one or more | none (cleared if sent) |
| `subject_test` | exactly one | `scope_subject_id` |
| `section_test` | exactly one | `scope_subject_id`, `scope_section_id` |
| `chapter_test` | exactly one | + `scope_chapter_id` |
| `topic_test` | exactly one | + `scope_topic_id` |

* Send `grade_ids: [..]` (an empty list clears them). Levels below the category's depth are cleared. The nodes must belong together (the subject
  taught in the class, the section in that subject and class, the chapter in the section, the topic in the chapter) and not be archived (422 with
  the reason otherwise). A single-subject exam still has exactly one part; its subject should be the scope's subject.
* An exam with neither class nor scope (older exams, or a client that sends neither) is left as it is and is not restricted.
* **Questions are kept inside the scope:** adding a question outside the class or scope is refused (422), random selection draws only from inside it,
  and the validation checklist has an `in_scope` check that lists strays.
* **Changing the class or scope** while questions are already chosen answers **409** with the number of questions that fall outside; send
  `remove_outside_scope: true` to remove them and save. Classes and scope cannot change once the exam is published.
* A question counts for a class when it is tagged for it, or when it has no class tag and its section belongs to the class.

