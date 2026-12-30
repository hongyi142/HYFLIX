# CLAUDE.md

HYFLIX V2 is a from-scratch rewrite. The `V2` branch starts empty on purpose.

- V1 lives on `main`. Use it as reference only (`git show main:lib/...`); do not copy its workarounds.

### Rules
- Do not overthink, just do it

### Version numbers
`pubspec.yaml` holds `MAJOR.MINOR.PATCH+BUILD`, for example `2.5.0+31`. Only raise it for an app release.
- **MAJOR:** a rewrite or full redesign. Only when the user asks.
- **MINOR:** anything new a person can see or do. PATCH goes back to 0: `2.4.2` → `2.5.0`.
- **PATCH:** fixes and polish only: `2.5.0` → `2.5.1`.
- **BUILD:** up by 1 every release, never reset. Android refuses an update without it.
- The tag is `v2.5.0`, the title is `HYFLIX 2.5.0`. Always write all three numbers.

### Commits
- Subject: `feat:`, `fix:` or `chore:`, then what changed for the person using it.
- Body: one bullet per change, saying what was wrong or missing and what happens now. A bare `chore: version X` is only for a commit that changes nothing else.

### Release notes
Before writing, read every commit since the last tag (`git log <last tag>..HEAD`) and the real diff. Cover everything a person would notice. Never list something that isn't in the build.

```markdown
Update: <one English sentence with the main changes>
更新：<the same sentence in Chinese>

## New
- **<Feature>:** what it does, where to find it, and any limit.

## Improved
- **<Area>:** how it was before, and how it is now.

## Fixed
- **<What went wrong, as the person saw it>:** what happens now, and on which devices.

## Good to know
- Anything to do after updating, and what isn't tested or doesn't work on some devices.

## Downloads
- **Android TV and projectors:** install Downloader by AFTVnews, open it and type `hyflix.netlify.app/tv`.
- **Android 7 or later:** `hyflix-android.apk`, for phones, tablets and TVs.
- **Windows 10 or later:** `hyflix-windows.zip`. Extract it, then open `hyflix.exe`.
- **macOS 10.15 or later:** `hyflix-macos.dmg`. Drag HYFLIX into Applications. If your Mac blocks it, go to System Settings, Privacy & Security, and choose Open Anyway.
```

- The app's update window reads the `Update: ` and `更新：` lines (`lib/update.dart`). Keep each on one line, starting exactly like that.
- Leave out empty sections. Write 1 to 2 plain sentences per bullet, with no code or library names.
- Too vague: "Improved playback." Good: "**Subtitles stopped after going back:** subtitles inside an MKV now carry on. Web version only."
- Save the notes as UTF-8 **without BOM**, or the window loses the English line. PowerShell 5.1's `-Encoding utf8` adds one. Check: `gh release view <tag> --json body -q .body | head -c 6` prints `Update`.
- Keep the three file names above. The app looks for them by name.
