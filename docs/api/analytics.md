# Admin and teacher analytics, live monitoring, objections and exports API

Base path: `/api/v1`. All endpoints need `Authorization: Bearer <token>` and return JSON, except the `?format=` exports (files).
Envelope and conventions: see `docs/ARCHITECTURE.md` (success `{ "data": ... }`, lists add `"meta": { page, per_page, total, pages }`, errors `{ "errors": [...] }`,
decimals are JSON numbers, times are ISO-8601 with offset). Examples below are copied from the request specs
(`spec/requests/analytics/doc_examples_spec.rb`, run with `DOC_EXAMPLES=1`); ids are only illustrative and long lists are shortened to 3 items.

Status codes: `401` not signed in, `403` not allowed, `404` unknown record, `409` conflict (for example "no open attempt"), `422` validation error.

## Who may call what

| Role | Exams | People lists (students, rank list, drill-down, monitor, objections) | Aggregates (summary, breakdown, heat map) |
| --- | --- | --- | --- |
| admin | every exam | everybody | everything |
| teacher | only exams they created (`403` otherwise) | only students in the batches they work with (batches of their assigned classes that study their subject) | whole exam (the totals are not limited to their batches) |
| student | never (`403`) | never | never |

Batch, student and attendance reports for a teacher: the batch/student must be one of the batches they work with and only exams they created count.
Every check is server side.

## Common concepts

