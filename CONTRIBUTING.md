# Contributing to Teachy

Thanks for helping. Teachy is a small open-source project, so clear bug reports and focused pull requests go a long way.

## Ways to help

- **Bugs**: open an issue with your macOS version, Teachy version (Settings → General) and steps to reproduce.
- **Skills**: teach Teachy an app or site with a Markdown skill. See [`academy/skillmarket/README.md`](academy/skillmarket/README.md).
- **Connectors**: MCP servers and tools the agent can use.
- **The app**: voice, pointing, drawing, agent jobs, settings. Start from the map in [AGENTS.md](AGENTS.md).
- **Docs**: the README, the website and setup help.

## Development setup

1. Clone the repo and run `open leanring-buddy.xcodeproj`.
2. Pick the **leanring-buddy** scheme, set your signing team, and press ⌘R.
3. Read [AGENTS.md](AGENTS.md) (`CLAUDE.md` points to the same file) for how the app fits together.

For the Windows preview app, see [`windows/README.md`](windows/README.md): `cd windows`, then `dotnet build Teachy.sln`.

Build from Xcode day to day. A terminal `xcodebuild` resets the macOS permissions, so the app asks for them again. If you do use it, set `SKIP_DEV_INSTALL=1` so it doesn't replace `~/Applications/Teachy.app`.

## Testing

The Swift tests are plain scripts under [`scripts/tests/`](scripts/tests) and don't need an Xcode test target. Run the ones for the area you touched, for example:

```bash
./scripts/tests/run_publik_session_tests.sh
./scripts/tests/run_agent_tests.sh
```

Then check the change in the real app: hold control + option, ask a question, and make sure the answer, pointing and anything you changed still work.

CI builds the app on every pull request to `main`, and runs the worker harness when `worker/` changes.

## Pull requests

- Branch names: `fix/…`, `feature/…` or `docs/…`.
- Keep each pull request to one change, and say in the description why it's needed and how you tested it.
- Commit messages in the imperative ("Let an OpenRouter key run chat"), explaining why as well as what.
- Never commit keys or tokens. Keys live in the Keychain or your local environment.
- Update AGENTS.md when you add an important file or change how something works.

## Code style

- Clear names over short clever ones.
- `@MainActor` for UI and app state.
- Buttons show a pointer cursor on hover.
- Leave known, harmless Swift 6 and deprecated `onChange` warnings alone.

## License

By contributing, you agree your contributions are licensed under the [MIT License](LICENSE).
