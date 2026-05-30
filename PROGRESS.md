# Vikunja MCP Project Progress

> **DEPRECATED / HISTORICAL**
> 
> This file was a temporary scratchpad during development.
> 
> **Current canonical documentation lives in:**
> - `README.md` (in this repo) — build, run, tools, and deployment overview
> - The WebDAV server at `http://orangepi:8080/docs/` (especially `vikunja-mcp-deployment.md` and `ai-agent-mcp-environment.md`) — living operational notes used by multiple agents
> - `AGENTS.md` (root of the nullclaw repo) for agent-specific guidance
>
> **Please do not add new information here.** Relevant content has been (or should be) moved to the locations above.
> This file may be deleted in the future.

**Goal:** Build a Zig-based MCP server for Vikunja API  
**Testing Instance:** plan.agility.plus (API v2.3.0)  
**Zig Version:** 0.16.0  
**Last Updated:** 2026-05-29 (historical)

---

## Implementation Status

| Module | Category | Tools | Status |
|--------|----------|-------|--------|
| `projects.zig` | Projects, Views, Buckets, Shares | 15 | ✅ Done |
| `tasks.zig` | Tasks, Comments, Assignees, Relations, Bucket Move | 16 | ✅ Done |
| `labels.zig` | Labels, Filters | 5 | ✅ Done |
| `teams.zig` | Teams, Members | 6 | ✅ Done |
| `webhooks.zig` | Webhooks, Shares | 6 | ✅ Done |
| **Total** | | **48 tools** | |

---

## MCP Tools

### Projects & Views
- `vikunja_list_projects` - List all projects
- `vikunja_get_project` - Get project details
- `vikunja_create_project` - Create a new project
- `vikunja_update_project` - Update a project
- `vikunja_delete_project` - Delete a project
- `vikunja_duplicate_project` - Duplicate a project
- `vikunja_list_views` - List project views
- `vikunja_create_view` - Create a view (list/kanban/gantt/table)
- `vikunja_delete_view` - Delete a view
- `vikunja_list_buckets` - List Kanban buckets
- `vikunja_create_bucket` - Create a Kanban bucket
- `vikunja_delete_bucket` - Delete a Kanban bucket
- `vikunja_list_project_shares` - List share links
- `vikunja_create_project_share` - Create a share link

### Tasks
- `vikunja_list_tasks` - List all tasks with optional filter
- `vikunja_count_tasks` - Count tasks with optional filter
- `vikunja_get_task` - Get task details
- `vikunja_create_task` - Create a task (supports `bucket_id` for direct Kanban placement)
- `vikunja_update_task` - Update a task
- `vikunja_delete_task` - Delete a task
- `vikunja_complete_task` - Mark task as done
- `vikunja_add_comment` - Add comment to task
- `vikunja_list_comments` - List comments on a task
- `vikunja_list_assignees` - List assignees of a task
- `vikunja_assign_task` - Assign a user to a task
- `vikunja_unassign_task` - Remove a user assignment
- `vikunja_create_relation` - Create a relation between tasks
- `vikunja_delete_relation` - Delete a relation between tasks
- `vikunja_move_task_to_bucket` - Move a task to a specific Kanban bucket
- `vikunja_list_bucket_tasks` - List tasks in a specific Kanban bucket/column (reliable alternative to filter-based queries for columns like "Doing")

### Labels & Filters
- `vikunja_list_labels` - List all labels
- `vikunja_create_label` - Create a label
- `vikunja_delete_label` - Delete a label
- `vikunja_add_label_to_task` - Add label to task
- `vikunja_list_filters` - List saved filters

### Teams
- `vikunja_list_teams` - List all teams
- `vikunja_create_team` - Create a team
- `vikunja_get_team` - Get team details
- `vikunja_delete_team` - Delete a team
- `vikunja_list_team_members` - List team members
- `vikunja_add_team_member` - Add member to team

### Webhooks & Sharing
- `vikunja_list_webhooks` - List project webhooks
- `vikunja_create_webhook` - Create a webhook
- `vikunja_delete_webhook` - Delete a webhook
- `vikunja_list_shares` - List project shares
- `vikunja_create_share` - Create a share link
- `vikunja_delete_share` - Delete a share

---

## Recent Changes (2026-05-29)

### New Features
- **`vikunja_move_task_to_bucket`** — Moves a task to a specific Kanban bucket using `POST /projects/{project}/views/{view}/buckets/{bucket}/tasks`
- **`bucket_id` on `vikunja_create_task`** — Creates a task directly in a Kanban bucket (single API call, no two-step needed)

