# Taxonomy API (subjects, sections, chapters, topics, target exams)

Base path: `/api/v1`. All requests need `Authorization: Bearer <token>`. JSON conventions are in `docs/ARCHITECTURE.md`
(`{ "data": ... }`, errors as `{ "errors": [...] }`, snake_case, integer ids, ISO-8601 times).

Hierarchy: **Subject > Class > Section > Chapter > Topic**. A subject is taught in classes (`grade_ids`, see `GET /grades`); each
linked class gets a default section named "General" (`is_default: true`), and sections are created under a class (`grade_id`).
Chapters and topics follow their section, so a question's class is its section's class. Setting the taxonomy up is an
Organisation task in the app (Organisation > Subjects), which also shows the question counts.

## Who may call what

| Action | Admin | Teacher | Student |
| --- | --- | --- | --- |
| `GET /taxonomy/tree`, `GET` lists/show of subjects, sections, chapters, topics | yes | yes (read everything) | 403 |
| `GET /target_exams` (list, show) | yes (all) | yes (all) | yes (active only) |
| Create / update / delete / archive / unarchive / reorder **subjects** (including `grade_ids`) and **target exams** | yes | 403 | 403 |
| Create / update / delete / archive / unarchive / reorder **sections, chapters, topics** | yes | only in their own subject **and** class (below), otherwise 403 | 403 |
| `POST /subjects/:id/copy_class` | yes | when `to_grade_id` is a class they manage | 403 |

A teacher's subjects are their Subjects list; their classes are the classes of the batches they are assigned to; the subject must be taught in that class. A request is judged by the section it touches (create: the parent in the body; reorder: every id in `ids`), so nothing can be moved out of scope. `GET /taxonomy/tree` returns `manageable_grade_ids` on every subject: the classes the caller may set up (all classes of the subject for admins).

Every write is recorded in the audit log (`subject.created`, `section.archived`, `topic.reordered`, `target_exam.updated`, ...).

## Question counts

Wherever `question_counts` appears it is an object:

| Key | Meaning |
| --- | --- |
| `total` | all questions below this node except archived ones |
| `ready`, `draft`, `needs_review` | questions in that status |
| `archived` | archived questions (not part of `total`) |

## Tree

### GET /taxonomy/tree

Role: admin, teacher. Query: `include_archived` (`true` to include archived nodes, default `false`).