**Filters.** Everywhere an exam is analysed you can pass `location_id`, `grade_id` (the class), `batch_id` and `batch_type` (`standard|regular|integrated`). Each takes one value or
several (`location_id=1,2` or `location_id[]=1&location_id[]=2`): several values of one filter match any of them, different filters all have to match. A result belongs to the batch and
location stored on the result when it was first evaluated (falling back to the student's current batch). The `filters` echoed in responses show `null` (not set), the value itself (one value, a number for ids) or a list (several values). Ids must be whole numbers and batch types must match the batch type format; anything else, or a nested param such as `location_id[x]=1`, gives `422`. Teachers see only the classes and batches they teach (`GET /api/v1/classes` lists those only, and their batch reports are `403` for any other batch). The same holds for `GET /api/v1/batches` (index and show; `403` on show for a batch they do not teach). Teachers may announce only to their own batches (`POST`/`PATCH /api/v1/announcements`; see `docs/api/communication.md`).

**Accepted for now:** the location and class lookups (`GET /api/v1/locations`, `GET /api/v1/grades`) are organisation-wide for teachers too, so a teacher's location and class pickers list every name. Only the classes and batches are narrowed.

**Counted attempt.** A student's latest finished (`submitted` or `auto_submitted`) attempt that has a result. A retest therefore replaces the earlier attempt in
every statistic, rank and list. Students who never finished are not part of the score statistics.

**Definitions.**

| Name | Meaning |
| --- | --- |
| `participants` / `examinees` | students with a counted attempt (after filters) |
| attempted | responses with outcome `correct`, `wrong` or `partial` |
| skipped | `examinees x questions - attempted - dropped` |
| `attempt_rate` | attempted / (examinees x questions - dropped) x 100 |
| `accuracy` | correct / attempted x 100 |
| `avg_score` | marks awarded in the item / examinees |
| `avg_time_seconds` | mean `time_spent_seconds` over responses with time greater than 0 |
| `std_dev` | population standard deviation of the scores |
| `difficulty_index` p | correct / examinees (0 to 1; low = hard) |
| `discrimination_index` D | p(upper group) - p(lower group), -1 to 1. Groups: top and bottom `round(27% of examinees)` (at least 1) by score; ties are broken by attempt id. `null` with fewer than 2 examinees |

**Thresholds** (also in `Analytics::Thresholds`):

| Flag | Rule |
| --- | --- |
| `weak: true` | among items with at least 5 attempts, the lowest `ceil(25%)` by `accuracy` (ties at the cut-off included); needs 2 eligible items |
| `most_skipped` | at least 5 examinees and skipped / examinees >= 40% |
| `most_wrong` | at least 5 attempts and wrong / attempts >= 60% |
| `negative_discrimination` | at least 5 examinees and `discrimination_index` < 0 (strong students did worse than weak ones: suspect key or wording) |
| student report ratings | at least 3 attempted questions, then `weak` below 40% accuracy, `strong` from 70%, otherwise `average`; fewer than 3 is `insufficient` |

**Exports.** Add `?format=xlsx` (Excel), `?format=pdf` or `?format=csv` where listed. The response is a file download (`Content-Disposition: attachment`) of the whole
filtered list, not a page. Unknown formats give `422`.

---

# Exam analytics

## GET /exams/:exam_id/analytics/summary
Role: admin, teacher (own exams). Query: `location_id`, `grade_id`, `batch_id`, `batch_type`, `group_by=batch|location|batch_type`, `bucket_width` (score units, default
`(max_score - min(0, lowest)) / 10`), `list` (see below).

`roster`: `assigned` (on the exam roster), `started` (has an attempt), `submitted`, `auto_submitted`, `in_progress` (latest attempt open or paused; started =
submitted + auto_submitted + in_progress), `not_started` (no attempt) and `absent` (no attempt and the student's hard login time has passed).
`scores`: statistics of the counted attempts; `max_score` is passed through from the results (the exam's total marks when nothing is evaluated yet).
`histogram.buckets`: `[from, to)` with the last bucket inclusive; the range starts at 0 (or the lowest negative score).
`comparisons` (only with `group_by`): the same statistics per group (`id`, `name`, plus `location` for batches).

Example (`GET /api/v1/exams/1212/analytics/summary?group_by=batch` -> HTTP 200, from the request spec; lists shortened to 3 items):

```json
{
  "data": {
    "exam": {
      "id": 1212,
      "title": "NEET Mock 11",
      "status": "published",
      "phase": "closed",
      "total_marks": 20.0,
      "results_published": false
    },
    "filters": {
      "location_id": null,
      "grade_id": null,
      "batch_id": null,
      "batch_type": null
    },
    "roster": {
      "assigned": 13,
      "started": 11,
      "submitted": 9,
      "auto_submitted": 1,
      "in_progress": 1,
      "not_started": 2,
      "absent": 2
    },
    "scores": {
      "participants": 10,
      "highest": 15.0,
      "lowest": 2.0,
      "mean": 7.7,
      "median": 7.0,
      "std_dev": 4.29,
      "avg_accuracy": 58.67,
      "avg_time_seconds": 2130.0,
      "avg_score_pct": 38.5,
      "max_score": 20.0
    },
    "histogram": {
      "bucket_width": 2.0,
      "buckets": [
        {
          "from": 0.0,
          "to": 2.0,
          "count": 0
        },
        {
          "from": 2.0,
          "to": 4.0,
          "count": 2
        },
        {
          "from": 4.0,
          "to": 6.0,
          "count": 0
        }
      ]
    },
    "comparisons": [
      {
        "id": 2536,
        "name": "Batch A",
        "location": "Pune",
        "participants": 4,
        "highest": 15.0,
        "lowest": 7.0,
        "mean": 11.0,
        "median": 11.0,
        "std_dev": 4.0,
        "avg_accuracy": 73.34,
        "avg_time_seconds": 1950.0,
        "avg_score_pct": 55.0,
        "max_score": 20.0
      },
      {
        "id": 2537,
        "name": "Batch B",
        "location": "Pune",
        "participants": 3,
        "highest": 10.0,
        "lowest": 6.0,
        "mean": 7.67,
        "median": 7.0,
        "std_dev": 1.7,
        "avg_accuracy": 58.89,
        "avg_time_seconds": 2160.0,
        "avg_score_pct": 38.33,
        "max_score": 20.0
      },
      {
        "id": 2538,
        "name": "Batch C",
        "location": "Mumbai",
        "participants": 3,
        "highest": 6.0,
        "lowest": 2.0,
        "mean": 3.33,
        "median": 2.0,
        "std_dev": 1.89,
        "avg_accuracy": 38.89,
        "avg_time_seconds": 2340.0,
        "avg_score_pct": 16.67,
        "max_score": 20.0
      }
    ]
  }
}
```


### GET /exams/:exam_id/analytics/summary?list=...
`list` = `absent | not_started | started | submitted | auto_submitted | in_progress` returns the paginated student list (`page`, `per_page`; teachers only see
their batches). `status` is the latest attempt status or `not_started`. `?format=xlsx` exports it.

Example (`GET /api/v1/exams/1213/analytics/summary?list=absent` -> HTTP 200, from the request spec):

```json
{
  "data": [
    {
      "student": {
        "id": 11048,
        "name": "Absent 1",
        "username": "absent1",
        "roll_number": "11048"
      },
      "batch": {
        "id": 2539,
        "name": "Batch A",
        "batch_type": "regular"
      },
      "location": {
        "id": 1846,
        "name": "Pune"
      },
      "status": "not_started",
      "attempt_id": null,
      "started_at": null,
      "submitted_at": null,
      "compensatory_minutes": 0,
      "score": null,
      "max_score": null,
      "rank_overall": null
    },
    {
      "student": {
        "id": 11049,
        "name": "Absent 2",
        "username": "absent2",
        "roll_number": "11049"
      },
      "batch": {
        "id": 2539,
        "name": "Batch A",
        "batch_type": "regular"
      },
      "location": {
        "id": 1846,
        "name": "Pune"
      },
      "status": "not_started",
      "attempt_id": null,
      "started_at": null,
      "submitted_at": null,
      "compensatory_minutes": 0,
      "score": null,
      "max_score": null,
      "rank_overall": null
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


Forbidden example (teacher who did not create the exam, or a student):

Example (`GET /api/v1/exams/1219/analytics/summary` -> HTTP 403, from the request spec):

```json
{
  "errors": [
    "You are not allowed to do that."
  ]
}
```


## GET /exams/:exam_id/analytics/breakdown
Role: admin, teacher (own exams). Query: `level=part|section|chapter|topic|question` (default `chapter`), filters, `?format=xlsx|pdf`.

Every item has `id`, `name`, `parent` (the level above, for example the chapter of a topic), `question_count`, `max_score`, `attempted`, `correct`, `wrong`,
`partial`, `skipped`, `dropped`, `attempt_rate`, `accuracy`, `avg_score`, `avg_score_pct`, `avg_time_seconds` and `weak`. Rates are percentages (0 to 100) or `null`
when there is nothing to divide by. `examinees` is the number of counted attempts.

Example (`GET /api/v1/exams/1214/analytics/breakdown?level=chapter` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "exam": {
      "id": 1214,
      "title": "NEET Mock 11"
    },
    "level": "chapter",
    "filters": {
      "location_id": null,
      "grade_id": null,
      "batch_id": null,
      "batch_type": null
    },
    "examinees": 10,
    "items": [
      {
        "question_count": 2,
        "max_score": 8.0,
        "attempted": 17,
        "correct": 11,
        "wrong": 6,
        "partial": 0,
        "skipped": 3,
        "dropped": 0,
        "attempt_rate": 85.0,
        "accuracy": 64.71,
        "avg_score": 3.8,
        "avg_score_pct": 47.5,
        "avg_time_seconds": 45.0,
        "weak": false,
        "id": 3194,
        "name": "Kinematics",
        "parent": "General"
      },
      {
        "question_count": 1,
        "max_score": 4.0,
        "attempted": 7,
        "correct": 2,
        "wrong": 5,
        "partial": 0,
        "skipped": 3,
        "dropped": 0,
        "attempt_rate": 70.0,
        "accuracy": 28.57,
        "avg_score": 0.3,
        "avg_score_pct": 7.5,
        "avg_time_seconds": 54.0,
        "weak": true,
        "id": 3195,
        "name": "Optics",
        "parent": "General"
      },
      {
        "question_count": 2,
        "max_score": 8.0,
        "attempted": 14,
        "correct": 10,
        "wrong": 4,
        "partial": 0,
        "skipped": 6,
        "dropped": 0,
        "attempt_rate": 70.0,
        "accuracy": 71.43,
        "avg_score": 3.6,
        "avg_score_pct": 45.0,
        "avg_time_seconds": 36.0,
        "weak": false,
        "id": 3196,
        "name": "Organic",
        "parent": "General"
      }
    ]
  }
}
```


`level=question` adds per question: `exam_question_id`, `question_id`, `number` (position in the exam), `part`, `subject`, `section`, `chapter`, `topic`,
`answer_type`, `difficulty`, `marks`, `negative_marks`, `dropped_mode`, `key_changed`, `key`
(`correct_options` effective key, `original_correct_options`, `accepted_options` = options an objection added to a single-answer key, numeric key),
`difficulty_index`, `discrimination_index`, `flags` (`most_skipped`, `most_wrong`, `negative_discrimination`),
`option_distribution` (per option `label`, `count`, `percent`, `correct`, plus a final `skipped` entry; empty for numerical questions),
`numeric_distribution` (numerical questions: one bucket per distinct value up to 5 values, otherwise 5 equal-width buckets with `from`, `to`, `count`, `percent`)
and `question`: the `StudentQuestionSerializer` preview payload with the key (`question_image_url` is a short-lived signed URL, `correct_options`, ...).

Example (`GET /api/v1/exams/1215/analytics/breakdown?level=question&batch_type=regular` -> HTTP 200, from the request spec; lists shortened to 3 items):

```json
{
  "data": {
    "exam": {
      "id": 1215,
      "title": "NEET Mock 11"
    },
    "level": "question",
    "filters": {
      "location_id": null,
      "batch_id": null,
      "batch_type": "regular"
    },
    "examinees": 4,
    "items": [
      {
        "question_count": 1,
        "max_score": 4.0,
        "attempted": 4,
        "correct": 4,
        "wrong": 0,
        "partial": 0,
        "skipped": 0,
        "dropped": 0,
        "attempt_rate": 100.0,
        "accuracy": 100.0,
        "avg_score": 4.0,
        "avg_score_pct": 100.0,
        "avg_time_seconds": 30.0,
        "weak": false,
        "id": 5209,
        "exam_question_id": 5209,
        "question_id": 10134,
        "number": 1,
        "name": "Q1",
        "parent": "Physics",
        "part": {
          "id": 1899,
          "name": "Physics"
        },
        "subject": "Physics",
        "section": "General",
        "chapter": "Kinematics",
        "topic": "Velocity",
        "chapter_id": 3197,
        "topic_id": 4523,
        "answer_type": "single",
        "difficulty": "easy",
        "marks": 4.0,
        "negative_marks": 1.0,
        "dropped_mode": "none",
        "key_changed": false,
        "key": {
          "correct_options": [
            "A"
          ],
          "original_correct_options": [
            "A"
          ],
          "accepted_options": [],
          "numeric_answer": null,
          "numeric_min": null,
          "numeric_max": null
        },
        "difficulty_index": 1.0,
        "discrimination_index": 0.0,
        "flags": [],
        "option_distribution": [
          {
            "label": "A",
            "count": 4,
            "percent": 100.0,
            "correct": true
          },
          {
            "label": "B",
            "count": 0,
            "percent": 0.0,
            "correct": false
          },
          {
            "label": "C",
            "count": 0,
            "percent": 0.0,
            "correct": false
          }
        ],
        "numeric_distribution": [],
        "question": {
          "question_id": 10134,
          "question_version_id": 10152,
          "exam_question_id": 5209,
          "part_id": 1899,
          "number": 1,
          "answer_type": "single",
          "difficulty": "easy",
          "marks": 4.0,
          "negative_marks": 1.0,
          "display_mode": "text",
          "question_text": "Question 10134",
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
            }
          ],
          "correct_options": [
            "A"
          ],
          "numeric_answer": null,
          "numeric_min": null,
          "numeric_max": null
        }
      },
      {
        "question_count": 1,
        "max_score": 4.0,
        "attempted": 4,
        "correct": 4,
        "wrong": 0,
        "partial": 0,
        "skipped": 0,
        "dropped": 0,
        "attempt_rate": 100.0,
        "accuracy": 100.0,
        "avg_score": 4.0,
        "avg_score_pct": 100.0,
        "avg_time_seconds": 30.0,
        "weak": false,
        "id": 5210,
        "exam_question_id": 5210,
        "question_id": 10135,
        "number": 2,
        "name": "Q2",
        "parent": "Physics",
        "part": {
          "id": 1899,
          "name": "Physics"
        },
        "subject": "Physics",
        "section": "General",
        "chapter": "Kinematics",
        "topic": "Acceleration",
        "chapter_id": 3197,
        "topic_id": 4524,
        "answer_type": "single",
        "difficulty": "medium",
        "marks": 4.0,
        "negative_marks": 1.0,
        "dropped_mode": "none",
        "key_changed": false,
        "key": {
          "correct_options": [
            "B"
          ],
          "original_correct_options": [
            "B"
          ],
          "accepted_options": [],
          "numeric_answer": null,
          "numeric_min": null,
          "numeric_max": null
        },
        "difficulty_index": 1.0,
        "discrimination_index": 0.0,
        "flags": [],
        "option_distribution": [
          {
            "label": "A",
            "count": 0,
            "percent": 0.0,
            "correct": false
          },
          {
            "label": "B",
            "count": 4,
            "percent": 100.0,
            "correct": true
          },
          {
            "label": "C",
            "count": 0,
            "percent": 0.0,
            "correct": false
          }
        ],
        "numeric_distribution": [],
        "question": {
          "question_id": 10135,
          "question_version_id": 10153,
          "exam_question_id": 5210,
          "part_id": 1899,
          "number": 2,
          "answer_type": "single",
          "difficulty": "medium",
          "marks": 4.0,
          "negative_marks": 1.0,
          "display_mode": "text",
          "question_text": "Question 10135",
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
            }
          ],
          "correct_options": [
            "B"
          ],
          "numeric_answer": null,
          "numeric_min": null,
          "numeric_max": null
        }
      },
      {
        "question_count": 1,
        "max_score": 4.0,
        "attempted": 3,
        "correct": 2,
        "wrong": 1,
        "partial": 0,
        "skipped": 1,
        "dropped": 0,
        "attempt_rate": 75.0,
        "accuracy": 66.67,
        "avg_score": 1.75,
        "avg_score_pct": 43.75,
        "avg_time_seconds": 40.0,
        "weak": false,
        "id": 5211,
        "exam_question_id": 5211,
        "question_id": 10136,
        "number": 3,
        "name": "Q3",
        "parent": "Physics",
        "part": {
          "id": 1899,
          "name": "Physics"
        },
        "subject": "Physics",
        "section": "General",
        "chapter": "Optics",
        "topic": "Lenses",
        "chapter_id": 3198,
        "topic_id": 4525,
        "answer_type": "single",
        "difficulty": "hard",
        "marks": 4.0,
        "negative_marks": 1.0,
        "dropped_mode": "none",
        "key_changed": false,
        "key": {
          "correct_options": [
            "C"
          ],
          "original_correct_options": [
            "C"
          ],
          "accepted_options": [],
          "numeric_answer": null,
          "numeric_min": null,
          "numeric_max": null
        },
        "difficulty_index": 0.5,
        "discrimination_index": 1.0,
        "flags": [],
        "option_distribution": [
          {
            "label": "A",
            "count": 1,
            "percent": 25.0,
            "correct": false
          },
          {
            "label": "B",
            "count": 0,
            "percent": 0.0,
            "correct": false
          },
          {
            "label": "C",
            "count": 2,
            "percent": 50.0,
            "correct": true
          }
        ],
        "numeric_distribution": [],
        "question": {
          "question_id": 10136,
          "question_version_id": 10154,
          "exam_question_id": 5211,
          "part_id": 1899,
          "number": 3,
          "answer_type": "single",
          "difficulty": "hard",
          "marks": 4.0,
          "negative_marks": 1.0,
          "display_mode": "text",
          "question_text": "Question 10136",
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
            }
          ],
          "correct_options": [
            "C"
          ],
          "numeric_answer": null,
          "numeric_min": null,
          "numeric_max": null
        }
      }
    ]
  }
}
```


## GET /exams/:exam_id/analytics/questions/:exam_question_id/students
Role: admin, teacher (own exams; only students of their batches). Paginated. Query: `outcome` = `attempted` (default: correct, wrong, partial), `all`,
`skipped` (alias of `unattempted`), `correct`, `wrong`, `partial`, `unattempted`, `dropped`; `location_id`, `batch_id`, `batch_type`; `sort=name|time|marks|outcome`
and `dir=asc|desc`; `page`, `per_page`; `?format=xlsx|csv` exports the whole filtered list. `404` when the question is not in this exam.

Example (`GET /api/v1/exams/1216/analytics/questions/5216/students?outcome=wrong&per_page=3` -> HTTP 200, from the request spec):

```json
{
  "data": [
    {
      "student": {
        "id": 11095,
        "name": "Student 10",
        "username": "student10",
        "roll_number": "R010"
      },
      "batch": {
        "id": 2550,
        "name": "Batch C"
      },
      "location": "Mumbai",
      "attempt_id": 7533,
      "selected_options": [
        "B"
      ],
      "numeric_value": null,
      "outcome": "wrong",
      "marks_awarded": -1.0,
      "time_spent_seconds": 90,
      "response_status": "answered"
    },
    {
      "student": {
        "id": 11088,
        "name": "Student 3",
        "username": "student3",
        "roll_number": "R003"
      },
      "batch": {
        "id": 2548,
        "name": "Batch A"
      },
      "location": "Pune",
      "attempt_id": 7526,
      "selected_options": [
        "A"
      ],
      "numeric_value": null,
      "outcome": "wrong",
      "marks_awarded": -1.0,
      "time_spent_seconds": 90,
      "response_status": "answered"
    },
    {
      "student": {
        "id": 11090,
        "name": "Student 5",
        "username": "student5",
        "roll_number": "R005"
      },
      "batch": {
        "id": 2549,
        "name": "Batch B"
      },
      "location": "Pune",
      "attempt_id": 7528,
      "selected_options": [
        "D"
      ],
      "numeric_value": null,
      "outcome": "wrong",
      "marks_awarded": -1.0,
      "time_spent_seconds": 90,
      "response_status": "answered"
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 3,
    "total": 5,
    "pages": 2
  }
}
```


## GET /exams/:exam_id/analytics/rank_list
Role: admin, teacher (own exams; only students of their batches). Paginated. Query: filters, `q` (name, username or roll number), `sort=rank|score|name|accuracy|percentile|time`,
`dir`, `page`, `per_page`. `top=10` (max 100) returns the topper list instead (not paginated, no `meta`). `?format=xlsx|pdf` exports the filtered list (or the top list).
Ranks, percentile and `attempt_status` come from the evaluation engine (`rank_overall`, `rank_location`, `rank_batch`).

Example (`GET /api/v1/exams/1217/analytics/rank_list?per_page=3` -> HTTP 200, from the request spec):

```json
{
  "data": [
    {
      "result_id": 6913,
      "attempt_id": 7535,
      "rank_overall": 1,
      "rank_location": 1,
      "rank_batch": 1,
      "student": {
        "id": 11102,
        "name": "Student 1",
        "username": "student1",
        "roll_number": "R001"
      },
      "batch": {
        "id": 2551,
        "name": "Batch A",
        "batch_type": "regular"
      },
      "location": {
        "id": 1854,
        "name": "Pune"
      },
      "score": 15.0,
      "max_score": 20.0,
      "score_pct": 75.0,
      "percentile": 90.0,
      "accuracy": 80.0,
      "correct_count": 4,
      "wrong_count": 1,
      "partial_count": 0,
      "unattempted_count": 0,
      "time_taken_seconds": 1860,
      "attempt_status": "submitted"
    },
    {
      "result_id": 6914,
      "attempt_id": 7536,
      "rank_overall": 1,
      "rank_location": 1,
      "rank_batch": 1,
      "student": {
        "id": 11103,
        "name": "Student 2",
        "username": "student2",
        "roll_number": "R002"
      },
      "batch": {
        "id": 2551,
        "name": "Batch A",
        "batch_type": "regular"
      },
      "location": {
        "id": 1854,
        "name": "Pune"
      },
      "score": 15.0,
      "max_score": 20.0,
      "score_pct": 75.0,
      "percentile": 90.0,
      "accuracy": 80.0,
      "correct_count": 4,
      "wrong_count": 1,
      "partial_count": 0,
      "unattempted_count": 0,
      "time_taken_seconds": 1920,
      "attempt_status": "submitted"
    },
    {
      "result_id": 6917,
      "attempt_id": 7539,
      "rank_overall": 3,
      "rank_location": 3,
      "rank_batch": 1,
      "student": {
        "id": 11106,
        "name": "Student 5",
        "username": "student5",
        "roll_number": "R005"
      },
      "batch": {
        "id": 2552,
        "name": "Batch B",
        "batch_type": "integrated"
      },
      "location": {
        "id": 1854,
        "name": "Pune"
      },
      "score": 10.0,
      "max_score": 20.0,
      "score_pct": 50.0,
      "percentile": 70.0,
      "accuracy": 60.0,
      "correct_count": 3,
      "wrong_count": 2,
      "partial_count": 0,
      "unattempted_count": 0,
      "time_taken_seconds": 2100,
      "attempt_status": "submitted"
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 3,
    "total": 10,
    "pages": 4
  }
}
```


Topper list:

Example (`GET /api/v1/exams/1218/analytics/rank_list?top=2&batch_id=2555` -> HTTP 200, from the request spec):

```json
{
  "data": [
    {
      "result_id": 6927,
      "attempt_id": 7550,
      "rank_overall": 3,
      "rank_location": 3,
      "rank_batch": 1,
      "student": {
        "id": 11122,
        "name": "Student 5",
        "username": "student5",
        "roll_number": "R005"
      },
      "batch": {
        "id": 2555,
        "name": "Batch B",
        "batch_type": "integrated"
      },
      "location": {
        "id": 1856,
        "name": "Pune"
      },
      "score": 10.0,
      "max_score": 20.0,
      "score_pct": 50.0,
      "percentile": 70.0,
      "accuracy": 60.0,
      "correct_count": 3,
      "wrong_count": 2,
      "partial_count": 0,
      "unattempted_count": 0,
      "time_taken_seconds": 2100,
      "attempt_status": "submitted"
    },
    {
      "result_id": 6928,
      "attempt_id": 7551,
      "rank_overall": 4,
      "rank_location": 4,
      "rank_batch": 2,
      "student": {
        "id": 11123,
        "name": "Student 6",
        "username": "student6",
        "roll_number": "R006"
      },
      "batch": {
        "id": 2555,
        "name": "Batch B",
        "batch_type": "integrated"
      },
      "location": {
        "id": 1856,
        "name": "Pune"
      },
      "score": 7.0,
      "max_score": 20.0,
      "score_pct": 35.0,
      "percentile": 60.0,
      "accuracy": 66.67,
      "correct_count": 2,
      "wrong_count": 1,
      "partial_count": 0,
      "unattempted_count": 2,
      "time_taken_seconds": 2160,
      "attempt_status": "submitted"
    }
  ]
}
```


---

# Batch, student and participation reports (not tied to one exam)

An exam belongs to a batch when it is published, has started (`window_start_at` in the past) and at least one student currently in the batch is on its roster.

## GET /analytics/batches/:batch_id
Role: admin, teacher (their batches, their exams only). Query: `exams` (default 5, max 50: how many recent exams feed the heat map), `trend_exams` (default 20: how many exams
in `exams[]`), `?format=xlsx` (sheets "Exams" and "Chapters").

`exams[]` is chronological: `assigned` and `attempted` count the batch's students on the roster, `participation_rate` = attempted / assigned x 100, `avg_score_pct` is the
batch average of score / max score x 100. `participation_rate` at the top is attempted / assigned over all listed exams; `avg_score_pct` is weighted by participants.
`heatmap` = `{ exam_ids, chapters: [...], cells: [{ chapter_id, attempted, correct, accuracy }] }` (a missing cell means no data).

Example (`GET /api/v1/analytics/batches/2560?exams=5` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "batch": {
      "id": 2560,
      "name": "Batch A",
      "batch_type": "regular",
      "academic_year": "2026-27",
      "course": "NEET Pune",
      "grade": "Class 12",
      "location": {
        "id": 1860,
        "name": "Pune"
      },
      "students": 7
    },
    "participation_rate": 63.64,
    "avg_score_pct": 59.58,
    "exams": [
      {
        "exam_id": 1221,
        "title": "Chapter Test 3",
        "category": "custom",
        "date": "2026-10-11T00:24:24+05:30",
        "assigned": 4,
        "attempted": 2,
        "participation_rate": 50.0,
        "participants": 2,
        "avg_score": 5.5,
        "highest": 8.0,
        "max_score": 8.0,
        "avg_score_pct": 68.75
      },
      {
        "exam_id": 1220,
        "title": "NEET Mock 11",
        "category": "custom",
        "date": "2026-10-14T00:24:24+05:30",
        "assigned": 7,
        "attempted": 5,
        "participation_rate": 71.43,
        "participants": 4,
        "avg_score": 11.0,
        "highest": 15.0,
        "max_score": 20.0,
        "avg_score_pct": 55.0
      }
    ],
    "heatmap": {
      "exam_ids": [
        1221,
        1220
      ],
      "chapters": [
        {
          "id": 3212,
          "name": "Kinematics",
          "section": "General",
          "subject": "Physics"
        },
        {
          "id": 3213,
          "name": "Optics",
          "section": "General",
          "subject": "Physics"
        },
        {
          "id": 3214,
          "name": "Organic",
          "section": "General",
          "subject": "Chemistry"
        }
      ],
      "cells": [
        {
          "chapter_id": 3212,
          "attempted": 12,
          "correct": 11,
          "accuracy": 91.67
        },
        {
          "chapter_id": 3213,
          "attempted": 3,
          "correct": 2,
          "accuracy": 66.67
        },
        {
          "chapter_id": 3214,
          "attempted": 5,
          "correct": 2,
          "accuracy": 40.0
        }
      ]
    }
  }
}
```


## GET /analytics/heatmap
Role: admin, teacher (all batches must be theirs, else `403`). Query: `batch_ids[]` (required), `exams` (default 5 recent exams of each batch).
`cells` is the chapter x batch matrix (`batch_id`, `chapter_id`, `attempted`, `correct`, `accuracy` in percent); `batches[].exam_ids` lists the exams each batch was measured on.

Example (`GET /api/v1/analytics/heatmap?batch_ids[]=2563&batch_ids[]=2564&exams=5` -> HTTP 200, from the request spec; lists shortened to 3 items):

```json
{
  "data": {
    "batches": [
      {
        "id": 2563,
        "name": "Batch A",
        "batch_type": "regular",
        "exam_ids": [
          1223,
          1222
        ]
      },
      {
        "id": 2564,
        "name": "Batch B",
        "batch_type": "integrated",
        "exam_ids": [
          1223,
          1222
        ]
      }
    ],
    "chapters": [
      {
        "id": 3215,
        "name": "Kinematics",
        "section": "General",
        "subject": "Physics"
      },
      {
        "id": 3216,
        "name": "Optics",
        "section": "General",
        "subject": "Physics"
      },
      {
        "id": 3217,
        "name": "Organic",
        "section": "General",
        "subject": "Chemistry"
      }
    ],
    "cells": [
      {
        "batch_id": 2563,
        "chapter_id": 3215,
        "attempted": 12,
        "correct": 11,
        "accuracy": 91.67
      },
      {
        "batch_id": 2563,
        "chapter_id": 3216,
        "attempted": 3,
        "correct": 2,
        "accuracy": 66.67
      },
      {
        "batch_id": 2563,
        "chapter_id": 3217,
        "attempted": 5,
        "correct": 2,
        "accuracy": 40.0
      }
    ]
  }
}
```


## GET /analytics/students/:student_id
Role: admin, teacher (a student of their batches; only their exams are listed).

`exams[]` oldest first: score, `score_pct`, ranks, `percentile`, `accuracy` and `batch_avg_pct` (the batch's average on the same exam, for the "you vs batch" line).
`trend`: `direction` `up|down|flat|insufficient` (least-squares `slope` in score-percent points per exam, above +1 is up, below -1 is down), `delta` (latest minus the average
of the earlier ones) and the `points`. `chapters` / `topics` carry `accuracy` and `rating`; `weak_*` and `strong_*` list the 5 weakest / strongest rated items.
`attendance`: exams assigned (published, started) vs attempted.

Example (`GET /api/v1/analytics/students/11186` -> HTTP 200, from the request spec; lists shortened to 3 items):

```json
{
  "data": {
    "student": {
      "id": 11186,
      "name": "Student 5",
      "username": "student5",
      "roll_number": "R005",
      "batch": {
        "id": 2567,
        "name": "Batch B",
        "batch_type": "integrated"
      },
      "location": {
        "id": 1864,
        "name": "Pune"
      }
    },
    "summary": {
      "exams_taken": 2,
      "avg_score_pct": 12.5,
      "best_score_pct": 50.0,
      "latest_score_pct": 50.0
    },
    "exams": [
      {
        "exam_id": 1225,
        "title": "Chapter Test 3",
        "category": "custom",
        "date": "2026-10-11T00:24:25+05:30",
        "score": -2.0,
        "max_score": 8.0,
        "score_pct": -25.0,
        "rank_overall": 1,
        "rank_location": 1,
        "rank_batch": 1,
        "percentile": 50.0,
        "accuracy": 0.0,
        "batch_avg_pct": -25.0
      },
      {
        "exam_id": 1224,
        "title": "NEET Mock 11",
        "category": "custom",
        "date": "2026-10-14T00:24:25+05:30",
        "score": 10.0,
        "max_score": 20.0,
        "score_pct": 50.0,
        "rank_overall": 3,
        "rank_location": 3,
        "rank_batch": 1,
        "percentile": 70.0,
        "accuracy": 60.0,
        "batch_avg_pct": 38.33
      }
    ],
    "trend": {
      "direction": "up",
      "slope": 75.0,
      "delta": 75.0,
      "points": [
        -25.0,
        50.0
      ]
    },
    "chapters": [
      {
        "id": 3218,
        "name": "Kinematics",
        "parent": "General",
        "attempted": 4,
        "correct": 1,
        "accuracy": 25.0,
        "rating": "weak"
      },
      {
        "id": 3219,
        "name": "Optics",
        "parent": "General",
        "attempted": 1,
        "correct": 0,
        "accuracy": 0.0,
        "rating": "insufficient"
      },
      {
        "id": 3220,
        "name": "Organic",
        "parent": "General",
        "attempted": 2,
        "correct": 2,
        "accuracy": 100.0,
        "rating": "insufficient"
      }
    ],
    "topics": [
      {
        "id": 4559,
        "name": "Acceleration",
        "parent": "Kinematics",
        "attempted": 1,
        "correct": 0,
        "accuracy": 0.0,
        "rating": "insufficient"
      },
      {
        "id": 4561,
        "name": "Alkanes",
        "parent": "Organic",
        "attempted": 1,
        "correct": 1,
        "accuracy": 100.0,
        "rating": "insufficient"
      },
      {
        "id": 4562,
        "name": "Alkenes",
        "parent": "Organic",
        "attempted": 1,
        "correct": 1,
        "accuracy": 100.0,
        "rating": "insufficient"
      }
    ],
    "weak_chapters": [
      {
        "id": 3218,
        "name": "Kinematics",
        "parent": "General",
        "attempted": 4,
        "correct": 1,
        "accuracy": 25.0,
        "rating": "weak"
      }
    ],
    "strong_chapters": [],
    "weak_topics": [
      {
        "id": 4558,
        "name": "Velocity",
        "parent": "Kinematics",
        "attempted": 3,
        "correct": 1,
        "accuracy": 33.33,
        "rating": "weak"
      }
    ],
    "strong_topics": [],
    "attendance": {
      "assigned": 2,
      "attempted": 2,
      "absent": 0,
      "rate": 100.0
    }
  }
}
```


## GET /analytics/attendance
Role: admin, teacher. Query: `batch_id` (a teacher's batch; without it all visible batches), `from` and `to` (ISO dates, on the exams' `window_start_at`), `page`, `per_page`
(they page `data.students`; `meta` describes that list). `data.batches` is the per-batch summary.

Example (`GET /api/v1/analytics/attendance?batch_id=2569&per_page=3` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "batches": [
      {
        "id": 2569,
        "name": "Batch A",
        "batch_type": "regular",
        "location": "Pune",
        "students": 7,
        "exams": 2,
        "assigned": 11,
        "attempted": 7,
        "absent": 4,
        "participation_rate": 63.64
      }
    ],
    "students": [
      {
        "student": {
          "id": 11208,
          "name": "Absent 1",
          "roll_number": "11208"
        },
        "batch": {
          "id": 2569,
          "name": "Batch A"
        },
        "location": "Pune",
        "assigned": 1,
        "attempted": 0,
        "absent": 1,
        "rate": 0.0
      },
      {
        "student": {
          "id": 11209,
          "name": "Absent 2",
          "roll_number": "11209"
        },
        "batch": {
          "id": 2569,
          "name": "Batch A"
        },
        "location": "Pune",
        "assigned": 1,
        "attempted": 0,
        "absent": 1,
        "rate": 0.0
      },
      {
        "student": {
          "id": 11210,
          "name": "Running Student",
          "roll_number": "11210"
        },
        "batch": {
          "id": 2569,
          "name": "Batch A"
        },
        "location": "Pune",
        "assigned": 1,
        "attempted": 1,
        "absent": 0,
        "rate": 100.0
      }
    ]
  },
  "meta": {
    "page": 1,
    "per_page": 3,
    "total": 7,
    "pages": 3
  }
}
```


---

# Live monitoring

## GET /exams/:exam_id/monitor
Role: admin, teacher (own exams; only students of their batches). Query: `state`, `location_id`, `batch_id`, `batch_type`. Not paginated and built for polling (a fixed number of queries
whatever the roster size). `totals` always counts the whole filtered roster even when `state` narrows `students`.

States: `not_started`, `in_progress`, `paused`, `disconnected` (open attempt with no heartbeat for 2 x the exam's `heartbeat_timeout_seconds`), `submitted`, `auto_submitted`.
Per student: `answered` / `total_questions`, `current_part`, `remaining_seconds` (from `Attempts::Clock`, `null` without an open attempt), `last_heartbeat_at`, `seconds_since_heartbeat`,
`ip_address`, `user_agent`, `violation_count`, `pause_count`, `extra_seconds` (compensatory time already added), `compensatory_minutes` (set before the start) and
`retest_pending`.

Example (`GET /api/v1/exams/1228/monitor?state=in_progress` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "exam": {
      "id": 1228,
      "title": "NEET Mock 11",
      "phase": "open",
      "total_questions": 5,
      "heartbeat_timeout_seconds": 30,
      "timer_mode": "continuous"
    },
    "server_time": "2026-10-16T00:24:25+05:30",
    "totals": {
      "not_started": 2,
      "in_progress": 1,
      "paused": 0,
      "disconnected": 1,
      "submitted": 9,
      "auto_submitted": 1,
      "total": 14
    },
    "students": [
      {
        "student": {
          "id": 11226,
          "name": "Running Student",
          "username": "running",
          "roll_number": "11226"
        },
        "batch": {
          "id": 2572,
          "name": "Batch A"
        },
        "location": "Pune",
        "state": "in_progress",
        "attempt_id": 7634,
        "attempt_number": 1,
        "answered": 2,
        "total_questions": 5,
        "current_part": {
          "id": 1922,
          "name": "Chemistry"
        },
        "remaining_seconds": 3000,
        "started_at": "2026-10-16T00:14:25+05:30",
        "submitted_at": null,
        "last_heartbeat_at": "2026-10-16T00:24:22+05:30",
        "seconds_since_heartbeat": 4,
        "ip_address": "10.0.0.1",
        "user_agent": "RSpec",
        "violation_count": 1,
        "pause_count": 0,
        "extra_seconds": 0,
        "compensatory_minutes": 0,
        "retest_pending": false
      }
    ]
  }
}
```


With `?state=disconnected` the same shape is returned, `totals` stays complete:

Example (`GET /api/v1/exams/1229/monitor?state=disconnected` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "exam": {
      "id": 1229,
      "title": "NEET Mock 11",
      "phase": "open",
      "total_questions": 5,
      "heartbeat_timeout_seconds": 30,
      "timer_mode": "continuous"
    },
    "server_time": "2026-10-16T00:24:25+05:30",
    "totals": {
      "not_started": 2,
      "in_progress": 1,
      "paused": 0,
      "disconnected": 1,
      "submitted": 9,
      "auto_submitted": 1,
      "total": 14
    },
    "students": [
      {
        "student": {
          "id": 11244,
          "name": "Dropped Dee",
          "username": "an_student2",
          "roll_number": "11244"
        },
        "batch": {
          "id": 2576,
          "name": "Batch B"
        },
        "location": "Pune",
        "state": "disconnected",
        "attempt_id": 7647,
        "attempt_number": 1,
        "answered": 0,
        "total_questions": 5,
        "current_part": null,
        "remaining_seconds": 3060,
        "started_at": "2026-10-16T00:15:25+05:30",
        "submitted_at": null,
        "last_heartbeat_at": "2026-10-16T00:21:25+05:30",
        "seconds_since_heartbeat": 181,
        "ip_address": "10.1.1.9",
        "user_agent": "RSpec",
        "violation_count": 0,
        "pause_count": 0,
        "extra_seconds": 0,
        "compensatory_minutes": 0,
        "retest_pending": false
      }
    ]
  }
}
```


## POST /exams/:exam_id/students/:student_id/grant_time
Role: admin, teacher (own exam, student in their batch). Body `{ "minutes": 10, "allow_past_hard_end": false }` (`minutes` 1 to 600).
* Open attempt: `Attempts::Clock#grant_time!` (capped at the hard end unless `allow_past_hard_end`). `capped: true` when less than requested was applied.
* Not started: `ExamStudent#compensatory_minutes` grows (and `allow_past_hard_end` is stored); the attempt starts with that extra time. `mode: "roster"`.
* Already submitted: `409` (use a retest). Student not on the roster: `404`.
Logged as an `AttemptEvent` `time_granted` and as audit `monitoring.grant_time`.

Example (`POST /api/v1/exams/1230/students/11260/grant_time` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "mode": "attempt",
    "minutes": 10,
    "applied_seconds": 600,
    "capped": false,
    "student": {
      "student": {
        "id": 11260,
        "name": "Running Student",
        "username": "running",
        "roll_number": "11260"
      },
      "batch": {
        "id": 2578,
        "name": "Batch A"
      },
      "location": "Pune",
      "state": "in_progress",
      "attempt_id": 7658,
      "attempt_number": 1,
      "answered": 2,
      "total_questions": 5,
      "current_part": {
        "id": 1926,
        "name": "Chemistry"
      },
      "remaining_seconds": 3599,
      "started_at": "2026-10-16T00:14:25+05:30",
      "submitted_at": null,
      "last_heartbeat_at": "2026-10-16T00:24:22+05:30",
      "seconds_since_heartbeat": 4,
      "ip_address": "10.0.0.1",
      "user_agent": "RSpec",
      "violation_count": 1,
      "pause_count": 0,
      "extra_seconds": 600,
      "compensatory_minutes": 0,
      "retest_pending": false
    }
  }
}
```


Before the student has started:

Example (`POST /api/v1/exams/1231/students/11275/grant_time` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "mode": "roster",
    "minutes": 15,
    "applied_seconds": 900,
    "capped": false,
    "student": {
      "student": {
        "id": 11275,
        "name": "Absent 1",
        "username": "absent1",
        "roll_number": "11275"
      },
      "batch": {
        "id": 2581,
        "name": "Batch A"
      },
      "location": "Pune",
      "state": "not_started",
      "attempt_id": null,
      "attempt_number": null,
      "answered": 0,
      "total_questions": 5,
      "current_part": null,
      "remaining_seconds": null,
      "started_at": null,
      "submitted_at": null,
      "last_heartbeat_at": null,
      "seconds_since_heartbeat": null,
      "ip_address": null,
      "user_agent": null,
      "violation_count": 0,
      "pause_count": 0,
      "extra_seconds": 0,
      "compensatory_minutes": 15,
      "retest_pending": false
    }
  }
}
```


## POST /exams/:exam_id/students/:student_id/force_submit
Role: as above. Submits the open attempt through `Attempts::Finalizer` (reason `forced`, status becomes `auto_submitted`, evaluation follows). `409` without an open attempt.
Logged as `AttemptEvent` `force_submit` and audit `monitoring.force_submit`.

Example (`POST /api/v1/exams/1232/students/11294/force_submit` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "attempt_id": 7682,
    "status": "auto_submitted",
    "student": {
      "student": {
        "id": 11294,
        "name": "Running Student",
        "username": "running",
        "roll_number": "11294"
      },
      "batch": {
        "id": 2584,
        "name": "Batch A"
      },
      "location": "Pune",
      "state": "auto_submitted",
      "attempt_id": 7682,
      "attempt_number": 1,
      "answered": 2,
      "total_questions": 5,
      "current_part": {
        "id": 1930,
        "name": "Chemistry"
      },
      "remaining_seconds": null,
      "started_at": "2026-10-16T00:14:26+05:30",
      "submitted_at": "2026-10-16T00:24:26+05:30",
      "last_heartbeat_at": "2026-10-16T00:24:23+05:30",
      "seconds_since_heartbeat": 4,
      "ip_address": "10.0.0.1",
      "user_agent": "RSpec",
      "violation_count": 1,
      "pause_count": 0,
      "extra_seconds": 0,
      "compensatory_minutes": 0,
      "retest_pending": false
    }
  }
}
```


## POST /exams/:exam_id/students/:student_id/allow_reentry
Role: as above. For a stuck student: revokes every active login session of the student (`revoked_reason: admin_reentry`), detaches the attempt from the dead session
(`auth_session_id = null`) and, when the attempt is paused, resumes it through `Attempts::Resume` (pause credited like a normal resume). `409` without an open attempt.
Logged as `AttemptEvent` `session_replaced` (plus `resume`) and audit `monitoring.allow_reentry`.

Example (`POST /api/v1/exams/1233/students/11311/allow_reentry` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "revoked_sessions": 1,
    "resumed": false,
    "student": {
      "student": {
        "id": 11311,
        "name": "Running Student",
        "username": "running",
        "roll_number": "11311"
      },
      "batch": {
        "id": 2587,
        "name": "Batch A"
      },
      "location": "Pune",
      "state": "in_progress",
      "attempt_id": 7694,
      "attempt_number": 1,
      "answered": 2,
      "total_questions": 5,
      "current_part": {
        "id": 1932,
        "name": "Chemistry"
      },
      "remaining_seconds": 3000,
      "started_at": "2026-10-16T00:14:26+05:30",
      "submitted_at": null,
      "last_heartbeat_at": "2026-10-16T00:24:23+05:30",
      "seconds_since_heartbeat": 4,
      "ip_address": "10.0.0.1",
      "user_agent": "RSpec",
      "violation_count": 1,
      "pause_count": 0,
      "extra_seconds": 0,
      "compensatory_minutes": 0,
      "retest_pending": false
    }
  }
}
```


