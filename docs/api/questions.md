# Question bank API

Base path: `/api/v1`. All requests need `Authorization: Bearer <token>`. Conventions (envelope, errors, pagination, snake_case, decimals as numbers)
are in `docs/ARCHITECTURE.md`. Taxonomy endpoints are in `docs/api/taxonomy.md`.

## Who may call what

| Action | Admin | Teacher | Student |
| --- | --- | --- | --- |
| Browse, search, facets, detail, versions, preview, duplicates, tagging queue | yes (every subject) | only questions of subjects in their `teacher_subjects`: any class, any author, drafts included. A question of another subject is 404, a list or facet count leaves it out | 403 |
| Create, duplicate, edit, bulk upload, answer-key import, mark ready, archive/unarchive, re-run OCR | yes | only for subjects in their `teacher_subjects` (any other question is 404 as it is not visible to them) | 403 |
| Flag for review | yes | yes, any question they can see | 403 |
| Delete | yes (if never used) | only their own, never-used questions in their subjects | 403 |
| Bulk update | yes | per question, same subject rule (failures are reported per id) | 403 |

A teacher with no subjects assigned sees an empty bank. An admin who also teaches (`also_teaches`) is still an admin: every subject is visible; the web app only narrows their list to their own subjects by default (an optional filter they can remove).

All mutations are audited (`question.created`, `question.updated`, ...).

## Concepts

* **Question** holds the tags and status. **QuestionVersion** holds the content and the answer key. Content/answer-key edits create a new version;
  exams keep the `question_version_id` they were built with.
* **Status**: `draft`, `ready`, `needs_review`, `archived`. Only `ready` + `nature: objective` + a non-subjective answer type can be used in exams
  (`Question.usable_in_exams`; filter the bank with `usable_in_exams=true`). A subjective question may be saved as `ready` in the bank but is never usable in exams.
* **`ready` requires** (422 otherwise, one message per problem):
  * single-correct: exactly 1 correct option, inside `option_count` (A..F, 2-6 options)
  * multiple-correct: at least 1 correct option, all inside `option_count`, no duplicates
  * numerical: an exact `numeric_answer` OR `numeric_min` + `numeric_max` with `min <= max` (not both forms)
  * `option_mode=separate` (single/multiple): text or an image for every option A..`option_count`
  * a question image or `question_text`, and at least one target exam
  * subjective: nothing extra
  Drafts only need internally consistent values (labels inside `option_count`, `min <= max`).
* **Images**: the untouched upload is kept in `original_image`; `question_image` is a processed copy (auto-orient, whitespace trimmed, width limited to 1600 px,
  compressed). If processing fails the original is used. Only PNG, JPEG, WebP and GIF are accepted (checked from the file bytes, max 15 MB each).
  All image URLs are short-lived signed URLs.
* **OCR**: after an image is uploaded, `QuestionOcrJob` runs Tesseract in the background. `ocr_status`: `pending` -> `done` | `failed` | `unavailable`
  (Tesseract missing, or no image). The text is stored as `ocr_text` and, only when `question_text` is still empty, a LaTeX-converted stem is suggested as `question_text`.
* **Live read before saving**: `POST /questions/ocr_preview` (multipart `image`, staff) reads an image that is not saved yet and returns `{ data: { status, ocr_text, suggestion: { stem, options: [{label, body_text}] } } }` (`status` is `done`, `failed` or `unavailable`; nothing is stored). The question form calls it as soon as an image is attached. `422` when the file is not an image or is over 15 MB.
  Students always see the image unless `display_mode` is `text` or `both`.
* **Upload batch**: bulk uploads get a token. It is stored as a hidden `batch:<token>` tag (no schema change). It never appears in `tags`; the list rows expose it as `upload_batch`.

## Question object (list row)

```json
{
  "id": 937,
  "status": "ready",
  "review_reason": null,
  "tags": [
    "pyq",
    "algae"
  ],
  "upload_batch": null,
  "difficulty": "hard",
  "nature": "objective",
  "answer_type": "single",
  "source": "NEET 2023",
  "year": 2023,
  "subject": {
    "id": 655,
    "name": "Biology"
  },
  "section": {
    "id": 1233,
    "name": "Botany"
  },
  "chapter": {
    "id": 638,
    "name": "Plant Kingdom"
  },
  "topic": {
    "id": 689,
    "name": "Algae"
  },
  "target_exams": [
    {
      "id": 444,
      "name": "NEET",
      "code": "NEET"
    }
  ],
  "grade_ids": [
    269
  ],
  "usage_count": 0,
  "last_used_at": null,
  "attempt_count": 0,
  "accuracy": null,
  "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
  "question_text": "Which of the following algae is the commercial source of agar used in microbiology laboratories",
  "version_number": 2,
  "ocr_status": "pending",
  "created_by": {
    "id": 1193,
    "name": "Asha Admin"
  },
  "created_at": "2026-10-16T00:11:00+05:30",
  "updated_at": "2026-10-16T00:11:00+05:30",
  "can_edit": true
}
```

