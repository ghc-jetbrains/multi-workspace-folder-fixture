<#
.SYNOPSIS
Generates a fixture project that reproduces a multi-workspace-folder
amplification issue in the GitHub Copilot IntelliJ plugin / language server.

.DESCRIPTION
Produces an IntelliJ-native (no-Gradle) project layout where each ``module-XXX``
is declared via its own ``.iml`` file, and the top-level directory is NOT
itself an IntelliJ content root.

The point of this shape: when ``ProjectRootManager.getContentRootsFromAllModules()``
runs in the JB plugin, it returns N content roots, none of which is a parent
of another. The ``AgentWorkspaceFolders.getAllWorkspaceFolders()`` filter
drops only child paths, so all N roots survive and JB sends N LSP workspace
folders to the copilot-language-server.

CLS then creates one ``WorkspaceFileIndex`` / ``TfidfChunkSearch`` /
``EmbeddingsChunkSearch`` / ``CodeSearchWorkspaceDiffTracker`` per workspace
folder, producing N-fold amplification of file I/O, git subprocess spawns
(``git config --list``, ``git diff -z``), worker threads, sqlite databases,
and in-memory state.

.PARAMETER Modules
Number of IntelliJ Modules to generate. Default 150.

.PARAMETER ClassesPerModule
Java classes per module. Default 30.

.PARAMETER LinesPerClass
Approximate LOC per generated Java class (padded with no-op methods).
Default 60.

.PARAMETER TsFilesPerModule
TypeScript files per module. Default 3.

.PARAMETER WithNestedAgentsMd
Sprinkle ``AGENTS.md`` / ``CLAUDE.md`` files at random module roots in
addition to the top-level ones. Useful for exercising CLS's nested
custom-instructions discovery code paths.

