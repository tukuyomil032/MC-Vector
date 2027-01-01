# MC-Vector documentation

## Development

| I want to | Read |
| --- | --- |
| Run the app from source | [Setting up](development/setup.md) |
| Find where something is | [How the repository is laid out](development/structure.md) |
| Build or sign the Native app | [Building the Native app](development/native-build.md) |
| Change a glass control or the Files view | [GlassKit and FilesKit](development/glasskit-and-fileskit.md) |
| Change a text or a translation | [Strings](development/strings.md) |
| Add tests, or see what CI checks | [Tests and CI](development/tests.md) |
| Check the running app, or photograph it | [E2E and captures](development/e2e-and-captures.md) |
| Change the welcome tour, the setup guide or What's New | [Welcome tour, setup guide and What's New](development/tour-and-whats-new.md) |
| Publish a version | [Releasing](development/releasing.md) |

### The shared core, called from Swift

| Area | Read |
| --- | --- |
| Backups: create, restore, retention, schedule | [Backups](development/core/backups.md) |
| Java runtimes and server jar changes | [Java](development/core/java.md) |
| Plugins: search, install, update | [Plugins](development/core/plugins.md) |
| General Settings and `server.properties` | [General Settings](development/core/general-settings.md) |

Branch names, commit messages and pull requests are covered in [CONTRIBUTING.md](../CONTRIBUTING.md).

### For AI agents

Read [How the repository is laid out](development/structure.md) first, then the page for your task. Build the Native app only with `native/build.sh`, and change files under `Generated/` and `Localizable.xcstrings` only through their generators.