Fields: `id`, `status`, `review_reason`, `tags`, `upload_batch`, `difficulty` (`easy|medium|hard`), `nature` (`objective|subjective`),
`answer_type` (`single|multiple|numerical|subjective`), `source`, `year`, `subject`/`section`/`chapter`/`topic` (`{id, name}`), `target_exams`
(`[{id, name, code}]`), `grade_ids`, `usage_count`, `last_used_at`, `attempt_count`, `accuracy` (percent as a number or `null`), `question_image_url`
(thumbnail source, `null` for text-only questions), `question_text`, `version_number`, `ocr_status`, `created_by`, `created_at`, `updated_at`,
`can_edit` (whether the current user may edit it).

## GET /questions

Role: admin, teacher. Paginated (`page`, `per_page`, max 200): `{ "data": [row, ...], "meta": { page, per_page, total, pages } }`.
Archived questions are hidden unless `status[]=archived` or `include_archived=true` is passed.

Filters (arrays: repeat `name[]=1&name[]=2` or send a comma separated string):

| Param | Meaning |
| --- | --- |
| `subject_id`, `section_id`, `chapter_id`, `topic_id` | scalar or array form (`subject_ids[]`, `section_ids[]`, `chapter_ids[]`, `topic_ids[]`) |
| `target_exam_ids[]` | any of these target exams |
| `difficulty[]`, `answer_type[]`, `status[]`, `nature` | exact values |
| `grade_id` | questions tagged for that class |
| `source` | case-insensitive contains |
| `year` / `year[]` | exact year(s) |
| `tag` | has this tag (exact) |
| `created_by_id` | creator |
| `created_from`, `created_to` | dates or times (a bare `created_to` date includes that whole day) |
| `used` | `true` = used in at least one exam, `false` = never used |
| `last_used_before` | last used before this date, or never used |
| `accuracy_min`, `accuracy_max` | percent, only questions with attempts |
| `q` | every word must appear in question text, OCR text, tags or source (a number also matches the question id) |
| `usable_in_exams` | `true` = ready, objective, non-subjective |
| `ids[]`, `exclude_ids[]` | restrict to / exclude question ids |

Sorting: `sort` = `created_at` (default) \| `last_used_at` \| `usage_count` \| `accuracy` \| `difficulty` (easy < medium < hard), `dir` = `asc` \| `desc` (default).
Missing values (never used, no attempts) sort last.

```json
{
  "data": [
    {
      "id": 937,
      "status": "ready",
      "review_reason": null,
      "tags": [
        "pyq",
        "algae"
      ],
      "upload_batch": null,
      "difficulty": "hard",
      "nature": "objective",
      "answer_type": "single",
      "source": "NEET 2023",
      "year": 2023,
      "subject": {
        "id": 655,
        "name": "Biology"
      },
      "section": {
        "id": 1233,
        "name": "Botany"
      },
      "chapter": {
        "id": 638,
        "name": "Plant Kingdom"
      },
      "topic": {
        "id": 689,
        "name": "Algae"
      },
      "target_exams": [
        {
          "id": 444,
          "name": "NEET",
          "code": "NEET"
        }
      ],
      "grade_ids": [
        269
      ],
      "usage_count": 0,
      "last_used_at": null,
      "attempt_count": 0,
      "accuracy": null,
      "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "question_text": "Which of the following algae is the commercial source of agar used in microbiology laboratories",
      "version_number": 2,
      "ocr_status": "pending",
      "created_by": {
        "id": 1193,
        "name": "Asha Admin"
      },
      "created_at": "2026-10-16T00:11:00+05:30",
      "updated_at": "2026-10-16T00:11:00+05:30",
      "can_edit": true
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 20,
    "total": 1,
    "pages": 1
  }
}
```

## GET /questions/facets

Role: admin, teacher. Accepts exactly the same filter params as `GET /questions` and counts over the same filtered set.
`children` lists the next taxonomy level below the deepest taxonomy filter (no filter: subjects; `subject_id`: sections; `section_id`: chapters;
`chapter_id`: topics; `topic_id`: the topics themselves), only nodes that have questions, each with its difficulty split, which is what the
"Algae: 142 (Easy 50, Medium 70, Hard 22)" display needs.

