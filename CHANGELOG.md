# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).



## [2.0.0] - 2026-12-13

### Breaking

- ghostty: write config only when the cask is listed (#71)


### Added


### Changed

- update flake inputs and pins (#68)




## [1.2.0] - 2026-11-26

### Breaking

- refresh manual pins weekly and track nixpkgs-26.05-darwin (#63)


### Added


### Changed

- replace pre-commit with prek to drop dotnet from host closure (#65)

- update flake inputs and pins (#64)

- release: resolve git-cliff from locked nixpkgs on linux runner (#66)




## [1.1.0] - 2026-11-23


### Added

- vscode: gate cursor and vs code modules on their casks (#60)


### Fixed

- editor-tooling: update flake inputs and regenerate npm lock for prettier 3.9.9 (#52)




## [1.0.20] - 2026-11-06


### Added

- skills: vendor lifecycle skills from nng-kit (#54)


### Changed

- replace retired macos-14 runners (#51)

- update flake inputs (#46)

- make agents.md the single source of agent instructions (#53)




## [1.0.19] - 2026-10-09

### Fixed

- schema: allow per-host `enable` on firefox host JSON (overlay browserEnable)


## [1.0.18] - 2026-10-09

### Changed

- flake: use `pkgs.nixfmt-tree` as `formatter` so `nix fmt` avoids nixfmt directory-recursion deprecation; CI/pre-commit check with `nix fmt -- --ci`


## [1.0.17] - 2026-09-27


### Added

- darwin: add extraDarwinModules splice point (#44)




## [1.0.16] - 2026-09-26


### Added

- host: add claudeKit schema flag (#42)


### Fixed

- git: migrate delta to programs.delta (#41)




## [1.0.15] - 2026-09-26


### Added

- themes: apply Catppuccin Mocha across shell and CLI tools (#39)




## [Unreleased]

### Added

- host: optional `claudeKit` boolean in `config/hosts/<host>.json` (defaults to `false`); flag only — overlay repos provide the kit behavior

### Changed

- git: use `programs.delta` (+ `enableGitIntegration`) instead of deprecated `programs.git.delta`


## [1.0.13] - 2026-09-25


### Added

- firefox: add adguard-browser-assistant to AMO catalog (#36)


## [1.0.12] - 2026-09-25

### Breaking

- user-config: fail closed when config/user.json is missing (#34)


### Changed

- update flake inputs (#29)


### Fixed




## [Unreleased]

### Changed

- `loadUserConfig` is now `root: { allowExample ? false }: hostName:` — overlays must call `loadUserConfig flakeRoot { }` (fail closed when `config/user.json` is missing). The starter passes `allowExample = true` for CI.
- Track `config/user.json` in git as public identity (name, email, key ids / public signing key). Remove it from `.gitignore`. Prefer `op run --env-file=.env` for tokens; do not put 1Password item ids in Nix.

### Fixed

- Missing gitignored `config/user.json` no longer silently ships placeholder `"Your Name"` git/gpg identity into overlays; missing file throws unless `allowExample = true`.

## [1.0.11] - 2026-09-24

### Fixed

- Android SDK PATH: resolve cmdline-tools via `sdk.cmdline-tools-package.path` (repo.json / eval-time) instead of `builtins.readDir` on the SDK store path, which forced IFD and broke `nix flake check --no-build` on Android-enabled hosts

## [1.0.10] - 2026-09-24

### Fixed

- Restore `nixpkgs.config.allowUnfree = true` (darwin + `pkgsForValidation`); drop fragile `allowUnfreePredicate` / Android-only gate that still failed overlay eval on unfree `vscode` and similar attrs

### Changed

- Docs (SECURITY / README): unfree remains required for 1password-cli, Android SDK, and editor/VS Code ecosystem; Git Graph stays removed / not installed

## [1.0.9] - 2026-09-24

### Fixed

- Always allow unfree `1password-cli` / `1password` via `allowUnfreePredicate` (every host / overlay SSH/`op` flows); keep Android SDK unfree when that host enables Android; refuse other unfree on non-Android hosts

### Changed

- Docs (SECURITY / README): editors free; unfree allowlist is 1password-cli (+ Android when enabled)

## [1.0.8] - 2026-09-24

### Added

- `packages.<system>.json-schemas` store export; `SCHEMA_ROOT` for `scripts/validate-host-json.sh`
- Free public Cachix cache `dotnix-starter` in `flake.yml` (SHA-pinned `cachix-action`; `continue-on-error` until cache + `CACHIX_AUTH_TOKEN` exist)

### Changed

- Nix GC retention `--delete-older-than 14d` (was `7d`)
- Thin-overlay README example: `follows` + `flakeRoot` + `overlayFlakeOutputs` (match real macos usage)
- Secrets docs: real `user.json` is local-only / gitignored; example file only in git
- Apple Silicon–only wording (no Intel backlog tone) in README / MACOS-27 / SECURITY
- Remove Git Graph (`mhutchie.git-graph`); Android-gate `allowUnfree` (non-Android hosts `false`)
- Lazy Android SDK composition inside `mkIf` so disabled hosts do not force unfree
- SECURITY: document free Cachix substituter; trim Intel firmware note

### Removed

- `mhutchie.git-graph` from `commonBase`

## [1.0.7] - 2026-09-21

### Breaking

- cursor: manage Cursor only and prune editor stack (#27)

### Added

- Pylance (`ms-python.vscode-pylance`) via Cursor CLI pin, and Code Spell Checker Australian English dictionary (`en-AU`)

### Changed

- Manage Cursor only via `home/vscode.nix` (disable VS Code HM); keep `commonBase` for Cursor HM and future VS Code reinstatement; Devin shares settings only
- Drop Flutter/Dart editor support (extensions, SDK settings, Devin/Cursor pins)
- Set `VISUAL=cursor` via `home.sessionVariables` (`mkForce` over neovim `defaultEditor`)
- Prune obsolete Cursor extensions (Atom keybindings, Lorem Ipsum, TODO Highlight, Markdown GitHub styles, Color Highlight, ZipFS, Excalidraw, Jest, GitHub Pull Requests, nix-env-selector, QuitControl, hide-gitignored, Red Hat YAML)
- Prettier is the sole formatter for its languages (including YAML); use CloudFormation `Fn::` long form (no CFN short-tag extension)
- Disable editor telemetry (`telemetry.telemetryLevel = off` and legacy keys)
- CLI-pin Pylance for Cursor alongside nix-ide and python-envs (not in HM `commonBase`, same as those pins)
- Overlay note: `commonBase` already needs `nixpkgs.config.allowUnfree` (e.g. Git Graph); reinstating VS Code HM with `pylanceVscode` needs it too
- Drop unused Firefox `resolveSlugs` helper (sideload uses `mkAddon` on resolved entries)

## [1.0.6] - 2026-09-20

### Breaking

- firefox: install add-ons via ExtensionSettings for Homebrew (#25)

### Fixed

- Install Firefox add-ons via `ExtensionSettings` policies (pinned AMO file URLs) so Homebrew Firefox actually registers them (profile XPI sideloads were ignored)

### Changed

- Install Firefox via the Homebrew `firefox` cask only; home-manager manages profile, settings, and extensions with `package = null` always (no nixpkgs Firefox)
- Remove `my.firefox.package`, `nixExtensions`, and `useDeclarativeExtensions`; default `extensionInstallMode = "policy"`
- Drop sideload-only prefs (`extensions.autoDisableScopes` / `enabledScopes`) from unconditional Firefox base settings

## [1.0.5] - 2026-09-20

### Added

- firefox: install via Homebrew cask and add Privacy Badger (#22)

### Changed

- update flake inputs (#19)
- update flake inputs (#23)

## [1.0.4] - 2026-09-20

### Added

- `docs/SECURITY.md` trust model and post-install checklist; `docs/MACOS-27.md` readiness notes
- JSON Schema for apps and fonts; host schema fields for power / Software Update overrides
- Shared `resolvePkg` helper; Android disabled fixture (`config/android/base.json`)
- Agent nixfmt gate (`AGENTS.md`, `.cursor/rules/nixfmt.mdc`, pre-commit format+check)

### Fixed

- Google Fonts OTF install path
- Host JSON validation coverage (schemas, Android fixture, safer failure modes)

### Changed

- Harden declarative defaults: disable guest login and Remote Login, require screensaver password
- Safer VS Code workspace trust and Homebrew defaults
- Pin GitHub Actions by commit SHA; document firewall / FileVault / Gatekeeper out-of-band steps

## [1.0.3] - 2026-07-23

### Added

- `platformVersions`, `systemImageTypes`, and `abiVersions` options on `my.android` — replaces the default full SDK with `composeAndroidPackages` so overlay configs can pin specific API levels, image types, and ABIs (e.g. API 35 `google_apis_playstore` `arm64-v8a` only, ~4 GB vs ~63 GB)

### Changed

- Update flake inputs (#16)
- Bump `softprops/action-gh-release` from 2 to 3 (#15)

## [1.0.2] - 2026-07-15

### Fixed

- ci: indent multiline string in release workflow YAML (#12)
- fonts: use MesloLGMDZ Nerd Font Mono and install meslo-lg (#13)

## [1.0.1] - 2026-07-14

### Fixed

- Set `nixpkgs.config.android_sdk.accept_license` to a plain boolean (not `lib.mkIf`) so nixpkgs Android builds evaluate when Android is enabled
- Fail hard in `validate-host-json` when `config/hosts.json` is missing, invalid, or lists no hosts

### Added

- Semver release workflow (`workflow_dispatch`): git-cliff changelog, PR-based merge onto `main`, tag, and GitHub Release
- `cliff.toml` and `scripts/release-changelog.sh` for local dry-runs and CI generation

### Changed

- Skip Flake check on changelog-only pushes and PRs (`paths-ignore: CHANGELOG.md`)

## [1.0.0] - 2026-07-14

### Fixed

- Add missing `config/firefox/base.json` so default AMO add-ons and privacy prefs apply
- Re-link Firefox extension XPI symlinks on every home-manager switch (`force` + activation)

### Added

- `my.android` home-manager module with JSON-driven `loadAndroidConfig`, schema validation, and `new-host` scaffolding
- `overlayFlakeOutputs` helper for thin overlay repos (switch/check/changelog apps, checks, formatter, devShell)
- `validate-host-json` flake app wrapping `scripts.validateHostJson`
- `homeModules.android` export
- CI badge in README (Flake check workflow)

### Changed

- `flake.nix` refactored to use `overlayFlakeOutputs` internally
- Silence `DIRENV_LOG_FORMAT` when direnv is enabled (fixes p10k instant-prompt noise)
- `update-flake` workflow: `WORKFLOW_PAT` fallback and clearer failure message when Actions cannot open PRs

> Versions before 1.0.0 used date-only headers (no semver tag).

## [2026-07-06]

### Added

- Firefox backup browser (`my.firefox`) with JSON config, AMO add-ons, and privacy-hardened defaults

### Fixed

- Add missing `home/firefox/addons.nix` catalog

## [2026-07-05]

### Added

- Thin-overlay flake exports (`darwinConfigurationsBuilder`, `homeModules`, `lib` loaders, `validateApps`, script helpers)

### Fixed

- Fall back to `config/user.json.example` when `config/user.json` is missing

## [2026-07-04]

### Added

- Initial nix-darwin + home-manager macOS template with editor tooling (Prettier/ESLint)
