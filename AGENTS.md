# Agent notes

## Project

MakeKits is a .NET solution for building and loading `Workshop` modules: abstractions, Webview/Executable runtimes, CLI, templates, and sample hosts.

- Solution: `MakeKits.slnx`
- Core: `src/MakeKits.Workshop.Abstractions`, `src/MakeKits.Workshop.Webview`, `src/MakeKits.Workshop.Executable`, `src/MakeKits.Cli`
- Templates: `template/`
- Samples: `sample/`
- Packaging: `build/nuget_pack.ps1`

Build: `dotnet build MakeKits.slnx`

## Coding

- Prefer explicit type declarations; avoid the `var` keyword
- Follow existing naming conventions and project formatting rules
- Keep XAML formatting aligned with `Settings.XamlStyler`

## Git commits

- Subject line must not end with a period (`.`)
- Prefer imperative mood, concise why/what in 1–2 sentences
- Do not force-push `main`/`master`; for other branches use `--force-with-lease` only when explicitly requested
