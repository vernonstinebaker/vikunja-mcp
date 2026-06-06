# Vikunja MCP Server

A Model Context Protocol (MCP) server for [Vikunja](https://vikunja.io/), written in Zig.

## Features

- **Projects**: CRUD, views, buckets, memberships (users + teams), share links, full project overviews
- **Tasks**: CRUD, comments, relations, assignments, attachments, labels, Kanban bucket moves, bulk operations, position updates, search/filters
- **Labels & Filters**: CRUD labels; create / list / get / delete saved filters
- **Teams**: CRUD teams, member management
- **Webhooks**: CRUD webhooks, update events, list available event types
- **Subscriptions & Reactions**: subscribe / unsubscribe to entities; add / list / delete reactions on tasks and comments
- **Notifications**: list, mark read, mark all read
- **API tokens**: list, create, delete (manage your own Vikunja API tokens)
- **Misc**: instance info, user search, current-user lookup

## Building & Deployment

```bash
zig build
```

The project supports three primary deployment targets in this environment:

- **vdsmini / localhost** (macOS arm64) — native binary installed to `~/bin`
- **radxa** (aarch64-linux-musl)
- **orangepi** (riscv64-linux-musl)

By default the helper script deploys to **all three** with no single host favored:

```bash
# Deploy everywhere (recommended default)
bash build-and-deploy.sh

# Deploy only to the two remotes
DEPLOY_TARGETS=radxa,orangepi bash build-and-deploy.sh

# Custom remote bin directory (use absolute paths on remotes)
DEPLOY_BIN_DIR=/home/vds/bin bash build-and-deploy.sh
```

See `build-and-deploy.sh` for all supported environment variables.

## Running (local development)

```bash
export VIKUNJA_URL="https://plan.agility.plus"
export VIKUNJA_TOKEN="tk_..."

./zig-out/bin/vikunja-mcp
```

## MCP Tools

### Projects
- `vikunja_list_projects` — List all projects
- `vikunja_get_project` — Get project details
- `vikunja_create_project` — Create a project (optionally nested under a parent)
- `vikunja_update_project` — Update title/description/archived
- `vikunja_delete_project` — Delete a project
- `vikunja_duplicate_project` — Duplicate a project
- `vikunja_list_views` — List views of a project
- `vikunja_get_view` — Get a single view
- `vikunja_create_view` — Create a view (list/kanban/gantt/table)
- `vikunja_update_view` — Update a view's title / filter / configuration
- `vikunja_delete_view` — Delete a view
- `vikunja_list_buckets` — List Kanban buckets of a view
- `vikunja_create_bucket` — Create a Kanban bucket
- `vikunja_update_bucket` — Rename a bucket
- `vikunja_delete_bucket` — Delete a bucket
- `vikunja_list_view_tasks` — List tasks in a specific project view (canonical endpoint)
- `vikunja_describe_project` — **Single-call overview of a project: views, buckets, per-bucket task counts.** Use this for "what's the state of this project?" before drilling in.
- `vikunja_list_project_shares` — List share links
- `vikunja_create_project_share` — Create a share link
- `vikunja_list_project_users` — List users with access
- `vikunja_add_project_user` — Grant a user access
- `vikunja_update_project_user` — Change a user's permission
- `vikunja_remove_project_user` — Revoke a user's access
- `vikunja_list_project_teams` — List teams with access
- `vikunja_add_project_team` — Grant a team access
- `vikunja_update_project_team` — Change a team's permission
- `vikunja_remove_project_team` — Revoke a team's access

### Tasks
- `vikunja_list_tasks` — List all tasks (paginates automatically)
- `vikunja_count_tasks` — Count tasks with optional filter / project
- `vikunja_get_task` — Get task details
- `vikunja_create_task` — Create a task (optionally in a Kanban bucket)
- `vikunja_update_task` — Update any field (title, description, done, priority, dates, bucket, position, percent done, is_favorite, ...)
- `vikunja_delete_task` — Delete a task permanently
- `vikunja_complete_task` — Mark a task as done
- `vikunja_duplicate_task` — Duplicate a task
- `vikunja_update_task_position` — Set a task's position within a view (for drag-and-drop reordering)
- `vikunja_bulk_update_tasks` — Update many tasks in one call
- `vikunja_mark_task_read` — Mark a task as read for the current user
- `vikunja_move_task_to_bucket` — Move a task to a specific Kanban bucket (column)
- `vikunja_list_bucket_tasks` — List tasks in a specific Kanban bucket (uses the canonical view endpoint)
- `vikunja_add_comment` / `vikunja_list_comments` / `vikunja_get_comment` / `vikunja_edit_comment` / `vikunja_delete_comment` — Comment CRUD
- `vikunja_list_assignees` / `vikunja_assign_task` / `vikunja_unassign_task` / `vikunja_bulk_assign_task` — Assignment management
- `vikunja_create_relation` / `vikunja_delete_relation` — Task relations (subtask, blocking, related, ...)
- `vikunja_get_task_labels` / `vikunja_bulk_update_task_labels` / `vikunja_add_label_to_task` / `vikunja_remove_label_from_task` — Label management on tasks
- `vikunja_list_attachments` / `vikunja_get_attachment` / `vikunja_delete_attachment` — Attachment metadata (uploads are not yet supported)

### Labels & Filters
- `vikunja_list_labels` / `vikunja_get_label` / `vikunja_create_label` / `vikunja_update_label` / `vikunja_delete_label` — Label CRUD
- `vikunja_list_filters` / `vikunja_get_filter` / `vikunja_create_filter` / `vikunja_delete_filter` — Saved filters

### Teams
- `vikunja_list_teams` / `vikunja_create_team` / `vikunja_get_team` / `vikunja_update_team` / `vikunja_delete_team` — Team CRUD
- `vikunja_list_team_members` / `vikunja_add_team_member` / `vikunja_remove_team_member` — Member management

### Webhooks & Sharing
- `vikunja_list_webhooks` / `vikunja_create_webhook` / `vikunja_update_webhook` / `vikunja_delete_webhook` — Webhook CRUD
- `vikunja_list_webhook_events` — List available webhook event types
- `vikunja_list_shares` / `vikunja_create_share` / `vikunja_delete_share` — Share links

### Subscriptions
- `vikunja_subscribe` / `vikunja_unsubscribe` — Subscribe to an entity (e.g. `entity=project`, `entity_id=4`)

### Notifications
- `vikunja_list_notifications` — List all notifications
- `vikunja_mark_notification_read` — Mark a single notification as read or unread
- `vikunja_mark_all_notifications_read` — Mark all as read

### API tokens
- `vikunja_list_tokens` — List tokens owned by the current user
- `vikunja_create_token` — Create a new token (returns the secret — save it!)
- `vikunja_delete_token` — Delete a token

### Reactions
- `vikunja_list_reactions` — List reactions on a task or comment
- `vikunja_add_reaction` — Add a reaction (idempotent)
- `vikunja_delete_reaction` — Remove the current user's reaction

### Misc
- `vikunja_get_info` — Vikunja instance info (version, frontend URL, motd, settings)
- `vikunja_list_users` — List / search users
- `vikunja_get_current_user` — The authenticated user

## Testing

Run unit tests:

```bash
zig build test
```

Run integration tests against a live Vikunja instance:

```bash
export VIKUNJA_URL="https://your-instance.com"
export VIKUNJA_TOKEN="your-token"
zig build test-integration
```

The test suite includes:
- Per-endpoint unit tests (serialization, parameter parsing, JSON parsing edge cases)
- A **completeness test** that asserts every registered tool has a unique `vikunja_`-prefixed name, a non-empty description, a parseable JSON input schema, and a non-null handler
- A **presence test** for each module that enumerates every expected tool name

## Project Structure

```
vikunja-mcp/
├── build.zig                    # Build configuration
├── build.zig.zon                # Dependencies
├── src/
│   ├── main.zig                 # Entry point
│   ├── client.zig               # HTTP client (Zig 0.16 std.http)
│   ├── mcp/
│   │   └── server.zig           # MCP protocol implementation
│   └── vikunja/
│       ├── params.zig           # Shared parameter parsing helpers
│       ├── endpoints.zig        # Aggregates all endpoint modules
│       └── endpoints/
│           ├── projects.zig     # Projects, views, buckets, members
│           ├── tasks.zig        # Tasks, comments, relations, attachments
│           ├── labels.zig       # Labels & saved filters
│           ├── teams.zig        # Teams
│           ├── webhooks.zig     # Webhooks & shares
│           └── misc.zig         # Info, users, tokens, notifications, subs, reactions
└── tests/
    └── runtime.zig              # Mock-server integration tests
```

## License

MIT
