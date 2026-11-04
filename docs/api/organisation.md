# Organisation, users and dashboards API

Base path: `/api/v1`. All endpoints need `Authorization: Bearer <token>` (from `POST /auth/login`) and return JSON.
See `docs/ARCHITECTURE.md` for the envelope: success `{ "data": ... }`, lists add `"meta": { page, per_page, total, pages }`, errors `{ "errors": ["message", ...] }`.

Common status codes: `401` not signed in, `403` signed in but not allowed (server-side role check), `404` record not found, `409` conflict (record in use), `422` validation error.

Examples below are copied from the request specs (`spec/requests/organisation/*`). IDs in examples are only illustrative.

Roles: `admin`, `teacher`, `student`. "Staff" means admin or teacher.

---

## Grades (classes 1 to 12)

### GET /grades
Role: any signed-in user. Not paginated. Ordered by `level`.

Example (`GET /api/v1/grades -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 752,
      "level": 1,
      "name": "Class 1"
    },
    {
      "id": 750,
      "level": 9,
      "name": "Class 9"
    },
    {
      "id": 751,
      "level": 11,
      "name": "Class 11"
    }
  ]
}
```

---

## Locations

A location offers some of the classes 1 to 12. Offering a class only puts it on the location's list; the class itself (with its batches or subjects) is set up afterwards (see Classes below).
Fields: `id, name, code, city, address, active, grade_ids, grades [{id, level, name}], class_grade_ids, class_count, batch_count, student_count`. `batch_count` leaves out the hidden default batches of classes without batches; `student_count` counts active students. Names are unique (case-insensitive).
`grade_ids`/`grades` are the classes the location offers; `class_grade_ids` are the offered classes that have been set up as a class there (`class_count` of them). Creating a class for a grade the location does not offer yet adds it to the offered list.

### GET /locations
Role: admin, teacher. Not paginated (sorted by name). Query: `active=true|false`, `q` (matches name, city, code).

Example (`GET /api/v1/locations -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 3068,
      "name": "Pune",
      "code": null,
      "city": "Pune",
      "address": null,
      "active": true,
      "grade_ids": [
        2626
      ],
      "grades": [
        {
          "id": 2626,
          "level": 9,
          "name": "Class 9"
        }
      ],
      "class_count": 1,
      "batch_count": 1,
      "student_count": 0
    }
  ]
}
```

### GET /locations/:id
Role: admin, teacher.

### POST /locations
Role: admin. Body (JSON or form): `name` (required), `code`, `city`, `address`, `active`, `grade_ids` (array of grade ids: the classes the location offers). Offering a class does not set it up: no class exists until it is added with `POST /classes`, which is meant to pick among the offered classes that have none yet (`grade_ids` minus `class_grade_ids`). Unknown class ids give `422` and nothing is created.

Example (`POST /api/v1/locations -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "id": 3081,
    "name": "Dodi",
    "code": null,
    "city": null,
    "address": null,
    "active": true,
    "grade_ids": [
      2630,
      2629
    ],
    "grades": [
      {
        "id": 2630,
        "level": 9,
        "name": "Class 9"
      },
      {
        "id": 2629,
        "level": 10,
        "name": "Class 10"
      }
    ],
    "class_count": 2,
    "batch_count": 0,
    "student_count": 0
  }
}
```

### PATCH /locations/:id
Role: admin. Same body as create (send only what changes). Use `{ "active": false }` to deactivate.
`grade_ids`, when present, makes the location offer exactly those classes. Taking a class off the list also deletes its set-up class when it has no batches or students; otherwise it cannot be removed (`422` naming the class and what uses it). Omit `grade_ids` to leave the classes alone.

Example (`PATCH /api/v1/locations/3075 -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "id": 3075,
    "name": "Pune",
    "code": null,
    "city": "Pune",
    "address": null,
    "active": false,
    "grade_ids": [],
    "grades": [],
    "class_count": 0,
    "batch_count": 0,
    "student_count": 0
  }
}
```

### DELETE /locations/:id
Role: admin. `204` with no body when none of the location's classes has batches or students (its classes go with it). Otherwise `409` and nothing is deleted; deactivate it instead (`PATCH` with `active: false`).

Example (`DELETE /api/v1/locations/3079 -> HTTP 409`, from the request spec):

```json
{
  "errors": [
    "Location 'Pune' is in use (1 class with batches or students), so it cannot be deleted. Deactivate it instead by setting active to false."
  ]
}
```

---

## Classes

A class at a location (Class 9 at Dodi). It decides its own shape:

- `has_batches` (default `false` when a class is created; the class form leaves it off): `false` for a class where everyone studies the same subjects. Its `subject_ids` are then its own, and the API keeps one hidden default batch (`default_batch_id`) so students, exams and reports work like everywhere else. Default batches are never listed in `batches`.
- `has_batch_types` (default `false`): `true` when the batches are split into types, listed in `batch_types` (for example `["regular", "integrated"]`). Types are lowercase words with underscores; any text sent (such as `Crash course`) is normalised (`crash_course`).
- `batch_names`: the batch names a class with batches offers (for example `["PCM", "PCB", "PCMB"]`), free text of 1 to 60 characters, trimmed and without repeats (case-insensitive). Required (at least one) when a request turns `has_batches` on or sends `batch_names`; always `[]` for a class without batches. Add batch picks its name from this list.

Fields: `id, name, description, active, location {id, name}, grade {id, level, name}, has_batches, has_batch_types, batch_types, batch_names, subject_ids, subjects [{id, name}], default_batch_id, batch_count, student_count, batches [{id, name, batch_type, academic_year, active, starts_on, ends_on, subject_ids, subjects, student_count}]`.
For a class with batches, `subjects` is everything its batches teach. A location has at most one class per grade (`422` otherwise). `name` defaults to the grade name.

### GET /classes
Role: admin, teacher. Not paginated; sorted by location, then class. Query: `location_id`, `grade_id`, `active=true|false`, `q` (class name).

Example (`GET /api/v1/classes -> HTTP 403`, from the request spec):

```json
{
  "errors": [
    "You are not allowed to do that."
  ]
}
```

### GET /classes/:id
Role: admin, teacher. Same shape as one list row.

### POST /classes
Role: admin. Body: `location_id`, `grade_id` (required), `has_batches`, `has_batch_types`, `batch_types` (array), `batch_names` (array), `subject_ids` (array; used when `has_batches` is `false`), `active`. A class without batches gets its hidden default batch straight away.

Example (`POST /api/v1/classes -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "id": 3141,
    "name": "Class 9",
    "description": null,
    "active": true,
    "location": {
      "id": 3088,
      "name": "Pune"
    },
    "grade": {
      "id": 2636,
      "level": 9,
      "name": "Class 9"
    },
    "has_batches": false,
    "has_batch_types": false,
    "batch_types": [],
    "subject_ids": [
      5696,
      5695
    ],
    "subjects": [
      {
        "id": 5696,
        "name": "Maths"
      },
      {
        "id": 5695,
        "name": "Physics"
      }
    ],
    "default_batch_id": 3697,
    "batch_count": 0,
    "student_count": 0,
    "batches": []
  }
}
```

### PATCH /classes/:id
Role: admin. Send only what changes. Rules (all `422` with a message that names the class):
- turning `has_batches` off needs a class with no batches (move or delete them first); turning it on again removes the hidden batch, or keeps it as an ordinary batch named "All students" when it already has students;
- `has_batch_types` cannot be turned off, and a type cannot be removed from `batch_types`, while a batch still uses it;
- `batch_names` is replaced as sent, needs at least one name while the class has batches, and cannot drop a name that a batch still has; turning batches off clears it, and turning them on again keeps an "All students" batch in the list;
- `subject_ids`, when present and the class has no batches, replaces the class's subjects (omit it to leave them alone);
- a class that already has batches cannot change `location_id` or `grade_id`.

### DELETE /classes/:id
Role: admin. `204` when the class has no batches and no students (its hidden default batch is removed with it). Otherwise `409` and nothing is deleted: `Class 11 at Pune cannot be deleted because it still has 3 batches. Delete the batches first ...`, or, for a class without batches, a message to move its students to another class. Deactivate it (`active: false`) instead.

---

## Batches

A batch (PCM, PCB, PCMB ...) belongs to a class at a location. Its `batch_type` is `standard` (no type) or one of the types its class offers (`422` otherwise, with a hint to turn on batch types in the class settings). Classes without batches (`has_batches: false`) take no batches of their own. A new batch's `name` must be one of the class's `batch_names` (matched without regard to case and saved the way the class spells it): `422` with the list and a hint to add the name in the class settings, or `has no batch names yet` when the class lists none. Renaming an existing batch is checked the same way; a batch that is not renamed keeps whatever name it has.
Fields: `id, name, batch_type, academic_year, active, default_batch, starts_on, ends_on, course {id, name, has_batches, has_batch_types}, grade {id, level, name}, location {id, name}, subject_ids, subjects [{id, name}], student_count`. `course` is the class (the field keeps its old name).
`student_count` counts active students currently in the batch. `default_batch` is `true` for the hidden batch of a class without batches; it cannot be edited or deleted directly (`422`: change it from the class settings).

### GET /batches
Role: admin, teacher. Paginated (`page`, `per_page` up to 200, default 20), sorted by location, class, then the order batches were added.
Query filters: `location_id`, `grade_id`, `course_id` (a class id), `batch_type`, `academic_year` (e.g. `2026-27`), `default_batch=false` (leaves out the hidden default batches; pickers keep them so a student can join a class without batches), `active=true|false`, `q` (batch or class name).

Example (`GET /api/v1/batches -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 3719,
      "name": "A",
      "batch_type": "integrated",
      "academic_year": "2026-27",
      "active": true,
      "default_batch": false,
      "starts_on": null,
      "ends_on": null,
      "course": {
        "id": 3168,
        "name": "Class 11",
        "has_batches": true,
        "has_batch_types": true
      },
      "grade": {
        "id": 2663,
        "level": 11,
        "name": "Class 11"
      },
      "location": {
        "id": 3112,
        "name": "Pune"
      },
      "subject_ids": [],
      "subjects": [],
      "student_count": 1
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

### GET /batches/:id
Role: admin, teacher.

### POST /batches
Role: admin. Body: `course_id` (the class), `name`, `academic_year` (required), `batch_type` (default `standard`; any text is normalised, e.g. `Regular` becomes `regular`), `subject_ids` (array), `active`, `starts_on`, `ends_on` (dates `YYYY-MM-DD`). The same name can exist under different types; within one class, type and academic year it must be unique (`409` otherwise).

Example (`POST /api/v1/batches -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "id": 3710,
    "name": "PCM",
    "batch_type": "regular",
    "academic_year": "2026-27",
    "active": true,
    "default_batch": false,
    "starts_on": null,
    "ends_on": null,
    "course": {
      "id": 3159,
      "name": "Class 11",
      "has_batches": true,
      "has_batch_types": true
    },
    "grade": {
      "id": 2654,
      "level": 11,
      "name": "Class 11"
    },
    "location": {
      "id": 3105,
      "name": "Pune"
    },
    "subject_ids": [
      5723
    ],
    "subjects": [
      {
        "id": 5723,
        "name": "Physics"
      }
    ],
    "student_count": 0
  }
}
```

### PATCH /batches/:id
Role: admin. Send only what changes. `subject_ids`, when present, replaces the batch's subjects (omit it to leave them alone).

### DELETE /batches/:id
Role: admin. `204` when the batch has no students, enrollment history or exam assignments. Otherwise `409` and nothing is deleted.
While any student (even a deactivated one: accounts are never deleted) is still in the batch the message is `Batch 'PCM' cannot be deleted because it still has 1 student. Move the student to another batch first (Students > Move), or deactivate it instead.` Enrollment history and exam assignments give the generic "is in use" message. The same rule applies to deleting a class without batches (its students must be moved to another class). Use `PATCH` with `active: false` to hide a batch without deleting it.

---

## Users (admin only)

Users are never hard-deleted. `DELETE /users/:id` deactivates. Usernames are unique case-insensitively (letters, numbers, `. _ @ -`). Passwords are never returned by any user endpoint; the only places a plain password appears are described explicitly: `POST /users` (when generated), `POST /users/:id/reset_password`, and `POST /users/bulk_upload`.

### User object (`UserSerializer`, used by show, create, update, deactivate and `/auth/me`)

```
id, username, name, role, email, mobile, active, must_change_password, last_login_at, created_at, photo_url,
student: { roll_number, date_of_birth, gender, parent_name, parent_mobile, parent_email, extra_time_percent, notes,
           batch: { id, name, batch_type, academic_year, course {id,name}, grade {id,level,name}, location {id,name} } | null }   (students)
teacher: { subject_ids, assignments: [{ subject_id, course_id, batch_id }], class_count, batch_ids }                                      (teachers; batch_ids is worked out from the assignments, read only)
```
`photo_url` is a short-lived signed URL (about 10 minutes) or `null`.

### User row (`UserListSerializer`, used by `/users`, `/students`, `/teachers`)

```
id, username, name, role, email, mobile, active, last_login_at, photo_url,
student: { roll_number, parent_name, parent_mobile, extra_time_percent,
           batch {id,name,batch_type,academic_year} | null, course {id,name} | null, grade {id,level,name} | null, location {id,name} | null }
teacher: { subject_ids, assignments: [{ subject_id, course_id, batch_id }], class_count }
```

### GET /users
Role: admin. Paginated (`page`, `per_page`).
Query: `role` (`admin|teacher|student`), `q` (search in name, username, roll number, email, mobile), `batch_id`, `course_id`, `location_id`, `grade_id`, `active=true|false`, `sort` (`name|username|created_at|last_login_at|roll_number`, default `name`), `dir` (`asc|desc`).

Example (`GET /api/v1/users -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 1568,
      "username": "asha",
      "name": "Asha Rao",
      "role": "student",
      "email": "asha@example.com",
      "mobile": "99999",
      "active": true,
      "last_login_at": null,
      "photo_url": null,
      "student": {
        "roll_number": "R-17",
        "parent_name": null,
        "parent_mobile": null,
        "extra_time_percent": 0,
        "batch": {
          "id": 828,
          "name": "A1",
          "batch_type": "regular",
          "academic_year": "2026-27"
        },
        "course": {
          "id": 780,
          "name": "JEE"
        },
        "grade": {
          "id": 807,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 780,
          "name": "Pune"
        }
      }
    },
    {
      "id": 1570,
      "username": "mehta",
      "name": "Mrs Mehta",
      "role": "teacher",
      "email": null,
      "mobile": null,
      "active": true,
      "last_login_at": null,
      "photo_url": null,
      "teacher": {
        "subject_ids": [],
        "assignments": [],
        "class_count": 0
      }
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 2,
    "total": 4,
    "pages": 2
  }
}
```

### GET /users/:id
Role: admin. Returns the user object.

Example (`GET /api/v1/users/:id -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "id": 1609,
    "username": "student42",
    "name": "Student 36",
    "role": "student",
    "email": null,
    "mobile": null,
    "active": true,
    "must_change_password": false,
    "last_login_at": null,
    "created_at": "2026-10-16T00:07:24+05:30",
    "photo_url": null,
    "student": {
      "roll_number": "1609",
      "date_of_birth": null,
      "gender": null,
      "parent_name": null,
      "parent_mobile": null,
      "parent_email": null,
      "extra_time_percent": 0,
      "notes": null,
      "batch": {
        "id": 845,
        "name": "A1",
        "batch_type": "regular",
        "academic_year": "2026-27",
        "course": {
          "id": 792,
          "name": "JEE"
        },
        "grade": {
          "id": 819,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 792,
          "name": "Pune"
        }
      }
    }
  }
}
```

### POST /users
Role: admin. JSON, or `multipart/form-data` when sending a `photo`. All keys are top-level (not nested).

| Key | Notes |
|---|---|
| `role` | required: `admin`, `teacher`, `student` |
| `name`, `username` | required |
| `password` | at least 6 characters. When omitted a password is generated and returned once in `meta.generated_password` |
| `email`, `mobile`, `active`, `must_change_password` | optional |
| `photo` | file (JPEG, PNG or WebP, max 5 MB), multipart only |
| Students: `batch_id`, `roll_number`, `date_of_birth` (`YYYY-MM-DD`), `gender` (`male|female|other`), `parent_name`, `parent_mobile`, `parent_email`, `extra_time_percent` (0 to 200), `notes` | `roll_number` is unique within a batch. Giving a `batch_id` opens the first batch enrollment and re-syncs exam rosters |
| Teachers: `subject_ids` | array; replaces the teacher's subjects (taking a subject off also removes its class assignments). Classes are assigned separately, see Teaching assignments. A `batch_ids` key is ignored |

Response `201` with the user object; `meta.generated_password` is present only if the server generated the password.

Example (`POST /api/v1/users -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "id": 1585,
    "username": "meera",
    "name": "Meera Joshi",
    "role": "student",
    "email": "meera@example.com",
    "mobile": "9822111111",
    "active": true,
    "must_change_password": false,
    "last_login_at": null,
    "created_at": "2026-10-16T00:07:23+05:30",
    "photo_url": null,
    "student": {
      "roll_number": "21",
      "date_of_birth": "2009-05-14",
      "gender": "female",
      "parent_name": "Anil Joshi",
      "parent_mobile": "9822000000",
      "parent_email": "anil@example.com",
      "extra_time_percent": 25,
      "notes": "Needs a scribe",
      "batch": {
        "id": 836,
        "name": "A1",
        "batch_type": "regular",
        "academic_year": "2026-27",
        "course": {
          "id": 784,
          "name": "JEE"
        },
        "grade": {
          "id": 811,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 784,
          "name": "Pune"
        }
      }
    }
  }
}
```

Teacher:

Example (`POST /api/v1/users -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "id": 1593,
    "username": "rao",
    "name": "Mr Rao",
    "role": "teacher",
    "email": null,
    "mobile": null,
    "active": true,
    "must_change_password": false,
    "last_login_at": null,
    "created_at": "2026-10-16T00:07:24+05:30",
    "photo_url": null,
    "teacher": {
      "subject_ids": [
        185
      ],
      "batch_ids": [
        840,
        841
      ]
    }
  }
}
```

Validation errors return `422`, e.g.:

Example (`POST /api/v1/users -> HTTP 422`, from the request spec):

```json
{
  "errors": [
    "Password must be at least 6 characters."
  ]
}
```

### PATCH /users/:id
Role: admin. Same keys as create (send only what changes; `role` cannot change; `password` is ignored here, use reset_password). Extra keys: `remove_photo=true` removes the photo.
For students, changing `batch_id` closes the open batch enrollment (sets `ended_on` to today) and opens a new one, then re-syncs exam rosters. An empty `batch_id` removes the student from their batch.
For teachers, `subject_ids` replaces the subjects when present. Use `active: true` to reactivate a user.

Example (`PATCH /api/v1/users/:id -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "id": 1612,
    "username": "student43",
    "name": "New Name",
    "role": "student",
    "email": null,
    "mobile": null,
    "active": true,
    "must_change_password": false,
    "last_login_at": null,
    "created_at": "2026-10-16T00:07:24+05:30",
    "photo_url": null,
    "student": {
      "roll_number": "5",
      "date_of_birth": null,
      "gender": null,
      "parent_name": null,
      "parent_mobile": "9000000000",
      "parent_email": null,
      "extra_time_percent": 10,
      "notes": "x",
      "batch": {
        "id": 846,
        "name": "A1",
        "batch_type": "regular",
        "academic_year": "2026-27",
        "course": {
          "id": 793,
          "name": "JEE"
        },
        "grade": {
          "id": 820,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 793,
          "name": "Pune"
        }
      }
    }
  }
}
```

### DELETE /users/:id
Role: admin. Deactivates the user (`active: false`) and signs them out everywhere. Returns the user object. An admin cannot deactivate themselves (`422`).

Example (`DELETE /api/v1/users/:id -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "id": 1635,
    "username": "student53",
    "name": "Student 47",
    "role": "student",
    "email": null,
    "mobile": null,
    "active": false,
    "must_change_password": false,
    "last_login_at": null,
    "created_at": "2026-10-16T00:07:24+05:30",
    "photo_url": null,
    "student": {
      "roll_number": "1635",
      "date_of_birth": null,
      "gender": null,
      "parent_name": null,
      "parent_mobile": null,
      "parent_email": null,
      "extra_time_percent": 0,
      "notes": null,
      "batch": {
        "id": 857,
        "name": "Batch 15",
        "batch_type": "standard",
        "academic_year": "2026-27",
        "course": {
          "id": 803,
          "name": "Course 14"
        },
        "grade": {
          "id": 830,
          "level": 9,
          "name": "Class 9"
        },
        "location": {
          "id": 803,
          "name": "Location 10"
        }
      }
    }
  }
}
```

### POST /users/:id/reset_password
Role: admin. Body (all optional): `must_change_password` (default `true`), `password` (to choose one; otherwise 8 random characters are generated). Revokes the user's sessions and clears any login lock-out.
The new password is in this response only; it is not stored in readable form and not written to the audit log.

Example (`POST /api/v1/users/:id/reset_password -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "user_id": 1640,
    "username": "student55",
    "password": "wW9nwLwU",
    "must_change_password": true
  }
}
```

### GET /users/:id/enrollments
Role: admin. Batch history of a student, newest first (`422` for non-students). `current` is true for the open enrollment (`ended_on` null).

Example (`GET /api/v1/users/:id/enrollments -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 769,
      "batch": {
        "id": 864,
        "name": "B1",
        "batch_type": "integrated",
        "academic_year": "2026-27",
        "active": true,
        "starts_on": null,
        "ends_on": null,
        "course": {
          "id": 809,
          "name": "JEE"
        },
        "grade": {
          "id": 836,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 809,
          "name": "Pune"
        },
        "student_count": 1
      },
      "started_on": "2026-10-16",
      "ended_on": null,
      "current": true
    },
    {
      "id": 768,
      "batch": {
        "id": 863,
        "name": "A1",
        "batch_type": "regular",
        "academic_year": "2026-27",
        "active": true,
        "starts_on": null,
        "ends_on": null,
        "course": {
          "id": 809,
          "name": "JEE"
        },
        "grade": {
          "id": 836,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 809,
          "name": "Pune"
        },
        "student_count": 0
      },
      "started_on": "2026-10-16",
      "ended_on": "2026-10-16",
      "current": false
    }
  ]
}
```

### GET /users/bulk_upload_template
Role: admin. Downloads `brainspark-student-upload-template.csv` (`text/csv`): one header row and one sample row.

```
name,username,password,roll_number,location,class,batch_type,batch,parent_name,parent_mobile,parent_email,email,mobile,extra_time_percent
Aarav Sharma,,,12,Pune,Class 11,Regular,PCM,Rakesh Sharma,9876543210,rakesh@example.com,aarav@example.com,9123456789,0
```

### POST /users/bulk_upload
Role: admin. `multipart/form-data`: `file` (CSV or XLSX, max 5 MB and 2000 rows), `dry_run` (`true` to validate only).
Row 1 is the header; blank lines are skipped; error row numbers match the spreadsheet row numbers.

Columns: `name` (required), `username` (optional; generated from first name + roll number when blank, made unique), `password` (optional; 8 random characters when blank), `roll_number`, `location`, `class` (both required), `batch_type` and `batch`, `parent_name`, `parent_mobile`, `parent_email`, `email`, `mobile`, `extra_time_percent` (0 to 200, default 0).
Names are matched forgivingly (case and extra spaces ignored). `class` accepts `11`, `Class 11` or `XI`. Header names are normalised, and common aliases work (`grade`, `roll_no`, `student_name`, ...). The location and class identify the class at that location (`Class 9 is not offered at Pune.` otherwise). `batch` is required when the class has batches; `batch_type` is only needed when the same batch name exists under several types (the row error says so). For a class without batches leave both empty: the student joins the class directly. A `course` column from older files is ignored. Inactive locations, classes and batches are rejected.

All-or-nothing: if any row is invalid nothing is saved and every row error is returned with status `422`.

Success (`201`; `200` with `dry_run: true`, where `id` and `password` are omitted because nothing is saved). This is the only time the plain passwords are returned; use them for the credential sheet:

Example (`POST /api/v1/users/bulk_upload -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "dry_run": false,
    "total_rows": 2,
    "created_count": 2,
    "valid_count": 2,
    "users": [
      {
        "row": 2,
        "name": "Aarav Sharma",
        "username": "aarav12",
        "roll_number": "12",
        "batch_id": 762,
        "batch": "Pune \u00b7 Class 11 \u00b7 Batch A",
        "id": 1473,
        "password": "KJ5zAA6G"
      },
      {
        "row": 3,
        "name": "Diya Patel",
        "username": "diya",
        "roll_number": "13",
        "batch_id": 762,
        "batch": "Pune \u00b7 Class 11 \u00b7 Batch A",
        "id": 1474,
        "password": "Welcome9"
      }
    ]
  }
}
```

Dry run:

Example (`POST /api/v1/users/bulk_upload -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "dry_run": true,
    "total_rows": 1,
    "created_count": 0,
    "valid_count": 1,
    "users": [
      {
        "row": 2,
        "name": "Aarav Sharma",
        "username": "aarav12",
        "roll_number": "12",
        "batch_id": 763,
        "batch": "Pune \u00b7 Class 11 \u00b7 Batch A"
      }
    ]
  }
}
```

Errors (`422`): `errors` has a summary, `row_errors` lists every failing row:

Example (`POST /api/v1/users/bulk_upload -> HTTP 422`, from the request spec):

```json
{
  "errors": [
    "2 of 3 rows have errors. Nothing was saved. Fix the rows listed in row_errors and upload again."
  ],
  "row_errors": [
    {
      "row": 3,
      "name": null,
      "messages": [
        "Name is required."
      ]
    },
    {
      "row": 4,
      "name": "Lost",
      "messages": [
        "Location 'Atlantis' was not found."
      ]
    }
  ],
  "total_rows": 3
}
```

File-level problems (no file, empty file, missing required columns, unreadable file) return `422` with just `errors`.

### POST /users/credential_sheet
Role: admin. JSON body `{ "format": "xlsx" | "pdf", "entries": [ { "name", "username", "password", "batch" } ] }` (1 to 5000 entries). The file is built only from the supplied entries; nothing is stored and nothing is looked up. Response is a download: `Content-Disposition: attachment; filename="credentials-YYYY-MM-DD.xlsx|pdf"`.
The sheet has columns `#`, `Name`, `Username`, `Password`, `Batch`. The audit log records only the entry count, never the passwords.