.PARAMETER NoGit
Skip ``git init`` and the seed commit. Default is to initialise a git repo
(CLS's simple-git diff tracker is dormant without one).

.PARAMETER Out
Output directory. Default is the current directory. Existing files inside
will be overwritten EXCEPT for ``README.md`` and ``LICENSE`` which are
treated as repo-owned and left alone.

.PARAMETER Force
Wipe ``Out`` before generating (preserves only ``.git/``, ``README.md``,
``LICENSE``, and ``generate.ps1``).

.EXAMPLE
.\generate.ps1 -Modules 150 -Force

.EXAMPLE
.\generate.ps1 -Modules 10 -ClassesPerModule 5
#>

[CmdletBinding()]
param(
    [int]$Modules = 150,
    [int]$ClassesPerModule = 30,
    [int]$LinesPerClass = 60,
    [int]$TsFilesPerModule = 3,
    [switch]$WithNestedAgentsMd,
    [switch]$NoGit,
    [string]$Out,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if (-not $Out) { $Out = (Get-Location).Path }
$rootDir = (Resolve-Path $Out -ErrorAction SilentlyContinue)
if (-not $rootDir) {
    $null = New-Item -ItemType Directory -Path $Out -Force
    $rootDir = (Resolve-Path $Out).Path
} else {
    $rootDir = $rootDir.Path
}

Write-Host ''
Write-Host "Out             : $rootDir"
Write-Host "Modules         : $Modules"
Write-Host "ClassesPerModule: $ClassesPerModule  (~$LinesPerClass LOC each)"
Write-Host "TsFilesPerModule: $TsFilesPerModule"
Write-Host "WithNestedAgentsMd: $WithNestedAgentsMd"
Write-Host "NoGit           : $NoGit"
Write-Host ''

# Files we never touch even with -Force (treated as repo-owned).
$preservedFiles = @('README.md', 'LICENSE', 'generate.ps1')
$preservedDirs  = @('.git')

if ($Force) {
    Write-Host "Wiping generated content from $rootDir ..." -ForegroundColor Yellow
    Get-ChildItem -Path $rootDir -Force | ForEach-Object {
        if ($_.PSIsContainer) {
            if ($preservedDirs -notcontains $_.Name) {
                Remove-Item -Recurse -Force $_.FullName
            }
        } else {
            if ($preservedFiles -notcontains $_.Name) {
                Remove-Item -Force $_.FullName
            }
        }
    }
}

# ── Helpers ────────────────────────────────────────────────────────────────
function Pad3([int]$n) { return $n.ToString('000') }
function Pad2([int]$n) { return $n.ToString('00') }

function Write-AllText {
    param([string]$Path, [string]$Content)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
    [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false))
}

function New-JavaClass {
    param(
        [int]$ModuleNum,
        [int]$ClassNum,
        [int]$TargetLines
    )
    $modPad   = Pad3 $ModuleNum
    $classPad = Pad2 $ClassNum
    $pkg      = "com.example.module$modPad"
    $name     = "Service$classPad"

    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("package $pkg;")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('import java.util.ArrayList;')
    [void]$sb.AppendLine('import java.util.List;')
    [void]$sb.AppendLine('import java.util.Map;')
    [void]$sb.AppendLine('import java.util.HashMap;')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('/**')
    [void]$sb.AppendLine(" * Auto-generated $name in module-$modPad.")
    [void]$sb.AppendLine(' * Repro fixture only - do not edit.')
    [void]$sb.AppendLine(' */')
    [void]$sb.AppendLine("public class $name {")
    [void]$sb.AppendLine("    private final String name = `"$name@module-$modPad`";")
    [void]$sb.AppendLine('    private final List<String> items = new ArrayList<>();')
    [void]$sb.AppendLine('    private final Map<String, Integer> counters = new HashMap<>();')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('    public String getName() {')
    [void]$sb.AppendLine('        return name;')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('    public void addItem(String item) {')
    [void]$sb.AppendLine('        items.add(item);')
    [void]$sb.AppendLine('        counters.merge(item, 1, Integer::sum);')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('    public int countOf(String item) {')
    [void]$sb.AppendLine('        return counters.getOrDefault(item, 0);')
    [void]$sb.AppendLine('    }')

    $methodIdx = 0
    while (($sb.ToString() -split "`n").Length -lt $TargetLines) {
        $methodIdx++
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine("    public int compute$methodIdx(int x) {")
        [void]$sb.AppendLine('        int acc = 0;')
        [void]$sb.AppendLine('        for (int i = 0; i < x; i++) {')
        [void]$sb.AppendLine("            acc += i * $methodIdx;")
        [void]$sb.AppendLine('        }')
        [void]$sb.AppendLine('        return acc;')
        [void]$sb.AppendLine('    }')
    }

    [void]$sb.AppendLine('}')
    return $sb.ToString()
}

function New-TsFile {
    param(
        [int]$ModuleNum,
        [int]$FileNum
    )
    $modPad  = Pad3 $ModuleNum
    $filePad = Pad2 $FileNum
    $template = @'
// Auto-generated util__N__ in module-__M__.

export interface Util__N__Config {
    readonly name: string;
    readonly enabled: boolean;
}

export class Util__N__ {
    private readonly items: string[] = [];

    constructor(private readonly config: Util__N__Config) {}

    public process(input: string): string {
        if (!this.config.enabled) {
            return input;
        }
        this.items.push(input);
        return `${this.config.name}: ${input}`;
    }

    public count(): number {
        return this.items.length;
    }
}

export function describeUtil__N__(u: Util__N__): string {
    return `util__N__ with ${u.count()} items`;
}
'@
    return $template.Replace('__N__', $filePad).Replace('__M__', $modPad)
}

# ── Top-level files (never overwrites README.md / LICENSE / generate.ps1) ─
$gitignore = @'
# Build outputs
build/
out/
target/
bin/

# Node-style (in case TS tooling drops anything here)
node_modules/
dist/

# IntelliJ runtime artefacts (keep .idea/modules.xml + misc.xml + encodings.xml,
# they ARE the project definition)
.idea/workspace.xml
.idea/usage.statistics.xml
.idea/shelf/
.idea/dictionaries/
.idea/tasks.xml
.idea/uiDesigner.xml
'@
Write-AllText (Join-Path $rootDir '.gitignore') $gitignore

$rootAgents = @"
# multi-workspace-folder-fixture (module-XXX content)

This is the generated content of the multi-workspace-folder reproduction
fixture. The fixture has $Modules IntelliJ Modules.

Do not read these files - they are mechanically generated and contain no
real logic.

See the repository ``README.md`` for the full hypothesis and how to verify
the reproduction.
"@
Write-AllText (Join-Path $rootDir 'AGENTS.md') $rootAgents
Write-AllText (Join-Path $rootDir 'CLAUDE.md') $rootAgents

$tsconfig = @'
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "outDir": "dist",
    "noEmit": true
  },
  "include": ["module-*/src/main/typescript/**/*.ts"]
}
'@
Write-AllText (Join-Path $rootDir 'tsconfig.json') $tsconfig

