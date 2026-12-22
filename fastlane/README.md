fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

### status

```sh
[bundle exec] fastlane status
```

Read-only App Store Connect status for iOS, macOS, and tvOS

### validate

```sh
[bundle exec] fastlane validate
```

Stage all platforms and validate every screenshot and creative asset with Fastlane (offline)

### pull_metadata

```sh
[bundle exec] fastlane pull_metadata
```

Pull existing metadata from App Store Connect into build/fastlane/pulled/ (platform:all|ios|mac|tv)

### metadata_only

```sh
[bundle exec] fastlane metadata_only
```

Upload localized metadata only (platform:all|ios|mac|tv, version:X.Y.Z, edit_live:true)

### screenshots_only

```sh
[bundle exec] fastlane screenshots_only
```

Upload localized marketing screenshots only (platform:all|ios|mac|tv, version:X.Y.Z)

### creative_assets_only

```sh
[bundle exec] fastlane creative_assets_only
```

Upload iOS Product Page Header and Search results creative assets (creative_mode:dedicated|universal, version:X.Y.Z)

### push_all

```sh
[bundle exec] fastlane push_all
```

Upload localized metadata, marketing screenshots, and iOS creative assets (platform:all|ios|mac|tv, version:X.Y.Z, creative_mode:dedicated|universal, skip_creative_assets:true)

----


## iOS

### ios pull_metadata

```sh
[bundle exec] fastlane ios pull_metadata
```

Pull iOS metadata into build/fastlane/pulled/ios

### ios metadata_only

```sh
[bundle exec] fastlane ios metadata_only
```

Upload iOS localized metadata only

### ios screenshots_only

```sh
[bundle exec] fastlane ios screenshots_only
```

Upload iOS localized marketing screenshots only

### ios creative_assets_only

```sh
[bundle exec] fastlane ios creative_assets_only
```

Upload iOS Product Page Header and Search results creative assets

### ios push_all

```sh
[bundle exec] fastlane ios push_all
```

Upload iOS localized metadata, marketing screenshots, and creative assets

----


## Mac

### mac pull_metadata

```sh
[bundle exec] fastlane mac pull_metadata
```

Pull macOS metadata into build/fastlane/pulled/macos

### mac metadata_only

```sh
[bundle exec] fastlane mac metadata_only
```

Upload macOS localized metadata only

### mac screenshots_only

```sh
[bundle exec] fastlane mac screenshots_only
```

Upload macOS localized marketing screenshots only

### mac push_all

```sh
[bundle exec] fastlane mac push_all
```

Upload macOS localized metadata and marketing screenshots

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