---

## Students and teachers

### GET /students/facets
Role: admin, teacher. What the student filters can offer: only the values that actually have students, with how many. Takes the same filters as `GET /students` (`q`, `location_id`, `grade_id`, `batch_type`, `batch_id`, `active`; several values comma separated). Each list is narrowed by the *other* filters but ignores its own, so choosing a location leaves only the classes taught there while the locations stay listed. Teachers count only students of their own batches.

```json
{
  "data": {
    "locations": [{ "id": 3, "name": "Sinnar", "count": 24 }],
    "grades": [{ "id": 11, "level": 11, "name": "Class 11", "count": 24 }],
    "batch_types": [{ "value": "regular", "count": 14 }, { "value": "integrated", "count": 10 }],
    "batches": [
      { "id": 41, "name": "PCM", "batch_type": "regular", "academic_year": "2026-27", "default_batch": false,
        "location": { "id": 3, "name": "Sinnar" }, "grade": { "id": 11, "level": 11, "name": "Class 11" }, "count": 14 }
    ]
  }
}
```

### GET /students
Role: admin, teacher. Students only. Teachers see only students in their assigned batches. Paginated. Query: `q`, `batch_id`, `course_id`, `location_id`, `grade_id`, `batch_type`, `active`, `sort`, `dir`. `batch_id`, `course_id`, `location_id`, `grade_id` and `batch_type` take one value or several, comma separated (`location_id=1,2`). Rows are the user row format.