```json
{
  "data": {
    "total": 1,
    "difficulty": {
      "easy": 0,
      "medium": 0,
      "hard": 1
    },
    "answer_type": {
      "single": 1,
      "multiple": 0,
      "numerical": 0,
      "subjective": 0
    },
    "status": {
      "draft": 0,
      "ready": 1,
      "needs_review": 0,
      "archived": 0
    },
    "target_exams": [
      {
        "id": 444,
        "name": "NEET",
        "code": "NEET",
        "count": 1
      }
    ],
    "level": "topic",
    "children": [
      {
        "id": 689,
        "name": "Algae",
        "count": 1,
        "difficulty": {
          "easy": 0,
          "medium": 0,
          "hard": 1
        }
      }
    ]
  }
}
```

## GET /questions/:id

Role: admin, teacher. Full detail: the list row plus `version` (current version content and answer key), `versions` (history), `exams`
(exams that used this question, with the exact `question_version_id` they use) and `stats`.
`version.ocr_suggestion` (when OCR text exists) holds the detected stem and options already converted with the LaTeX heuristics, to show next to the image.

```json
{
  "data": {
    "id": 937,
    "status": "ready",
    "review_reason": null,
    "tags": [
      "pyq",
      "algae"
    ],
    "upload_batch": null,
    "difficulty": "hard",
    "nature": "objective",
    "answer_type": "single",
    "source": "NEET 2023",
    "year": 2023,
    "subject": {
      "id": 655,
      "name": "Biology"
    },
    "section": {
      "id": 1233,
      "name": "Botany"
    },
    "chapter": {
      "id": 638,
      "name": "Plant Kingdom"
    },
    "topic": {
      "id": 689,
      "name": "Algae"
    },
    "target_exams": [
      {
        "id": 444,
        "name": "NEET",
        "code": "NEET"
      }
    ],
    "grade_ids": [
      269
    ],
    "usage_count": 0,
    "last_used_at": null,
    "attempt_count": 0,
    "accuracy": null,
    "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
    "question_text": null,
    "version_number": 2,
    "ocr_status": "pending",
    "created_by": {
      "id": 1193,
      "name": "Asha Admin"
    },
    "created_at": "2026-10-16T00:11:00+05:30",
    "updated_at": "2026-10-16T00:11:00+05:30",
    "can_edit": true,
    "version": {
      "id": 982,
      "version_number": 2,
      "display_mode": "image",
      "option_mode": "in_image",
      "option_count": 4,
      "question_text": null,
      "ocr_text": "1. Which alga yields agar?\n(A) Gelidium\n(B) Chlorella\n(C) Volvox\n(D) Spirogyra",
      "ocr_suggestion": {
        "stem": "Which alga yields agar?",
        "options": [
          {
            "label": "A",
            "body_text": "Gelidium"
          },
          {
            "label": "B",
            "body_text": "Chlorella"
          },
          {
            "label": "C",
            "body_text": "Volvox"
          },
          {
            "label": "D",
            "body_text": "Spirogyra"
          }
        ]
      },
      "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "original_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "reference_images": [
        {
          "id": 897,
          "url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/fig.png"
        }
      ],
      "options": [],
      "answer_key": {
        "correct_options": [
          "C"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      },
      "solution_text": "Agar comes from red algae.",
      "solution_image_url": null,
      "model_answer": null,
      "change_note": "Key corrected",
      "created_by": {
        "id": 1193,
        "name": "Asha Admin"
      },
      "created_at": "2026-10-16T00:11:00+05:30"
    },
    "versions": [
      {
        "id": 981,
        "version_number": 1,
        "change_note": null,
        "created_by": {
          "id": 1193,
          "name": "Asha Admin"
        },
        "created_at": "2026-10-16T00:11:00+05:30",
        "current": false
      },
      {
        "id": 982,
        "version_number": 2,
        "change_note": "Key corrected",
        "created_by": {
          "id": 1193,
          "name": "Asha Admin"
        },
        "created_at": "2026-10-16T00:11:00+05:30",
        "current": true
      }
    ],
    "exams": [],
    "stats": {
      "usage_count": 0,
      "last_used_at": null,
      "attempt_count": 0,
      "correct_count": 0,
      "accuracy": null
    }
  }
}
```

## POST /questions

Role: admin, teacher (assigned subjects). `multipart/form-data` (or JSON when no files). Section, chapter and subject follow from `topic_id`.
Response 201 with the same body as `GET /questions/:id`. Creates version 1 and queues OCR when an image was uploaded.

| Field | Notes |
| --- | --- |
| `topic_id` | required, must be active (and so must its chapter, section and subject) |
| `nature` | `objective` (default) or `subjective` (forces `answer_type: subjective`) |
| `answer_type` | `single` (default), `multiple`, `numerical`, `subjective` |
| `difficulty` | `easy`, `medium` (default), `hard` |
| `target_exam_ids[]`, `grade_ids[]` | unknown ids give 422 |
| `source`, `year`, `tags[]` | optional |
| `status` | `draft` (default) or `ready` (validated, see above) |
| `display_mode` | `image` (default), `text`, `both` |
| `option_mode` | `in_image` (default) or `separate` |
| `option_count` | 2..6 (default 4) |
| `correct_options[]` | e.g. `correct_options[]=A&correct_options[]=C` or `"A,C"` |
| `numeric_answer` or `numeric_min` + `numeric_max` | numerical questions |
| `question_text`, `solution_text`, `model_answer` | text fields |
| `options[][label]`, `options[][body_text]`, `options[][image]` | when `option_mode=separate`; also accepted as `options[0][label]` or a JSON array |
| `question_image`, `solution_image` | single files |
| `reference_images[]` | any number of files |
| `change_note` | stored on the version |