$packageJson = @'
{
  "name": "multi-workspace-folder-fixture",
  "version": "0.0.0",
  "private": true,
  "description": "Repro fixture for GitHub Copilot IntelliJ plugin multi-workspace-folder amplification",
  "scripts": {
    "noop": "echo no-op"
  }
}
'@
Write-AllText (Join-Path $rootDir 'package.json') $packageJson

# ── Per-module ────────────────────────────────────────────────────────────
Write-Host "Generating $Modules modules ..."
$totalJava = 0
$totalTs   = 0
$nestedMdSlots = @()
if ($WithNestedAgentsMd) {
    $rng = [System.Random]::new(42)
    1..$Modules | ForEach-Object {
        if ($rng.NextDouble() -lt 0.10) { $nestedMdSlots += $_ }
    }
}

$start = Get-Date
for ($m = 1; $m -le $Modules; $m++) {
    $modPad = Pad3 $m
    $modDir = Join-Path $rootDir "module-$modPad"
    $javaPkgDir = Join-Path $modDir "src/main/java/com/example/module$modPad"
    $tsDir      = Join-Path $modDir 'src/main/typescript'

    # IntelliJ-native .iml. The crucial property: the only content root
    # declared is $MODULE_DIR$ (= the module-XXX/ directory). NO content
    # root for the parent dir is declared anywhere, so JB cannot filter
    # any of these out as children of a common parent.
    $iml = @"
<?xml version="1.0" encoding="UTF-8"?>
<module type="JAVA_MODULE" version="4">
  <component name="NewModuleRootManager" inherit-compiler-output="true">
    <exclude-output />
    <content url="file://`$MODULE_DIR`$">
      <sourceFolder url="file://`$MODULE_DIR`$/src/main/java" isTestSource="false" />
    </content>
    <orderEntry type="inheritedJdk" />
    <orderEntry type="sourceFolder" forTests="false" />
  </component>
</module>
"@
    Write-AllText (Join-Path $modDir "module-$modPad.iml") $iml

    for ($c = 1; $c -le $ClassesPerModule; $c++) {
        $classPad = Pad2 $c
        $body = New-JavaClass -ModuleNum $m -ClassNum $c -TargetLines $LinesPerClass
        Write-AllText (Join-Path $javaPkgDir "Service$classPad.java") $body
        $totalJava++
    }

    for ($t = 1; $t -le $TsFilesPerModule; $t++) {
        $body = New-TsFile -ModuleNum $m -FileNum $t
        Write-AllText (Join-Path $tsDir "util$(Pad2 $t).ts") $body
        $totalTs++
    }

    if ($nestedMdSlots -contains $m) {
        $nestedAgents = @"
# module-$modPad agent notes

Module-local instructions for module-$modPad. Auto-generated.
"@
        Write-AllText (Join-Path $modDir 'AGENTS.md') $nestedAgents
        Write-AllText (Join-Path $modDir 'CLAUDE.md') $nestedAgents
    }

    if (($m % 10) -eq 0 -or $m -eq $Modules) {
        $elapsed = (Get-Date) - $start
        Write-Host ("  [{0,3}/{1}] modules done  ({2:n1}s elapsed)" -f $m, $Modules, $elapsed.TotalSeconds)
    }
}

