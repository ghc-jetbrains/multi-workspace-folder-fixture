# multi-workspace-folder-fixture

A scale-test fixture: an IntelliJ-native project where each `module-XXX`
is declared as a separate IntelliJ Module via its own `.iml` file, and the
project's top-level directory is intentionally NOT itself a content root.

Useful as a workload when investigating IDE plugin behaviour against many
sibling content roots (indexing time, memory pressure, file watcher
behaviour, etc.).

## Branches

| Branch | Modules | Approx Java LOC |
|---|---|---|
| `main` | 0 (script + docs only) | — |
| `modules-10` | 10 | ~18,000 |
| `modules-20` | 20 | ~36,000 |
| `modules-30` | 30 | ~54,000 |
| `modules-40` | 40 | ~72,000 |
| `modules-150` | 150 | ~270,000 |

## Quick start

```bash
git clone https://github.com/ghc-jetbrains/multi-workspace-folder-fixture.git
cd multi-workspace-folder-fixture
git checkout modules-150
```

Then in IntelliJ IDEA: `File → Open…` → select this directory. IntelliJ
opens immediately (no Gradle import — the `.idea/` is committed).

## How to regenerate or vary the shape

The size branches store pre-generated content for convenience, but
everything is produced by `generate.ps1`. Re-run it on any branch (or in a
fresh directory) to vary the shape:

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