```json
{
  "data": {
    "id": 937,
    "status": "ready",
    "review_reason": null,
    "tags": [
      "pyq"
    ],
    "upload_batch": null,
    "difficulty": "medium",
    "nature": "objective",
    "answer_type": "single",
    "source": "NEET 2023",
    "year": 2023,
    "subject": {
      "id": 655,
      "name": "Biology"
    },
    "section": {
      "id": 1233,
      "name": "Botany"
    },
    "chapter": {
      "id": 638,
      "name": "Plant Kingdom"
    },
    "topic": {
      "id": 689,
      "name": "Algae"
    },
    "target_exams": [
      {
        "id": 444,
        "name": "NEET",
        "code": "NEET"
      }
    ],
    "grade_ids": [
      269
    ],
    "usage_count": 0,
    "last_used_at": null,
    "attempt_count": 0,
    "accuracy": null,
    "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
    "question_text": null,
    "version_number": 1,
    "ocr_status": "pending",
    "created_by": {
      "id": 1193,
      "name": "Asha Admin"
    },
    "created_at": "2026-10-16T00:11:00+05:30",
    "updated_at": "2026-10-16T00:11:00+05:30",
    "can_edit": true,
    "version": {
      "id": 981,
      "version_number": 1,
      "display_mode": "image",
      "option_mode": "in_image",
      "option_count": 4,
      "question_text": null,
      "ocr_text": null,
      "ocr_suggestion": null,
      "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "original_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "reference_images": [
        {
          "id": 894,
          "url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/fig.png"
        }
      ],
      "options": [],
      "answer_key": {
        "correct_options": [
          "B"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      },
      "solution_text": "Agar comes from red algae.",
      "solution_image_url": null,
      "model_answer": null,
      "change_note": null,
      "created_by": {
        "id": 1193,
        "name": "Asha Admin"
      },
      "created_at": "2026-10-16T00:11:00+05:30"
    },
    "versions": [
      {
        "id": 981,
        "version_number": 1,
        "change_note": null,
        "created_by": {
          "id": 1193,
          "name": "Asha Admin"
        },
        "created_at": "2026-10-16T00:11:00+05:30",
        "current": true
      }
    ],
    "exams": [],
    "stats": {
      "usage_count": 0,
      "last_used_at": null,
      "attempt_count": 0,
      "correct_count": 0,
      "accuracy": null
    }
  }
}
```

Validation failure (nothing is created):

```json
{
  "errors": [
    "Choose at least 1 correct option.",
    "Add the question image or question text.",
    "Choose at least one target exam."
  ]
}
```

## PATCH /questions/:id

Role: admin, teacher (assigned subjects; moving to another topic needs that subject too). Same fields as create (all optional) plus
`remove_reference_image_ids[]` (ids from `version.reference_images`), `remove_solution_image=true`, and per option `remove_image=true`.

* **Metadata only** (`tags`, `difficulty`, `topic_id`, `target_exam_ids`, `grade_ids`, `source`, `year`, `status`) updates the question; no new version.
  Replacing `tags` keeps the hidden batch tag. `status` may be `draft` or `ready` (use the action endpoints for the other states).
* **Content / answer key** (`question_image`, `question_text`, `options`, `correct_options`, numeric fields, `solution_*`, `model_answer`, `display_mode`,
  `option_mode`, `option_count`, `reference_images`, `answer_type`, `nature`) creates a **new version** and moves `current_version_id`. Files that are not replaced
  are re-used (the same stored image). A form re-sent with unchanged values creates no new version. A new `question_image` resets `ocr_status` to `pending` and queues OCR.
* A change that leaves a `ready` question with an incomplete key returns 422 unless the same request sets `status: draft`.
* `change_note` is saved on the new version.