# ── .idea/ project descriptor ─────────────────────────────────────────────
Write-Host ''
Write-Host "Writing .idea/ project descriptor ..." -ForegroundColor Cyan

$modulesXmlEntries = 1..$Modules | ForEach-Object {
    $modPad = Pad3 $_
    '      <module fileurl="file://$PROJECT_DIR$/module-' + $modPad + '/module-' + $modPad + '.iml" filepath="$PROJECT_DIR$/module-' + $modPad + '/module-' + $modPad + '.iml" />'
}
$modulesXml = @"
<?xml version="1.0" encoding="UTF-8"?>
<project version="4">
  <component name="ProjectModuleManager">
    <modules>
$($modulesXmlEntries -join "`r`n")
    </modules>
  </component>
</project>
"@
Write-AllText (Join-Path $rootDir '.idea\modules.xml') $modulesXml

$miscXml = @'
<?xml version="1.0" encoding="UTF-8"?>
<project version="4">
  <component name="ProjectRootManager" version="2" languageLevel="JDK_17" project-jdk-name="17" project-jdk-type="JavaSDK">
    <output url="file://$PROJECT_DIR$/out" />
  </component>
</project>
'@
Write-AllText (Join-Path $rootDir '.idea\misc.xml') $miscXml

$encodingsXml = @'
<?xml version="1.0" encoding="UTF-8"?>
<project version="4">
  <component name="Encoding" defaultCharsetForPropertiesFiles="UTF-8" />
</project>
'@
Write-AllText (Join-Path $rootDir '.idea\encodings.xml') $encodingsXml

$ideaGitignore = @'
# Strictly user-local IntelliJ runtime state - safe to ignore.
workspace.xml
usage.statistics.xml
shelf/
dictionaries/
tasks.xml
uiDesigner.xml
'@
Write-AllText (Join-Path $rootDir '.idea\.gitignore') $ideaGitignore

# ── git ───────────────────────────────────────────────────────────────────
if (-not $NoGit -and -not (Test-Path (Join-Path $rootDir '.git'))) {
    Write-Host ''
    Write-Host "Initialising git repo ..." -ForegroundColor Cyan
    Push-Location $rootDir
    try {
        git init --initial-branch=main 2>&1 | Out-Null
        git config user.email 'fixture@example.invalid'  2>&1 | Out-Null
        git config user.name  'Fixture Generator'         2>&1 | Out-Null
    } finally {
        Pop-Location
    }
}

# ── Summary ──────────────────────────────────────────────────────────────
$elapsed = (Get-Date) - $start
$totalLoc = ($totalJava * $LinesPerClass)

Write-Host ''
Write-Host "================ SUMMARY ================" -ForegroundColor Green
Write-Host ("Out          : {0}" -f $rootDir)
Write-Host ("Modules      : {0}" -f $Modules)
Write-Host ("Java files   : {0}  (~{1:n0} LOC, est)" -f $totalJava, $totalLoc)
Write-Host ("TS files     : {0}" -f $totalTs)
if ($WithNestedAgentsMd) {
    Write-Host ("Nested *.md  : {0} modules carry AGENTS.md/CLAUDE.md" -f $nestedMdSlots.Count)
}
Write-Host ("Elapsed      : {0:n1}s" -f $elapsed.TotalSeconds)
Write-Host ''
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "  1. In IntelliJ IDEA: File -> Open... -> select '$rootDir'."
Write-Host "     IntelliJ should detect .idea/ and open immediately, NO Gradle import."
Write-Host "  2. Verify all $Modules modules show in Project view as siblings."
Write-Host "  3. Open the JB plugin log (Help -> Show Log in Files) and grep for"
Write-Host "     'Watching .* files in workspace:' - you should see ~$Modules entries."
Write-Host "  4. Watch the copilot-language-server process. CPU and memory should"
Write-Host "     climb sharply as N grows."
