# multi-workspace-folder-fixture

A reproduction fixture for a GitHub Copilot IntelliJ plugin performance issue
where projects with many IntelliJ Modules — each with its own content root,
none being a parent of another — cause runaway CPU / memory usage in the
`copilot-language-server` (CLS) process.

Confirmed reproduction: with **150 modules** on Windows,
`copilot-language-server.exe` reaches **~10 GB working set / ~33 GB private
bytes** within a few minutes of the IDE being open.

## Hypothesis

When IntelliJ has N Modules whose content roots are siblings (not nested
under a common content root), the JB plugin's
`AgentWorkspaceFolders.getAllWorkspaceFolders()` sends N LSP workspace
folders to CLS. CLS then creates per-folder instances of:

- `WorkspaceFileIndex` (tracks file URIs, drives file change events)
- `TfidfChunkSearch` (one Node.js worker thread + one sqlite database)
- `EmbeddingsChunkSearch`
- `CodeSearchWorkspaceDiffTracker` (spawns `git diff -z` every 2 minutes)

Plus one walk per workspace folder through `RepositoryManager.getRepo()`,
which spawns `git config --list` and is backed by an LRU cache of size 100 —
so for N > 100, repeat calls thrash and re-spawn `git`.

The result is N-fold amplification of file I/O, git subprocess spawns, worker
threads, sqlite databases, and in-memory state.

The fixture exercises this by generating an IntelliJ-native (no-Gradle)
project where each `module-XXX` is declared via its own `.iml`, and the
top-level directory is intentionally NOT itself a content root. This means
`getAllWorkspaceFolders()` cannot filter the modules out as children of a
common parent — all N are sent to CLS.

## Branches

| Branch | Modules | Approx Java LOC |
|---|---|---|
| `main` | 0 (script + docs only) | — |
| `modules-10` | 10 | ~18,000 |
| `modules-20` | 20 | ~36,000 |
| `modules-30` | 30 | ~54,000 |
| `modules-40` | 40 | ~72,000 |
| `modules-150` | 150 | ~270,000 |

Use the smaller branches to confirm the trend (memory should grow
proportionally to N), and `modules-150` to reproduce the runaway numbers
reported by users.

## Quick start

```bash
git clone https://github.com/ghc-jetbrains/multi-workspace-folder-fixture.git
cd multi-workspace-folder-fixture
git checkout modules-150
```

Then in IntelliJ IDEA: `File → Open…` → select this directory. IntelliJ
should open immediately (no Gradle import — the `.idea/` is committed).

## How to verify the reproduction

1. After IntelliJ finishes indexing, open the JB plugin log:
   `Help → Show Log in Files` → `idea.log`.

2. Grep for the message printed by JB's `WorkspaceFileWatcher` whenever CLS
   asks for watched files for a workspace folder:

   ```
   Watching .* files in workspace:
   ```

   You should see one line per module — i.e. **N entries** for the
   `modules-N` branch. If you only see one, the multi-workspace-folder
   shape was not preserved (filter dropped the extras).

3. Watch the `copilot-language-server` process. On Windows use Process
   Explorer or System Informer (look at *Working set* and *Private bytes*).
   On Linux/macOS use `htop` or `top -pid <pid>`.

4. To accelerate the climb, open Copilot Chat and use **Agent mode** for a
   few rounds (ask it to read several files). Each tool-loop round triggers
   per-workspace-folder context collection, multiplying the work.

## How to regenerate or vary the shape

The branches store pre-generated content for convenience, but everything is
produced by `generate.ps1`. Re-run it on any branch (or in a fresh
directory) to vary the shape:

```powershell
.\generate.ps1 -Modules 50 -Force
.\generate.ps1 -Modules 200 -ClassesPerModule 50 -Force
.\generate.ps1 -Modules 30 -WithNestedAgentsMd -Force
```

See `.\generate.ps1 -?` for all parameters.

The script never overwrites `README.md`, `LICENSE`, or `generate.ps1` itself,
even with `-Force`.

## License

[MIT](./LICENSE).