Example (`GET /api/v1/students -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 1519,
      "username": "student8",
      "name": "In A",
      "role": "student",
      "email": null,
      "mobile": null,
      "active": true,
      "last_login_at": null,
      "photo_url": null,
      "student": {
        "roll_number": "1519",
        "parent_name": null,
        "parent_mobile": null,
        "extra_time_percent": 0,
        "batch": {
          "id": 785,
          "name": "A",
          "batch_type": "regular",
          "academic_year": "2026-27"
        },
        "course": {
          "id": 750,
          "name": "JEE 11"
        },
        "grade": {
          "id": 777,
          "level": 11,
          "name": "Class 11"
        },
        "location": {
          "id": 763,
          "name": "Pune"
        }
      }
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

### GET /teachers
Role: admin, teacher. Teachers only, same query and paging as `/users` (`q`, `active`, `sort`, `dir`).

## Teaching assignments

A teacher teaches a **subject in a class** (a class at a location, like Class 11 at Kothrud), or only in **one batch** of it (`batch_id`; empty means the whole class). A subject has **one teacher** for the whole class, or one per batch, never both: a whole-class row clashes with every batch of that class, a batch row only with the same batch or a whole-class row. A teacher can only be assigned subjects they teach (`subject_ids`), in classes where the subject is taught (the subject's classes in Organisation > Subjects). Taking a subject off a teacher removes that subject's class assignments.

What a teacher can see follows from this: the **batches of their assigned classes that study the assigned subject** (only the chosen batch for a batch assignment) (a class without batches counts as one). That list drives the students list, exam assignment, reports, announcements to "my batches" and the teacher dashboard. It is returned as read-only `teacher.batch_ids` on a single user. The syllabus rule for teachers (Organisation > Subjects) reads the same assignments.

### PUT /teachers/:id/assignments
Role: admin. Body `{ "assignments": [{ "subject_id": 1, "targets": [{ "course_id": 10, "batch_id": null }, { "course_id": 11, "batch_id": 52 }] }] }`; a target without `batch_id` is the whole class, and `"course_ids": [10, 11]` is shorthand for whole classes. Every listed subject gets exactly those targets (an empty list clears it); subjects not listed are left alone. All or nothing. Returns the teacher (user object). Errors: `409` when another teacher already teaches that subject in one of the classes or batches (`Physics in Class 11 · Kothrud · PCM is already taught by Meera Kulkarni.`); `422` for a subject the teacher does not teach, a class that does not study the subject, a batch that is not in the class or does not study the subject, the whole class and one of its batches in the same save, or an unknown class or batch. Audited as `teachers.assign_classes`.

### Admins who also teach
An admin keeps one admin account and can also teach: `PATCH /users/:id` with `also_teaches: true` (admins only; ignored and kept `false` for every other role) and `subject_ids` lists them with the teachers. They then count as teachers for `GET /teachers` (which lists teachers and admins with `also_teaches`), for assigning classes (`PUT /teachers/:id/assignments`, `POST /teaching_assignments`) and for the teacher data on the user (`teacher: { subject_ids, assignments, class_count, batch_ids }`). They keep every admin power: lists and reports are not narrowed to the batches they teach. `also_teaches: false` removes them from the teachers and clears their subjects and class assignments; the account stays an admin. `DELETE /teachers/:id` never deletes an admin (`422`). User objects of admins carry `also_teaches`.

### GET /teaching_assignments
Role: admin, teacher (read only). The map of who teaches what, where. Query: `subject_id`, `location_id`, `grade_id`, `course_id`, `teacher_id` (one id or comma separated), `q` (subject, teacher name or username), `status` (`assigned` default, `unassigned`, `all`), `page`, `per_page` (up to 200). Rows are sorted by subject, location and class: `{ id, subject {id,name}, course {id,name,location {id,name},grade {id,level,name}}, teacher {id,name,username} | null }`. With `unassigned` or `all`, subjects a class studies that nobody teaches appear with `id: null` and `teacher: null`. A class studies the subjects of its active batches, or its own subjects when it has no batches.

### POST /teaching_assignments
Role: admin. Body `{ "subject_id": 1, "course_id": 10, "teacher_id": 5 }`: makes that teacher the teacher of the subject in the class, replacing whoever had it. An empty `teacher_id` leaves the subject in that class without a teacher. Returns the row. `422` when the teacher does not teach the subject or the class does not study it. Audited as `teaching_assignments.set`.

### DELETE /teachers/:id
Role: admin. Deletes a teacher for good, with their subject and batch assignments, sessions and notifications. Returns `204`.

Only a teacher nothing refers to can go. A teacher who created questions (or question versions), exams, exam templates or announcements, resolved objections, or left audit entries (every login is one) is kept: `409` with a message such as `Teacher 'Asha' cannot be deleted because they have activity on record (12 questions, 3 exams). Deactivate the teacher instead: ...`. Deactivate with `DELETE /users/:id`, which keeps everything and blocks login. `422` for an admin deleting themselves or for a user who is not a teacher; `404` for an unknown id; `403` for non-admins. The deletion is audited as `teachers.delete`.

### POST /students/move
Role: admin. Body `{ "student_ids": [1, 2], "batch_id": 7 }`. Moves active students to the batch, closing their open enrollment and opening a new one (history is kept) and re-syncing exam rosters. All-or-nothing (`422` if any id is not an active student, the batch does not exist, or a roll number clashes in the target batch). Students already in the batch are counted in `unchanged`.

Example (`POST /api/v1/students/move -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "moved": 2,
    "unchanged": 0,
    "batch": {
      "id": 800,
      "name": "B",
      "batch_type": "regular",
      "academic_year": "2026-27",
      "active": true,
      "starts_on": null,
      "ends_on": null,
      "course": {
        "id": 760,
        "name": "JEE 11"
      },
      "grade": {
        "id": 787,
        "level": 11,
        "name": "Class 11"
      },
      "location": {
        "id": 769,
        "name": "Pune"
      },
      "student_count": 2
    },
    "student_ids": [
      1532,
      1531
    ]
  }
}
```

### POST /students/promote
Role: admin. Body `{ "from_batch_id": 3, "to_batch_id": 9, "student_ids": [..] }`; `student_ids` is optional (default: every active student in the source batch). The target batch must be in a higher class than the source (`422` otherwise; use move for same-class changes). Same history and roster behaviour as move.

Example (`POST /api/v1/students/promote -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "moved": 2,
    "unchanged": 0,
    "batch": {
      "id": 816,
      "name": "A",
      "batch_type": "regular",
      "academic_year": "2026-27",
      "active": true,
      "starts_on": null,
      "ends_on": null,
      "course": {
        "id": 771,
        "name": "JEE 12"
      },
      "grade": {
        "id": 798,
        "level": 12,
        "name": "Class 12"
      },
      "location": {
        "id": 774,
        "name": "Pune"
      },
      "student_count": 2
    },
    "student_ids": [
      1548,
      1549
    ]
  }
}
```

---

## Dashboards

Every key is always present; counts are `0` when there is no data.

### GET /dashboard/admin
Role: admin.
`students` and `teachers` are `{ total, active }`; `locations`, `classes`, `batches` count active ones. `questions_by_status` keys: `draft, ready, needs_review, archived`. `exams_by_phase` keys: `draft, upcoming, open, closed, cancelled` (from `Exam#phase`).