```json
{
  "data": {
    "id": 937,
    "status": "ready",
    "review_reason": null,
    "tags": [
      "pyq"
    ],
    "upload_batch": null,
    "difficulty": "medium",
    "nature": "objective",
    "answer_type": "single",
    "source": "NEET 2023",
    "year": 2023,
    "subject": {
      "id": 655,
      "name": "Biology"
    },
    "section": {
      "id": 1233,
      "name": "Botany"
    },
    "chapter": {
      "id": 638,
      "name": "Plant Kingdom"
    },
    "topic": {
      "id": 689,
      "name": "Algae"
    },
    "target_exams": [
      {
        "id": 444,
        "name": "NEET",
        "code": "NEET"
      }
    ],
    "grade_ids": [
      269
    ],
    "usage_count": 0,
    "last_used_at": null,
    "attempt_count": 0,
    "accuracy": null,
    "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
    "question_text": null,
    "version_number": 2,
    "ocr_status": "pending",
    "created_by": {
      "id": 1193,
      "name": "Asha Admin"
    },
    "created_at": "2026-10-16T00:11:00+05:30",
    "updated_at": "2026-10-16T00:11:00+05:30",
    "can_edit": true,
    "version": {
      "id": 982,
      "version_number": 2,
      "display_mode": "image",
      "option_mode": "in_image",
      "option_count": 4,
      "question_text": null,
      "ocr_text": null,
      "ocr_suggestion": null,
      "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "original_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
      "reference_images": [
        {
          "id": 897,
          "url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/fig.png"
        }
      ],
      "options": [],
      "answer_key": {
        "correct_options": [
          "C"
        ],
        "numeric_answer": null,
        "numeric_min": null,
        "numeric_max": null
      },
      "solution_text": "Agar comes from red algae.",
      "solution_image_url": null,
      "model_answer": null,
      "change_note": "Key corrected",
      "created_by": {
        "id": 1193,
        "name": "Asha Admin"
      },
      "created_at": "2026-10-16T00:11:00+05:30"
    },
    "versions": [
      {
        "id": 981,
        "version_number": 1,
        "change_note": null,
        "created_by": {
          "id": 1193,
          "name": "Asha Admin"
        },
        "created_at": "2026-10-16T00:11:00+05:30",
        "current": false
      },
      {
        "id": 982,
        "version_number": 2,
        "change_note": "Key corrected",
        "created_by": {
          "id": 1193,
          "name": "Asha Admin"
        },
        "created_at": "2026-10-16T00:11:00+05:30",
        "current": true
      }
    ],
    "exams": [],
    "stats": {
      "usage_count": 0,
      "last_used_at": null,
      "attempt_count": 0,
      "correct_count": 0,
      "accuracy": null
    }
  }
}
```

## GET /questions/:id/versions

Role: admin, teacher. `{ "data": [version, ...] }`, newest first. Each version has the same shape as `data.version` above plus `current` (boolean).

## GET /questions/:id/preview

Role: admin, teacher. Optional `version_id` (default: current version). `data` is exactly what `StudentQuestionSerializer` sends to a student
(no key, no solution); `answer_key` is extra and for staff only.

```json
{
  "data": {
    "question_id": 937,
    "question_version_id": 982,
    "exam_question_id": null,
    "part_id": null,
    "number": 1,
    "answer_type": "single",
    "difficulty": "hard",
    "marks": null,
    "negative_marks": null,
    "display_mode": "image",
    "question_text": null,
    "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/q1.png",
    "reference_image_urls": [
      "http://localhost:3000/rails/active_storage/disk/<signed-token>/fig.png"
    ],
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
      {
        "label": "D",
        "display_label": "D"
      }
    ]
  },
  "answer_key": {
    "correct_options": [
      "C"
    ],
    "numeric_answer": null,
    "numeric_min": null,
    "numeric_max": null,
    "solution_text": "Agar comes from red algae.",
    "solution_image_url": null
  }
}
```

## GET /questions/:id/duplicates

Role: admin, teacher. Similar questions by pg_trgm similarity of OCR text / question text, score >= 0.5, best first, archived questions excluded.
Returns `[]` when the question has no text yet (wait for OCR). Each item: `{ "similarity": 0.83, "question": <list row> }`.

```json
{
  "data": [
    {
      "similarity": 0.946,
      "question": {
        "id": 960,
        "status": "draft",
        "review_reason": null,
        "tags": [],
        "upload_batch": null,
        "difficulty": "medium",
        "nature": "objective",
        "answer_type": "single",
        "source": null,
        "year": null,
        "subject": {
          "id": 670,
          "name": "Subject 1"
        },
        "section": {
          "id": 1263,
          "name": "Section 1"
        },
        "chapter": {
          "id": 653,
          "name": "Chapter 1"
        },
        "topic": {
          "id": 705,
          "name": "Algae"
        },
        "target_exams": [
          {
            "id": 459,
            "name": "NEET",
            "code": "NEET"
          }
        ],
        "grade_ids": [],
        "usage_count": 0,
        "last_used_at": null,
        "attempt_count": 0,
        "accuracy": null,
        "question_image_url": null,
        "question_text": "Which of the following algae is the commercial source of agar used in microbiology laboratories today",
        "version_number": 1,
        "ocr_status": "unavailable",
        "created_by": {
          "id": 1214,
          "name": "User 1"
        },
        "created_at": "2026-10-16T00:11:35+05:30",
        "updated_at": "2026-10-16T00:11:35+05:30",
        "can_edit": true
      }
    }
  ]
}
```