Returns every subject (with `grade_ids`) and its sections (each with `grade_id` and `grade_name`), chapters and topics, with `question_counts` at every level.
Query: `include_archived=true`, `grade_id` (keeps only the subjects taught in that class and that class's sections).
Each subject has `can_edit_questions`: always `true` for admins; for teachers `true` only for subjects in their `teacher_subjects`.

Example (one subject, abbreviated to the first subject):

```json
{
  "data": [
    {
      "id": 655,
      "name": "Biology",
      "position": 0,
      "archived": false,
      "archived_at": null,
      "question_counts": {
        "total": 2,
        "ready": 0,
        "draft": 2,
        "needs_review": 0,
        "archived": 1
      },
      "can_edit_questions": true,
      "sections": [
        {
          "id": 1232,
          "name": "General",
          "position": 0,
          "archived": false,
          "archived_at": null,
          "question_counts": {
            "total": 0,
            "ready": 0,
            "draft": 0,
            "needs_review": 0,
            "archived": 0
          },
          "subject_id": 655,
          "is_default": true,
          "chapters": []
        },
        {
          "id": 1233,
          "name": "Botany",
          "position": 1,
          "archived": false,
          "archived_at": null,
          "question_counts": {
            "total": 2,
            "ready": 0,
            "draft": 2,
            "needs_review": 0,
            "archived": 1
          },
          "subject_id": 655,
          "is_default": false,
          "chapters": [
            {
              "id": 638,
              "name": "Plant Kingdom",
              "position": 0,
              "archived": false,
              "archived_at": null,
              "question_counts": {
                "total": 2,
                "ready": 0,
                "draft": 2,
                "needs_review": 0,
                "archived": 1
              },
              "section_id": 1233,              "topics": [
                {
                  "id": 689,
                  "name": "Algae",
                  "position": 1,
                  "archived": false,
                  "archived_at": null,
                  "question_counts": {
                    "total": 2,
                    "ready": 0,
                    "draft": 2,
                    "needs_review": 0,
                    "archived": 1
                  },
                  "chapter_id": 638
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```

## Subjects

### GET /subjects
Role: admin, teacher. Query: `include_archived`. Response: `{ "data": [subject, ...] }` ordered by `position`, then name. Each item has `question_counts`.

```json
{
  "data": [
    {
      "id": 655,
      "name": "Biology",
      "position": 0,
      "archived": false,
      "archived_at": null,
      "question_counts": {
        "total": 0,
        "ready": 0,
        "draft": 0,
        "needs_review": 0,
        "archived": 0
      }
    }
  ]
}
```

### GET /subjects/:id
Role: admin, teacher. Response: `{ "data": subject }`. 404 if unknown.

### POST /subjects
Role: admin. Body: `name` (required, unique ignoring case), `grade_ids` (array of class ids the subject is taught in; each new class gets a default "General" section; unknown ids give 422 and nothing is created), `position` (optional; defaults to last). There is no `code`.
Response 201. A "General" section is created automatically.

```json
{
  "data": {
    "id": 655,
    "name": "Biology",
    "position": 0,
    "archived": false,
    "archived_at": null,
    "question_counts": {
      "total": 0,
      "ready": 0,
      "draft": 0,
      "needs_review": 0,
      "archived": 0
    },
  }
}
```

### PATCH /subjects/:id
Role: admin. Body: any of `name`, `position`, `grade_ids`. Response 200.
`grade_ids`, when present, makes the subject taught in exactly those classes: new ones get a default section; a class can be removed only while it holds nothing but its empty default section, otherwise `409` ("Class 9 still has 2 sections in History. Delete or archive them first, then unlink the class."). Omit `grade_ids` to leave the classes alone.

### GET /subjects?grade_id=
Only the subjects taught in that class. Every subject row carries `grade_ids`.

### POST /subjects/:id/copy_class
Role: admin. Body: `from_grade_id`, `to_grade_id` (both must be classes of the subject). Copies the non-archived sections, chapters and topics of one class to the other (never questions); names that already exist in the target class are skipped, so it can run again. Response `{ "data": { "sections": 1, "chapters": 2, "topics": 5 } }` counts what was created.

### DELETE /subjects/:id
Role: admin. 204 when nothing hangs off the subject (an empty default "General" section is removed with it).
Otherwise **409** with guidance to archive instead (the subject has other sections, or questions):

```json
{
  "errors": [
    "Biology still has 1 section and cannot be deleted. Archive it instead, or remove the contents first."
  ]
}
```

### POST /subjects/:id/archive and POST /subjects/:id/unarchive
Role: admin. Idempotent. Response 200 with the subject (`archived`, `archived_at`). Archived items are hidden from lists and the tree unless `include_archived=true`
and cannot receive new children or questions.

### POST /subjects/reorder
Role: admin. Body: `{ "ids": [3, 1, 2] }`. Sets `position` 0..n in that order; subjects not listed follow in their existing order.
Response: `{ "data": [all subjects in the new order] }`.

## Sections

Same endpoints as subjects: `GET /sections`, `GET /sections/:id`, `POST /sections`, `PATCH /sections/:id`, `DELETE /sections/:id`,
`POST /sections/:id/archive`, `POST /sections/:id/unarchive`, `POST /sections/reorder`.

* `GET /sections` query: `subject_id`, `grade_id`, `include_archived`.
* `POST /sections` body: `subject_id` (required, must be an active subject), `grade_id` (required, a class the subject is taught in, `422` otherwise), `name` (unique within the subject and class), `position`.
* `PATCH` accepts `name`, `position` (the subject and class cannot be changed).
* `DELETE` returns 409 when the section has chapters or questions.
* `unarchive` returns 422 while the parent subject is archived.
* `reorder`: all ids must belong to the same subject and class (422 otherwise).

```json
{
  "data": {
    "id": 1233,
    "name": "Botany",
    "position": 1,
    "archived": false,
    "archived_at": null,
    "question_counts": {
      "total": 0,
      "ready": 0,
      "draft": 0,
      "needs_review": 0,
      "archived": 0
    },
    "subject_id": 655,
    "is_default": false
  }
}
```

## Chapters

Endpoints: `GET /chapters`, `GET /chapters/:id`, `POST /chapters`, `PATCH /chapters/:id`, `DELETE /chapters/:id`, archive / unarchive / reorder as above.

* `GET /chapters` query: `section_id`, `subject_id`, `grade_id` (through the section), `include_archived`.
* `POST /chapters` body: `section_id` (required), `name` (unique within the section), `position`. A chapter has no class of its own: it follows its section.
* `PATCH` accepts `name`, `position`.
* `DELETE` returns 409 when the chapter has topics or questions.

```json
{
  "data": {
    "id": 638,
    "name": "Plant Kingdom",
    "position": 0,
    "archived": false,
    "archived_at": null,
    "question_counts": {
      "total": 0,
      "ready": 0,
      "draft": 0,
      "needs_review": 0,
      "archived": 0
    },
    "section_id": 1233
  }
}
```

## Topics

Endpoints: `GET /topics`, `GET /topics/:id`, `POST /topics`, `PATCH /topics/:id`, `DELETE /topics/:id`, archive / unarchive / reorder as above.

* `GET /topics` query: `chapter_id`, `section_id`, `include_archived`.
* `POST /topics` body: `chapter_id` (required), `name` (unique within the chapter), `position`.
* `DELETE` returns 409 when the topic has questions.

```json
{
  "data": {
    "id": 689,
    "name": "Algae",
    "position": 0,
    "archived": false,
    "archived_at": null,
    "question_counts": {
      "total": 0,
      "ready": 0,
      "draft": 0,
      "needs_review": 0,
      "archived": 0
    },
    "chapter_id": 638
  }
}
```

Reorder example (`POST /topics/reorder { "ids": [fungi, algae] }`):

```json
{
  "data": [
    {
      "id": 690,
      "name": "Fungi",
      "position": 0,
      "archived": false,
      "archived_at": null,
      "question_counts": {
        "total": 0,
        "ready": 0,
        "draft": 0,
        "needs_review": 0,
        "archived": 0
      },
      "chapter_id": 638
    },
    {
      "id": 689,
      "name": "Algae",
      "position": 1,
      "archived": false,
      "archived_at": null,
      "question_counts": {
        "total": 0,
        "ready": 0,
        "draft": 0,
        "needs_review": 0,
        "archived": 0
      },
      "chapter_id": 638
    }
  ]
}
```

## Target exams

Fields: `id`, `name` (unique ignoring case), `position`, `active`. There is no `code`. Target exams have no archive; set `active: false` instead.

### GET /target_exams
Role: any signed in user. Students receive only active exams. Optional `active=true` filters staff results too. Ordered by `position`, then name.

```json
{
  "data": [
    {
      "id": 444,
      "name": "NEET",
      "position": 1,
      "active": true
    }
  ]
}
```

### GET /target_exams/:id
Same visibility as the list.

### POST /target_exams
Role: admin. Body: `name` (required), `position`, `active` (default `true`). Response 201.

```json
{
  "data": {
    "id": 444,
    "name": "NEET",
    "position": 1,
    "active": true
  }
}
```

### PATCH /target_exams/:id
Role: admin. Body: any of `name`, `position`, `active`.

### DELETE /target_exams/:id
Role: admin. 204, or 409 when questions or exams use it (message tells the admin to mark it inactive).

### POST /target_exams/reorder
Role: admin. Body `{ "ids": [..] }`, same behaviour as subjects.

## Errors

| Status | When |
| --- | --- |
| 401 | missing/expired token |
| 403 | role not allowed (students on staff endpoints, teachers on writes) |
| 404 | unknown id |
| 409 | delete blocked because the item has children or questions (archive instead) |
| 422 | validation: blank/duplicate name, missing or archived parent, unknown `grade_ids`, bad `ids` for reorder |
