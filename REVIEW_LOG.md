# Review log

## Iteration 1 — 2026-12-10

### Snapshot

Branch: `mobileApp`

```
 M .cursor/skills/mobile-app-architecture/SKILL.md
 M .github/workflows/main.yml
 M .github/workflows/mobile-tests.yml
 M .gitignore
 M .kiro/skills/mobile-app-architecture.md
 M .vscode/launch.json
 M .vscode/tasks.json
 M AGENTS.md
 M AssetTag/AssetTag.csproj
 M MobileApp.Tests/MobileApp.Tests.csproj
 M MobileApp/MobileApp.csproj
 M MobileApp/Services/VersionCheckService.cs
 M MobileApp/ViewModels/UpdateAvailableViewModel.cs
 M MobileApp/Views/BarcodeScannerPage.xaml.cs
 M MobileData/MobileData.csproj
 M Portal/Portal.csproj
 M QWEN.md
 M README.md
 M Shared/Shared.csproj
?? .vscode/emulator-preflight.sh
?? .vscode/mobile-stop.sh
?? .vscode/settings.json
```

```
 .cursor/skills/mobile-app-architecture/SKILL.md  |  2 +-
 .github/workflows/main.yml                       | 10 ++--
 .github/workflows/mobile-tests.yml               |  2 +-
 .gitignore                                       |  5 ++
 .kiro/skills/mobile-app-architecture.md          |  2 +-
 .vscode/launch.json                              | 35 ++++++++++---
 .vscode/tasks.json                               | 67 +++++++++++++++++++++++-
 AGENTS.md                                        |  6 +--
 AssetTag/AssetTag.csproj                         | 17 +++---
 MobileApp.Tests/MobileApp.Tests.csproj           |  4 +-
 MobileApp/MobileApp.csproj                       | 40 +++++++-------
 MobileApp/Services/VersionCheckService.cs        |  2 +-
 MobileApp/ViewModels/UpdateAvailableViewModel.cs |  2 +-
 MobileApp/Views/BarcodeScannerPage.xaml.cs       |  4 +-
 MobileData/MobileData.csproj                     | 12 ++---
 Portal/Portal.csproj                             |  3 +-
 QWEN.md                                          | 12 ++---
 README.md                                        | 16 +++---
 Shared/Shared.csproj                             |  6 +--
 19 files changed, 170 insertions(+), 77 deletions(-)
```

Slice: working-tree diff covering the .NET 10 retarget and the uncommitted Android launch/preflight files.

Discovery:

- Repo root: `/home/helmut/Documents/My Projects/AssetTag`
- Build: `dotnet build AssetTag.sln`
- Test: `dotnet test MobileApp.Tests/MobileApp.Tests.csproj`
- Lint: none. `AGENTS.md:44` says "There are **no test projects** and **no lint/format commands** configured."
- Benchmark: none defined.
- SDK: 10.0.404. Workloads: maui-android 10.0.110/10.0.100.
- SQL Server port 1433 was open. Commit authorization is granted by the review request.

### Gate state

| Gate | State | Command | Evidence |
|---|---|---|---|
| Build | PASS | `dotnet build AssetTag.sln --no-restore -c Debug` | exit 0; `89 Warning(s)` `0 Error(s)` |
| Lint | N/A | none defined | `AGENTS.md:44` |
| Test | PASS | `dotnet test MobileApp.Tests/MobileApp.Tests.csproj --no-restore -c Debug --verbosity minimal` | `Passed!  - Failed:     0, Passed:   112, Skipped:     0, Total:   112` |
| Performance | N/A | none | classification C; no benchmark harness |

### Pass ledger

| Pass | State | Tools | Findings | Dismissals |
|---|---|---|---|---|
| 1 Bugs & control flow | done | Read, Grep, bash -n, setsid probe | none blocking | setsid PID stays alive; scripts parse |
| 2 Edge cases | done | Read | P3 wait-seconds validation; P3 machine JDK path | USB mismatch waits until timeout by design of the loop |
| 3 Security | done | `dotnet list AssetTag.sln package --vulnerable --include-transitive`, restore | none open | no vulnerable packages; local env file is gitignored |
| 4 Senior developer | done | build, test, `dotnet ef migrations has-pending-model-changes` | P3 MAUI deprecation warnings; host runtime note | EF models have no pending changes |
| 5 UI / UX | N/A | `git diff` | none | slice changes comments, project files, launch config, and docs; no XAML layout or Portal page markup |