## POST /questions/:id/duplicate

Role: admin; teacher for subjects in their `teacher_subjects` (else `403`). Copies the question as a **new draft** (never Ready) and returns it like `GET /questions/:id` with `201`. The copy keeps the topic, classes, target exams, difficulty, source, year, tags (the `batch:` upload marker is dropped), question text, display and option settings, numeric answer key, solution text and image, and reference images. It does **not** get the question image (so no text reading either), the options (texts and images) or the correct options; add those on the copy. Its version note is `Duplicate of Q-<id>`. `422` when the question's topic, chapter, section or subject is archived. Audited as `question.duplicated` with `source_id`.

## Actions

All return `{ "data": <question detail> }` unless noted.

| Endpoint | Role | Behaviour |
| --- | --- | --- |
| `POST /questions/:id/mark_ready` | admin, teacher (assigned) | validates the full key and metadata (422 with messages), sets `ready`, clears `review_reason` |
| `POST /questions/:id/flag_review` `{ "reason": "..." }` | any staff | sets `needs_review`; `reason` required |
| `POST /questions/:id/archive` | admin, teacher (assigned) | sets `archived` |
| `POST /questions/:id/unarchive` | admin, teacher (assigned) | back to `ready` if complete, otherwise `draft`; 422 if not archived |
| `POST /questions/:id/ocr` | admin, teacher (assigned) | re-runs text extraction in the background; 202 with the list row (`ocr_status: pending`) |
| `DELETE /questions/:id` | admin; teacher own | 204. **409** if the question was ever used in an exam (archive it instead), 403 for a teacher's non-own question |

```json
{
  "data": {
    "id": 937,
    "status": "needs_review",
    "review_reason": "Key disputed by students"
  }
}
```

## POST /questions/bulk_update

Role: admin, teacher. JSON body `{ "ids": [..], "changes": { ... } }` (max 500 ids). Each question is processed on its own (own permission check and validation);
the others still apply. Response: `{ "data": { "updated_ids": [..], "failed": [ { "id": 7, "errors": ["..."] } ] } }`.

`changes` keys: `difficulty`, `source`, `year`, `topic_id`, `grade_ids`, `status` (`draft`, `ready`, `archived`), `target_exam_ids` (replace),
`add_target_exam_ids`, `tags` (replace visible tags), `add_tags`, `remove_tags`. Unknown keys give 422.

```json
{
  "data": {
    "updated_ids": [
      939,
      940,
      941
    ],
    "failed": []
  }
}
```

## Bulk upload and tagging queue

### POST /questions/bulk_upload

Role: admin, teacher (assigned subject of `topic_id`). `multipart/form-data`: `files[]` (1..200 images) plus shared defaults
`topic_id` (**required**; 422 asks for it when missing), `target_exam_ids[]`, `difficulty`, `nature`, `answer_type`, `option_mode`, `display_mode`,
`option_count`, `grade_ids[]`, `source`, `year`, `tags[]`. Every file becomes a **draft** question with the defaults, one OCR job each.
If any file is not a valid image nothing is created (422 naming the file). `sequence` is the 1-based position of the file in the request.

```json
{
  "data": {
    "upload_batch": "sw8qps4twb",
    "count": 3,
    "created": [
      {
        "id": 939,
        "filename": "p1.png",
        "sequence": 1
      },
      {
        "id": 940,
        "filename": "p2.png",
        "sequence": 2
      },
      {
        "id": 941,
        "filename": "p3.png",
        "sequence": 3
      }
    ]
  }
}
```

### GET /questions/tagging_queue

Role: admin, teacher. Draft questions in upload order (oldest id first). Query: `upload_batch`, `mine=true` (only drafts created by the caller),
`current_id`, `page`, `per_page` (default 50). `data` is a list of rows (the list row plus `position`, the 1-based position in the queue).
`meta.queue` describes where `current_id` sits (default: the first draft): `total`, `current_id`, `position`, `previous_id`, `next_id`.
After the current draft is saved and leaves the queue, pass the same `current_id` again: `next_id`/`previous_id` still point at its neighbours, so "Save & next" is one call.