## POST /exams/:exam_id/students/:student_id/retest
Role: as above. Body `{ "window_start_at", "hard_login_at", "hard_end_at" }` (ISO-8601). Rules: `window_start_at < hard_login_at <= hard_end_at` and
`hard_end_at >= window_start_at + duration`. `409` while the student still has an open attempt (force-submit first).

Stored on `exam_students` (additive migration `20261015220001_add_retest_to_exam_students`):

| Column | Meaning |
| --- | --- |
| `window_start_override_at`, `hard_login_override_at`, `hard_end_override_at` | the student's own window (already used by `ExamStudent#window_start_at` etc.) |
| `retest_attempt_number` | `latest attempt_number + 1`; `null` when the student never started (then only the new window applies, `mode: "new_window"`) |
| `retest_allowed_from` | when staff granted it |

The student engine detects it in `Attempts::Eligibility#retest_pending?` (finished latest attempt and `retest_attempt_number > latest.attempt_number`); `Attempts::Start` creates attempt
number `retest_attempt_number` and clears the field. Analytics and ranks then use the new attempt. The student gets an `exam_retest` notification.

Example (`POST /api/v1/exams/1234/students/11323/retest` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "mode": "retest",
    "attempt_number": 2,
    "window_start_at": "2026-10-17T00:24:26+05:30",
    "hard_login_at": "2026-10-17T00:54:26+05:30",
    "hard_end_at": "2026-10-17T02:24:26+05:30",
    "student": {
      "student": {
        "id": 11323,
        "name": "Student 8",
        "username": "student8",
        "roll_number": "R008"
      },
      "batch": {
        "id": 2592,
        "name": "Batch C"
      },
      "location": "Mumbai",
      "state": "submitted",
      "attempt_id": 7703,
      "attempt_number": 1,
      "answered": 3,
      "total_questions": 5,
      "current_part": null,
      "remaining_seconds": null,
      "started_at": "2026-10-14T00:29:26+05:30",
      "submitted_at": "2026-10-14T01:09:26+05:30",
      "last_heartbeat_at": "2026-10-14T01:09:26+05:30",
      "seconds_since_heartbeat": 170101,
      "ip_address": "10.0.0.1",
      "user_agent": "RSpec",
      "violation_count": 0,
      "pause_count": 0,
      "extra_seconds": 0,
      "compensatory_minutes": 0,
      "retest_pending": true
    }
  }
}
```


## POST /exams/:exam_id/messages
Role: admin, teacher (own exam). Body `{ "student_ids": [1, 2], "title", "body" }`; without `student_ids` every student on the (visible) roster is messaged; ids outside the roster
(or outside a teacher's batches) are ignored. In-app notifications of kind `exam_message`, never emailed. Returns `{ "sent": n }` with `201`.

Example (`POST /api/v1/exams/1235/messages` -> HTTP 201, from the request spec):

```json
{
  "data": {
    "sent": 1
  }
}
```


---

# Objections and answer-key changes

## GET /exams/:exam_id/objections
Role: admin, teacher (own exams; only objections of students in their batches). Query: `status=pending|rejected|key_changed|multiple_accepted|dropped`. Not paginated; grouped by question
in exam order. `status` of a group is `pending` while any objection is open, otherwise the latest decision.

Example (`GET /api/v1/exams/1236/objections` -> HTTP 200, from the request spec; lists shortened to 3 items):

```json
{
  "data": [
    {
      "exam_question_id": 5304,
      "number": 3,
      "part": "Physics",
      "chapter": "Optics",
      "topic": "Lenses",
      "answer_type": "single",
      "count": 2,
      "pending_count": 2,
      "status": "pending",
      "dropped_mode": "none",
      "key_changed": false,
      "question": {
        "question_id": 10229,
        "question_version_id": 10247,
        "exam_question_id": 5304,
        "part_id": 1937,
        "number": 3,
        "answer_type": "single",
        "difficulty": "hard",
        "marks": 4.0,
        "negative_marks": 1.0,
        "display_mode": "text",
        "question_text": "Question 10229",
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
          }
        ],
        "correct_options": [
          "C"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      },
      "objections": [
        {
          "id": 423,
          "exam_question_id": 5304,
          "student": {
            "id": 11352,
            "name": "Student 3",
            "username": "student3",
            "roll_number": "R003",
            "batch": {
              "id": 2596,
              "name": "Batch A"
            }
          },
          "reason": "Option A is also correct (see NCERT p. 112).",
          "status": "pending",
          "resolution_note": null,
          "resolved_by": null,
          "resolved_at": null,
          "created_at": "2026-10-16T00:24:27+05:30"
        },
        {
          "id": 424,
          "exam_question_id": 5304,
          "student": {
            "id": 11353,
            "name": "Student 4",
            "username": "student4",
            "roll_number": "R004",
            "batch": {
              "id": 2596,
              "name": "Batch A"
            }
          },
          "reason": "The stem is ambiguous.",
          "status": "pending",
          "resolution_note": null,
          "resolved_by": null,
          "resolved_at": null,
          "created_at": "2026-10-16T00:24:27+05:30"
        }
      ]
    }
  ]
}
```


## POST /objections/:id/resolve
Role: admin, teacher (own exam). Body: `resolution` = `reject | change_key | accept_multiple | drop`, `note`, and per resolution:

| resolution | extra params | effect on the ExamQuestion |
| --- | --- | --- |
| `reject` | none | nothing changes; no re-evaluation |
| `change_key` | `correct_options: ["A"]` (single answer: exactly one) or, for numerical questions, `numeric_answer` or `numeric_min` + `numeric_max` | `key_override = { correct_options }` or `{ numeric_answer, numeric_min, numeric_max }`; clears a drop |
| `accept_multiple` | `correct_options: ["A", "B"]` (extra options that are also right) | single-answer questions only: `key_override.correct_options` becomes the current key plus the extras; the engine accepts a response when its chosen option is any of them |
| `drop` | `dropped_mode: full_marks` (default) or `excluded` | `dropped_mode` set: everybody gets the marks, or the question leaves the scoring |

All pending objections of the same question get the same outcome (status `rejected`, `key_changed`, `multiple_accepted`, `dropped`, with `resolution_note`, `resolved_by`, `resolved_at`).
Unless it is a `reject`, `Evaluation::ReevaluateExam` runs exactly once afterwards (after the changes are committed), then every student with a finished attempt receives an in-app
`answer_key_changed` notification (a `reject` notifies only the objectors, kind `objection_resolved`). Audited as `objection.<resolution>` on the exam question.
`409` when the objection was already resolved, `422` for invalid options/numbers, `403` for another teacher's exam.

Example (`POST /api/v1/objections/425/resolve` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "objection": {
      "id": 425,
      "exam_question_id": 5309,
      "student": {
        "id": 11368,
        "name": "Student 3",
        "username": "student3",
        "roll_number": "R003",
        "batch": {
          "id": 2599,
          "name": "Batch A"
        }
      },
      "reason": "Option A is also correct (see NCERT p. 112).",
      "status": "multiple_accepted",
      "resolution_note": "Both accepted.",
      "resolved_by": {
        "id": 11363,
        "name": "Admin One"
      },
      "resolved_at": "2026-10-16T00:24:27+05:30",
      "created_at": "2026-10-16T00:24:27+05:30"
    },
    "exam_question": {
      "id": 5309,
      "key_override": {
        "correct_options": [
          "A",
          "C"
        ]
      },
      "dropped_mode": "none",
      "key": {
        "correct_options": [
          "A",
          "C"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      }
    },
    "resolved_objection_ids": [
      425,
      426
    ],
    "reevaluated": true
  }
}
```


