# Notifications, announcements and audit API

Base path: `/api/v1`. All endpoints need `Authorization: Bearer <token>` and return JSON (envelope as in `docs/ARCHITECTURE.md`: `{ "data": ... }`, lists with `"meta": { page, per_page, total, pages }`, errors `{ "errors": [...] }`).
Examples are copied from the request specs in `spec/requests/communication/*`; IDs are only illustrative.

---

## Notifications (any signed-in user, own notifications only)

Fields: `id, kind, title, body, data, read, read_at, created_at`. `kind` examples: `announcement`, `exam_scheduled`. `data` carries ids for deep links (e.g. `{ "announcement_id": 5 }`).

### GET /notifications
Newest first. Paginated (`page`, `per_page`). Query: `unread=true` returns unread only. `meta.unread_count` is always the total number of unread notifications (independent of paging and filter), handy for the bell badge.

Example (`GET /api/v1/notifications -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 163,
      "kind": "exam_scheduled",
      "title": "Fresh",
      "body": "Physics test on Monday.",
      "data": {},
      "read": false,
      "read_at": null,
      "created_at": "2026-10-16T00:07:25+05:30"
    },
    {
      "id": 164,
      "kind": "exam_scheduled",
      "title": "Read one",
      "body": "Physics test on Monday.",
      "data": {},
      "read": true,
      "read_at": "2026-10-15T23:07:25+05:30",
      "created_at": "2026-10-15T00:07:25+05:30"
    }
  ],
  "meta": {
    "page": 1,
    "per_page": 20,
    "total": 3,
    "pages": 1,
    "unread_count": 2
  }
}
```

### GET /notifications/unread_count

Example (`GET /api/v1/notifications/unread_count -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "unread_count": 2
  }
}
```

### POST /notifications/:id/read
Marks one notification read (idempotent). Another user's notification returns `404`.

Example (`POST /api/v1/notifications/:id/read -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "id": 175,
    "kind": "exam_scheduled",
    "title": "New exam scheduled",
    "body": "Physics test on Monday.",
    "data": {},
    "read": true,
    "read_at": "2026-10-16T00:07:25+05:30",
    "created_at": "2026-10-16T00:07:25+05:30"
  }
}
```

### POST /notifications/read_all
Marks all of the caller's unread notifications read.

Example (`POST /api/v1/notifications/read_all -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "updated": 2,
    "unread_count": 0
  }
}
```

### Emails
Notifications created with email enabled are also emailed to the user's `email` by `NotificationEmailJob`, which sets `emailed_at` (never sends twice). `ParentEmailJob.perform_later(student_id, kind, title, body)` emails the student's `parent_email`. The sender is the `MAIL_FROM` environment variable. Delivery: in production set `SMTP_ADDRESS` (plus optional `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_DOMAIN`, `SMTP_STARTTLS`); in development mails are kept in memory (`:test` delivery) unless `SMTP_ADDRESS` is set.

---

## Announcements

Fields: `id, title, body, audience, author {id, name}, published_at, expires_at, status, created_at, updated_at`.
`status`: `current` (published and not expired), `scheduled` (published_at in the future), `expired`.
`audience` is either `{ "all": true }` or any combination of `{ "location_ids": [..], "grade_ids": [..], "batch_ids": [..] }`. A student matches if they are in any listed location, class or batch.
**Teachers may announce only to their own batches:** their `audience` must be `{ "batch_ids": [..] }` with batches they teach (`User#teaching_batch_ids`). Any `all`, `location_ids`, `grade_ids`, or a batch they do not teach is refused with `403` (on create and on update). Admins are unrestricted.

### GET /announcements
Role: any signed-in user. Paginated, newest `published_at` first. Optional `scope=all`.
- Student: only current announcements whose audience includes them (`scope` is ignored).
- Teacher: current announcements for their assigned batches (matched through the batch, its location and its class). With `scope=all` also their own announcements in any status.
- Admin: current announcements; with `scope=all` every announcement including scheduled and expired ones.

Example (`GET /api/v1/announcements -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 201,
      "title": "M1 batch",
      "body": "The centre is closed on Friday.",
      "audience": {
        "batch_ids": [
          877
        ]
      },
      "author": {
        "id": 1672,
        "name": "User 80"
      },
      "published_at": "2026-10-15T23:07:24+05:30",
      "expires_at": null,
      "status": "current",
      "created_at": "2026-10-16T00:07:24+05:30",
      "updated_at": "2026-10-16T00:07:24+05:30"
    },
    {
      "id": 199,
      "title": "Everyone",
      "body": "The centre is closed on Friday.",
      "audience": {
        "all": true
      },
      "author": {
        "id": 1672,
        "name": "User 80"
      },
      "published_at": "2026-10-15T23:07:24+05:30",
      "expires_at": null,
      "status": "current",
      "created_at": "2026-10-16T00:07:24+05:30",
      "updated_at": "2026-10-16T00:07:24+05:30"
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

### GET /announcements/:id
Visible announcements only (same rules as `scope=all` for the caller); otherwise `404`.

### POST /announcements
Role: admin, teacher. Body (JSON): `title`, `body`, `audience` (required), `published_at` (default now; ISO-8601), `expires_at` (optional, must be after `published_at`).
When the announcement is already published, every active student in the audience gets an in-app notification (kind `announcement`, no email); `meta.notified` is the number. A future `published_at` schedules the notifications for that time (`meta.notified` is `0`). Notifications are sent only on create, never again on edits.

Example (`POST /api/v1/announcements -> HTTP 201`, from the request spec):

```json
{
  "data": {
    "id": 193,
    "title": "Holiday",
    "body": "Closed on Friday",
    "audience": {
      "all": true
    },
    "author": {
      "id": 1656,
      "name": "User 76"
    },
    "published_at": "2026-10-16T00:07:24+05:30",
    "expires_at": null,
    "status": "current",
    "created_at": "2026-10-16T00:07:24+05:30",
    "updated_at": "2026-10-16T00:07:24+05:30"
  },
  "meta": {
    "notified": 2
  }
}
```

Validation errors (`422`):

Example (`POST /api/v1/announcements -> HTTP 422`, from the request spec):

```json
{
  "errors": [
    "The expiry must be after the publish time."
  ]
}
```

### PATCH /announcements/:id
Role: admin (any), teacher (own only; `403` otherwise). Same keys as create, send only what changes. A teacher's `audience` change is held to the same rule as create: a non-taught batch or a non-batch audience is `403` and the announcement keeps its old audience.

Example (`PATCH /api/v1/announcements/:id -> HTTP 200`, from the request spec):

```json
{
  "data": {
    "id": 230,
    "title": "Renamed",
    "body": "The centre is closed on Friday.",
    "audience": {
      "grade_ids": [
        859
      ]
    },
    "author": {
      "id": 1688,
      "name": "Teacher 24"
    },
    "published_at": "2026-10-15T23:07:25+05:30",
    "expires_at": null,
    "status": "current",
    "created_at": "2026-10-16T00:07:25+05:30",
    "updated_at": "2026-10-16T00:07:25+05:30"
  }
}
```

### DELETE /announcements/:id
Role: admin (any), teacher (own only). `204`. Notifications already sent stay in users' lists.

---

## Audit logs (admin only)

Rows are append-only (never edited or deleted). Fields: `id, action, actor {id, name, username, role} | null, actor_name, auditable_type, auditable_id, changeset, metadata, ip_address, user_agent, created_at`. `changeset` holds `{ "field": [before, after] }`.

### GET /audit_logs
Newest first, paginated. Query filters (all optional, combined with AND):

| Param | Meaning |
|---|---|
| `actor_id` | user who did it |
| `action` | prefix match, e.g. `users.` for every user action or `users.create` |
| `auditable_type`, `auditable_id` | the record affected, e.g. `User` + `42` |
| `from`, `to` | date (`2026-10-01`) or date-time. A `to` given as a plain date includes that whole day |
| `q` | free text over action, record type, actor name/username, details and changes |

Send `action` in the query string (`/audit_logs?action=users.`). An invalid date returns `422`.

Example (`GET /api/v1/audit_logs -> HTTP 200`, from the request spec):

```json
{
  "data": [
    {
      "id": 379,
      "action": "users.create",
      "actor": {
        "id": 1707,
        "name": "Asha Admin",
        "username": "user88",
        "role": "admin"
      },
      "actor_name": "Asha Admin",
      "auditable_type": "User",
      "auditable_id": 1708,
      "changeset": {
        "name": [
          null,
          "Zed"
        ]
      },
      "metadata": {
        "role": "student"
      },
      "ip_address": null,
      "user_agent": null,
      "created_at": "2026-10-15T23:07:25+05:30"
    },
    {
      "id": 380,
      "action": "auth.login",
      "actor": {
        "id": 1708,
        "name": "Student 86",
        "username": "student92",
        "role": "student"
      },
      "actor_name": "Student 86",
      "auditable_type": null,
      "auditable_id": null,
      "changeset": {},
      "metadata": {},
      "ip_address": null,
      "user_agent": null,
      "created_at": "2026-10-15T22:07:25+05:30"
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

### GET /audit_logs/export
Same filters, returns an Excel download (`audit-log-YYYY-MM-DD.xlsx`, at most 50,000 rows). Columns: Time, Actor, Username, Role, Action, Record type, Record id, Changes, Details, IP address, User agent. The export itself is logged as `audit_logs.export`.