```json
{
  "data": [
    {
      "id": 939,
      "status": "draft",
      "review_reason": null,
      "tags": [
        "mock-1"
      ],
      "upload_batch": "sw8qps4twb",
      "difficulty": "easy",
      "nature": "objective",
      "answer_type": "single",
      "source": "Mock paper",
      "year": null,
      "subject": {
        "id": 655,
        "name": "Biology"
      },
      "section": {
        "id": 1233,
        "name": "Botany"
      },
      "chapter": {
        "id": 638,
        "name": "Plant Kingdom"
      },
      "topic": {
        "id": 689,
        "name": "Algae"
      },
      "target_exams": [
        {
          "id": 444,
          "name": "NEET",
          "code": "NEET"
        }
      ],
      "grade_ids": [],
      "usage_count": 0,
      "last_used_at": null,
      "attempt_count": 0,
      "accuracy": null,
      "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/p1.png",
      "question_text": null,
      "version_number": 1,
      "ocr_status": "pending",
      "created_by": {
        "id": 1193,
        "name": "Asha Admin"
      },
      "created_at": "2026-10-16T00:11:00+05:30",
      "updated_at": "2026-10-16T00:11:00+05:30",
      "can_edit": true,
      "position": 1
    },
    {
      "id": 940,
      "status": "draft",
      "review_reason": null,
      "tags": [
        "mock-1"
      ],
      "upload_batch": "sw8qps4twb",
      "difficulty": "easy",
      "nature": "objective",
      "answer_type": "single",
      "source": "Mock paper",
      "year": null,
      "subject": {
        "id": 655,
        "name": "Biology"
      },
      "section": {
        "id": 1233,
        "name": "Botany"
      },
      "chapter": {
        "id": 638,
        "name": "Plant Kingdom"
      },
      "topic": {
        "id": 689,
        "name": "Algae"
      },
      "target_exams": [
        {
          "id": 444,
          "name": "NEET",
          "code": "NEET"
        }
      ],
      "grade_ids": [],
      "usage_count": 0,
      "last_used_at": null,
      "attempt_count": 0,
      "accuracy": null,
      "question_image_url": "http://localhost:3000/rails/active_storage/disk/<signed-token>/p2.png",
      "question_text": null,
      "version_number": 1,
      "ocr_status": "pending",
      "created_by": {
        "id": 1193,
        "name": "Asha Admin"
      },
      "created_at": "2026-10-16T00:11:00+05:30",
      "updated_at": "2026-10-16T00:11:00+05:30",
      "can_edit": true,
      "position": 2
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 2,
    "total": 3,
    "pages": 2,
    "queue": {
      "total": 3,
      "current_id": 939,
      "position": 1,
      "previous_id": null,
      "next_id": 940
    }
  }
}
```

`meta` when paging with `current_id`:

```json
{
  "meta": {
    "page": 1,
    "per_page": 1,
    "total": 3,
    "pages": 3,
    "queue": {
      "total": 3,
      "current_id": 940,
      "position": 2,
      "previous_id": 939,
      "next_id": 941
    }
  }
}
```

### POST /questions/answer_key_import