### Zig 0.16 Migration
- `main.zig`: Replaced `GeneralPurposeAllocator` with `smp_allocator`, `std.c.getenv` with `Io.Threaded.environ.process_environ.getPosix()`
- `client.zig`: Added `Io.Threaded` for HTTP client initialization
- `mcp/server.zig`: Updated `File.reader/writer` to pass `Io` parameter; rewrote stdin reading for pipe compatibility
- `tasks.zig`: Updated `ArrayList.writer()` to use `Io.Writer.Allocating.fromArrayList()`

### Bug Fixes
- Fixed `handleToolsList` — replaced `Allocating` writer with simpler `std.fmt.allocPrint` approach
- Removed `std.log.err` for parse errors (caused test framework failures)
- Fixed cross-compilation by avoiding `std.c.getenv` (requires libc)

---

## Testing

```bash
# Run all tests (34 tests across 8 modules)
zig build test

# Build for current platform
zig build

# Build optimized release
zig build -Doptimize=ReleaseSmall
```

**Test Coverage:**
- Serialization: TaskCreate, TaskBucket, ProjectCreate, LabelCreate, TeamCreate, WebhookCreate
- Schema Validation: All tool schemas verified for required parameters
- Server: handleMessage for initialize, tools/list, tools/call, parse errors
- Enum Values: Priority, RelationKind, ViewKind

---

## Deployment

### Local (macOS arm64)
```bash
# Build and install
zig build -Doptimize=ReleaseSmall
cp zig-out/bin/vikunja-mcp ~/bin/vikunja-mcp

# Verify
file ~/bin/vikunja-mcp
# Expected: Mach-O 64-bit executable arm64
```

### Orangepi (riscv64-linux-musl)
```bash
# Cross-compile
zig build -Dtarget=riscv64-linux-musl -Doptimize=ReleaseSmall

# Deploy
ssh orangepi "rm -f ~/bin/vikunja-mcp"
scp zig-out/bin/vikunja-mcp orangepi:~/bin/vikunja-mcp

# Verify
ssh orangepi "file ~/bin/vikunja-mcp"
# Expected: ELF 64-bit LSB executable, UCB RISC-V, statically linked
```

### Radxa (aarch64-linux-musl)
```bash
# Cross-compile
zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseSmall

# Deploy
ssh radxa "mkdir -p ~/bin"
scp zig-out/bin/vikunja-mcp-aarch64 radxa:~/bin/vikunja-mcp

# Verify
ssh radxa "file ~/bin/vikunja-mcp"
# Expected: ELF 64-bit LSB executable, ARM aarch64, statically linked
```

### Using build-and-deploy.sh
```bash
# Deploy to orangepi (default)
DEPLOY_HOST=orangepi bash build-and-deploy.sh

# Deploy to radxa
DEPLOY_HOST=radxa bash build-and-deploy.sh
```

---

## Environment Variables

```bash
export VIKUNJA_URL="https://plan.agility.plus"
export VIKUNJA_TOKEN="tk_..."
```

---

## API Quirks (Vikunja)

- **PUT** creates resources (not POST)
- **POST** updates resources (not PUT)
- **DELETE** works normally
- Tasks are created under a **project** — each project must exist first
- Moving tasks between buckets: use `POST /projects/{p}/views/{v}/buckets/{b}/tasks` with `{"task_id": N, "project_view_id": V}`
- Or set `bucket_id` directly when creating a task with `PUT /projects/{id}/tasks`
- **Listing tasks in a bucket/column** (e.g. "Doing"): the `/buckets/{b}/tasks` path only supports POST (for moves). Use `GET /tasks?project_id=...&filter=bucket_id%20%3D%20...` (project_id as top-level query param is required for the filter to work correctly; folding it into the filter string causes fallback to full project results). The `list_buckets` "count" fields may report 0 even when tasks are present in the UI. The new `vikunja_list_bucket_tasks` tool handles the correct query.

---

## Project Structure

```
vikunja-mcp/
├── build.zig                    # Build configuration
├── build.zig.zon                # Package manifest
├── build-and-deploy.sh          # Cross-compile and deploy script
├── PROGRESS.md                  # This file
├── README.md                    # Usage documentation
├── src/
│   ├── main.zig                 # Entry point
│   ├── client.zig               # HTTP client (Vikunja API)
│   ├── mcp/
│   │   └── server.zig           # MCP protocol implementation
│   └── vikunja/
│       ├── endpoints.zig        # Aggregates all endpoints
│       └── endpoints/
│           ├── projects.zig     # Projects, Views, Buckets, Shares
│           ├── tasks.zig        # Tasks, Comments, Relations, Bucket Move
│           ├── labels.zig       # Labels & Filters
│           ├── teams.zig        # Teams & Members
│           └── webhooks.zig     # Webhooks & Shares
└── tests/
    └── integration.zig          # Integration tests
```