### Findings

Fixed: none. No P0 or P1 finding was verified.

Dismissed:

- `.vscode/emulator-preflight.sh:123` `setsid "$EMU" -avd "$AVD_NAME"` — a background `setsid sleep 8` kept PID 85609 alive after 2 seconds, so the later `kill -0 "$EMU_PID"` check is not immediately false on this shell.
- `.vscode/launch.json:17-53` — mobile configs use `type` `maui`, `preLaunchTask` `maui: Build`, and `targetFramework` `net10.0-android`. Compounds start two configurations. No `postDebugTask` is attached.
- `MobileApp/Views/BarcodeScannerPage.xaml:47-51` uses `IsDetecting`, `IsTorchOn`, and `BarcodesDetected`. Those names are present in both ZXing.Net.MAUI.Controls 0.6.0 and 0.10.4 Android assemblies. The Android build succeeded, so the used surface still compiles. Device scanning was not run.
- `AssetTag` and `MobileData` EF checks both printed `No changes have been made to the model since the last migration.` Historical `ProductVersion` annotations such as `AssetTag/Migrations/ApplicationDbContextModelSnapshot.cs:20` `ProductVersion`, `9.0.9` do not require a new migration.
- `dotnet list AssetTag.sln package --vulnerable --include-transitive` reported no vulnerable packages for AssetTag, Portal, Shared, MobileApp, MobileData, or MobileApp.Tests.
- `MobileApp/Platforms/Android/AndroidManifest.xml:19` declares `android.permission.CAMERA`. `MobileApp/Services/BarcodeScannerService.cs:16-19` checks and requests camera permission before opening the scanner.

Open:

- P3 `.vscode/emulator-preflight.sh:35-36` — `WAIT_SECONDS="$ASSETTAG_ADB_WAIT_SECONDS"` is not checked as an integer before `[ "$elapsed" -ge "$WAIT_SECONDS" ]`. A non-numeric local override can break the wait loop. Record only.
- P3 `.vscode/emulator-preflight.sh:211-212` — fallback `JAVA_HOME="$HOME/.local/jdks/jdk-17.0.21.1+2"` is specific to this machine. A second fallback exists at line 214. Record only.
- P3 MAUI 10 warnings remain. `MobileApp/Controls/SkeletonLoader.xaml.cs:64-65` still calls `FadeTo`. Build reported CS0618 deprecations. Record only; call sites still compile.
- P4 `.gitignore` ends with `FodyWeavers.xsd` and no trailing newline. Record only.
- [UNVERIFIED] USB and emulator launch after the `net10.0-android` retarget were not re-run in this review.
- [UNVERIFIED] On-device barcode scanning after the ZXing.Net.Maui.Controls 0.10.4 update was not run.

Out of scope:

- `AGENTS.md:44` still says there are no test projects, while `MobileApp.Tests` exists and ran 112 tests. That sentence predates this slice except for the unchanged claim about lint.
- Hosted IIS must provide the .NET 10 runtime before the next API/Portal deploy. Not verified against the host.

### Teardown

Removed `/tmp/ralph-restore.log`, `/tmp/ralph-vuln.log`, `/tmp/ralph-build.log`, and `/tmp/ralph-test.log`. Did not remove `.cursor/ralph/done`, which existed before this run (`Sep 18 13:23`) and was not created here. No `.cursor/ralph` files were created by this review.

### Residual notes

Commit was not created. The commit rule requires every mandatory gate to be PASS. Lint is N/A because the repository defines no lint command. Changes remain in the working tree. `REVIEW_LOG.md` is the review record from this run.

## Iteration 1 — 2026-12-10 — location picker dark mode

### Snapshot

Branch: `mobileApp`