Example (`GET /api/v1/dashboard/admin -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "students": {
      "total": 2,
      "active": 1
    },
    "teachers": {
      "total": 1,
      "active": 1
    },
    "locations": 3,
    "classes": 2,
    "batches": 2,
    "questions_by_status": {
      "draft": 2,
      "ready": 1,
      "needs_review": 0,
      "archived": 0
    },
    "exams_by_phase": {
      "draft": 1,
      "upcoming": 1,
      "open": 1,
      "closed": 0,
      "cancelled": 1
    },
    "unread_notifications": 1
  }
}
```

Empty system:

Example (`GET /api/v1/dashboard/admin -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "students": {
      "total": 0,
      "active": 0
    },
    "teachers": {
      "total": 0,
      "active": 0
    },
    "locations": 0,
    "classes": 0,
    "batches": 0,
    "questions_by_status": {
      "draft": 0,
      "ready": 0,
      "needs_review": 0,
      "archived": 0
    },
    "exams_by_phase": {
      "draft": 0,
      "upcoming": 0,
      "open": 0,
      "closed": 0,
      "cancelled": 0
    },
    "unread_notifications": 0
  }
}
```

### GET /dashboard/teacher
Role: teacher. Counts for the teacher's own assignments: `students` (active students in their batches), `batches`, `subjects`, `questions_by_status` (questions in their subjects), `exams_by_phase` (exams they created), `unread_notifications`.

Example (`GET /api/v1/dashboard/teacher -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "students": {
      "total": 1,
      "active": 1
    },
    "batches": 1,
    "subjects": 1,
    "questions_by_status": {
      "draft": 0,
      "ready": 0,
      "needs_review": 0,
      "archived": 0
    },
    "exams_by_phase": {
      "draft": 1,
      "upcoming": 0,
      "open": 0,
      "closed": 0,
      "cancelled": 0
    },
    "unread_notifications": 1
  }
}
```

---

## Audit

Every create, update, deactivate, delete, reset, move, promote and bulk upload above writes an audit log row (`users.create`, `users.update`, `users.deactivate`, `users.reset_password`, `users.bulk_upload`, `users.credential_sheet`, `students.move`, `students.promote`, `locations.*`, `courses.*` (classes), `batches.*`) with the actor, record and before/after values. Passwords are never written. See `docs/api/communication.md` for reading the log.