Validation error:

Example (`POST /api/v1/objections/429/resolve` -> HTTP 422, from the request spec):

```json
{
  "errors": [
    "Unknown option(s): Z. This question has A, B, C, D."
  ]
}
```


## POST /exams/:exam_id/questions/:exam_question_id/key
Role: admin, teacher (own exam). Direct key fix without an objection; same body as above with `resolution` = `change_key | accept_multiple | drop | reset`
(`reset` clears `key_override` and the drop). Pending objections of the question are resolved with the matching status and the same re-evaluation and notifications follow.
Audited as `exam_question.key_<resolution>`.

Example (`POST /api/v1/exams/1238/questions/5312/key` -> HTTP 200, from the request spec):

```json
{
  "data": {
    "exam_question": {
      "id": 5312,
      "key_override": null,
      "dropped_mode": "full_marks",
      "key": {
        "correct_options": [
          "A"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      }
    },
    "resolved_objection_ids": [],
    "reevaluated": true
  }
}
```


---

# Exports summary

| Endpoint | Formats | File |
| --- | --- | --- |
| `GET /exams/:id/analytics/rank_list` | `xlsx`, `pdf` | rank list or top list |
| `GET /exams/:id/analytics/breakdown` | `xlsx`, `pdf` | question analytics (any level) |
| `GET /exams/:id/analytics/questions/:eq/students` | `xlsx`, `csv` | drill-down student list |
| `GET /exams/:id/analytics/summary?list=...` | `xlsx` | student list (absent, submitted, ...) |
| `GET /analytics/batches/:id` | `xlsx` | batch report |

Content types: `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`, `application/pdf`, `text/csv`. Cells that would be read as formulas are prefixed with `'`, roll numbers stay text.
PDFs use the built-in Latin-1 font: other characters print as `?`.