```
 M MobileApp/Views/AddAssetPage.xaml
```

```
 MobileApp/Views/AddAssetPage.xaml | 1 +
 1 file changed, 1 insertion(+)
```

Slice: working-tree change that sets the Add Asset location-row background.

Discovery:

- Repo root: `/home/helmut/Documents/My Projects/AssetTag`
- Build: `dotnet build AssetTag.sln`
- Test: `dotnet test MobileApp.Tests/MobileApp.Tests.csproj`
- Lint: none. `AGENTS.md:44` says "There are **no test projects** and **no lint/format commands** configured."
- Benchmark: none defined.
- Project touched: `MobileApp`.
- Emulator `emulator-5554` was already attached. Commit authorization is granted by the review request.

### Gate state

| Gate | State | Command | Evidence |
|---|---|---|---|
| Build | PASS | `dotnet build AssetTag.sln --no-restore -c Debug` | exit 0; `Build succeeded.` `0 Warning(s)` `0 Error(s)` |
| Lint | N/A | none defined | `AGENTS.md:44` |
| Test | PASS | `dotnet test MobileApp.Tests/MobileApp.Tests.csproj --verbosity minimal` | `Passed!  - Failed:     0, Passed:   112, Skipped:     0, Total:   112` |
| Performance | N/A | none | classification C; one theme color binding |

Android Debug build of `MobileApp/MobileApp.csproj` for `net10.0-android` also exited 0 with `Build succeeded.`

### Pass ledger

| Pass | State | Tools | Findings | Dismissals |
|---|---|---|---|---|
| 1 Bugs & control flow | done | Read, git diff | none | tap handler still selects the bound location |
| 2 Edge cases | done | Read | none blocking | empty description still renders; row background is theme-bound |
| 3 Security | done | Read, git diff | none | change is a color binding only |
| 4 Senior developer | done | build, test | none blocking | no API, migration, or dependency change |
| 5 UI / UX | done | emulator screenshot, contrast calculation | P3 light description contrast | dark-mode names are readable |

### Findings

Fixed: none in this review. The slice already sets the row background.

Dismissed:

- `MobileApp/Views/AddAssetPage.xaml:647` `BackgroundColor="{AppThemeBinding Light={StaticResource InputFill}, Dark={StaticResource InputFillDark}}"` renders readable location names. Dark-mode screenshot shows Accra, Annex, Kasoa, and Main on dark rows. Light-mode screenshot shows the same names on light rows.
- Dark name contrast of `#FFFFFF` on `#333333` is 12.63. Dark secondary `#C8C8C8` on `#333333` is 7.55. Light name `#333333` on `#F8F9FA` is 11.99. Light secondary `#666666` on `#F8F9FA` is 5.45.
- Before this background, white name text on a white frame is contrast 1.00, and `#C8C8C8` on white is 1.67.
- `MobileApp/Views/AddAssetPage.xaml.cs:77-85` still reads the tapped row `BindingContext` and executes `SelectLocationCommand`.

Open:

- P3 `MobileApp/Views/AddAssetPage.xaml:673` description text uses `TextTertiary` `#999999` on `InputFill` `#F8F9FA`, contrast 2.70. The same tertiary color on white is 2.85. Record only.
- P3 dark description `#919191` on `#333333` is contrast 4.01, below 4.5 for small text. Record only.

Out of scope:

- `MobileApp/Views/AddAssetPage.xaml:627-628` close button is `WidthRequest="32"` and `HeightRequest="32"`. That size predates this slice.
- `AGENTS.md:44` still says there are no test projects.

### Teardown

Removed `/tmp/ralph-ui-now.png`, `/tmp/ralph-ui-dark.png`, `/tmp/ralph-ui-build.log`, `/tmp/ralph-ui-sln.log`, and `/tmp/ralph-ui-test.log`. Did not remove `.cursor/ralph/done`, which existed before this run. Did not stop the already-running emulator.

### Residual notes

Commit was not created. The commit rule requires every mandatory gate to be PASS. Lint is N/A because the repository defines no lint command. The XAML change and this log update remain in the working tree.