Role: admin, teacher. `multipart/form-data`: `file` (`.xlsx` or `.csv`; first row = headers `sequence`, `answer`), optional `upload_batch`
(default: the caller's latest batch). `sequence` is the 1-based upload order of the batch. Answers: `A`, `A,C`, `AC`, `(B)`, lowercase, digits `1`-`6`
(read as A-F) for MCQs, a number for numerical questions. Only drafts are touched; the key is written into the draft's current version (no new version).
Rows that cannot be applied are returned in `errors`; the others are applied.

```json
{
  "data": {
    "upload_batch": "sw8qps4twb",
    "applied": 2,
    "total_rows": 3,
    "errors": [
      {
        "row": 4,
        "sequence": 3,
        "error": "Option Z is not one of A/B/C/D."
      }
    ]
  }
}
```


## Bulk delete

`POST /api/v1/questions/bulk_delete`: delete many questions at once. Admin: any question. Teacher: only their own questions in their assigned subjects. Student: 403.

Body: `{ "ids": [1, 2, 3] }` (at most 500 ids).

Each question is handled on its own, so one failure does not block the rest. A question that was ever used in an exam is never
deleted (past exams and results depend on it); any other question can be, Ready ones included.

```json
{
  "data": {
    "deleted_ids": [1, 2],
    "failed": [
      { "id": 3, "reason": "in_use", "errors": ["This question has been used in an exam and cannot be deleted. Archive it instead."] }
    ]
  }
}
```

`failed[].reason` is `in_use` (used in an exam), `forbidden` (not your question or subject) or `not_found`.
The call is audited as `question.bulk_deleted`. A single question can also be removed with `DELETE /questions/:id` (409 when it was used).

## Bulk upload by template, the upload history and the review queue

A spreadsheet of questions plus a ZIP of the images it names. Check first, then import; nothing is saved until the whole file is valid.
Staff only (a teacher may only use their own subjects).

### GET /questions/bulk_template
Downloads the CSV template (`brainspark-question-upload-template.csv`). Columns: `subject, class, section, chapter, topic, question_text,
image_file, answer_type, option_a..option_f, correct_answer, difficulty, target_exams, source, year, tags, solution_text`, and two sample rows.
Names are matched ignoring capitals and extra spaces down to the topic (`class` is a name such as `Class 11` or a number). `question_text` or
`image_file` is required. For single and multiple: fill `option_a`… in order, or leave them empty when the options are inside the image;
`correct_answer` is `B` or `A,C`. Numerical: `correct_answer` is the number. Subjective: no key.

### POST /questions/bulk_import
Multipart: `file` (CSV or XLSX, 5 MB, at most **100** questions), `images_zip` (required, a .zip; `image_file` is matched by base name,
ignoring capitals and folders; each image up to 15 MB), `dry_run` (`true` checks only).
Success (200 for a check, 201 for an import): `{ data: { dry_run, total_rows, valid_count, created_count, upload_id, upload_batch, warnings,
questions: [{ row, question_id, code, topic_path, answer_type, image, question_text }] } }` (no `question_id`/`code` on a check). `warnings` lists
ZIP images no row uses. Any bad row: **422** `{ errors: [summary], row_errors: [{ row, name, messages }], total_rows, warnings }` and nothing is saved.

Imported questions get the internal status **`imported`**: they are held back from `GET /questions` and its facets and counts, the dashboards,
taxonomy counts, duplicate checks and the exam builder, for everyone. Only their owner and admins can read one by id (404 for anyone else), and
the review page (below) lists them. The owner decides each one with `PATCH /questions/:id { status: "draft" | "ready" }` (ready needs a key and a
target exam); there is no bulk decision. Audited as `question.template_imported`.

### GET /question_uploads
History of uploads (template and screenshot). Query: `tab=recent` (last 7 days) or `history`, `from`, `to` (dates), `page`, `per_page`,
`user_id` (admins only). A teacher gets their own uploads, an admin everyone's. Each row: `id, token, kind (template|screenshots), sheet_filename,
images_zip_filename, total_rows, created_count, awaiting_count (still held back, or still drafts for screenshots), uploaded_at,
uploaded_by { id, name, email }`. `meta` adds `past_week` and `recent_to_review` (uploads of the last 7 days with something left to decide).

### GET /question_uploads/:id/sheet, /images, /report
The kept sheet, the kept ZIP, and a CSV report (sheet row, question code, topic, image, status now). Owner or admin; otherwise 404.

### GET /questions/tagging_queue (the Draft review page)
Now `upload_batch` is required (422 without it) and the queue is one person's: the current user's, or, for admins only, `uploader_id`
(403 for a teacher naming someone else). It holds that upload's `imported` and `draft` questions, oldest first. The `mine` switch is gone.

## Downloading questions

Two formats, made in the background and kept for 30 days. Staff only; a teacher's file holds only their own subjects, and held-back
(`imported`) questions are never in it. At most **500** questions per download.

### POST /question_downloads
Body: `{ kind: "template" | "pdf", include_answer_key: true, filters: { ...the Questions page filters } }`. `filters` takes the same keys as
`GET /questions` (`status[]`, `subject_id`/`subject_ids`, `section_id`, `chapter_id`, `topic_id`, `grade_id`, `difficulty[]`, `q`, ...); the
questions are the ones that list would show. 422 when nothing matches, when more than 500 match, or for an unknown `kind`.
Returns **201** with the row (status `preparing`). `summary` is readable ("Ready · Physics · Class 11").

* `template`: a ZIP holding `questions.xlsx` (the upload template's columns) and `images.zip` (question images named `<code>.<ext>`, the
  names the sheet's `image_file` uses). Both can be uploaded again as they are (`POST /questions/bulk_import`). Option, reference and solution
  images are not in the template, so not exported.
* `pdf`: A4, each question as a student sees it, with its code and difficulty. A question prints as its image **or** its typed text,
  never both: an image question as the image, a text question as the text, and one set to show both as the image (a question missing the
  one it is set to prints the other). Options print under it, with their images when they have one. Images are printed on a pure white
  background (the off-white paper of a scan is lifted to white; dark marks are unchanged). No solutions. `include_answer_key` (PDF only, **default true**) prints each question's answer right under it (subjective
  questions have none); send `false` for a paper without answers. Typed maths is printed as typed;
  characters outside the standard Western set print as `?`.

### GET /question_downloads?user_id=&page=&per_page=
A teacher gets their own downloads, an admin everyone's (`user_id` narrows to one person). Row: `id, kind, status (preparing | ready | failed |
expired), filename, question_count, summary, include_answer_key, error, created_at, expires_at, created_by { id, name, email }`.

### GET /question_downloads/:id/file
The file, when `status` is `ready` (404 otherwise, and for anyone but the owner and admins).

### POST /question_downloads/:id/retry
Makes a `failed` or `expired` download again from the same filters (409 for any other status). A daily job removes files older than 30
days and marks the rows `expired`. Audited as `question.download_requested`.

