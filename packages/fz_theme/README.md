# fz_theme

The theming system for FromZero apps. Provides `ThemeParametersFromZero` with light/dark theme support, a theme switcher, locale switcher, and Hive-backed persistence.

## Setup

Override `ThemeParametersFromZero` in your app:

```dart
import 'package:fz_theme/fz_theme.dart';

class ThemeParameters extends ThemeParametersFromZero {
  @override
  ThemeData get defaultLightTheme => myLightTheme;

  @override
  ThemeData get defaultDarkTheme => myDarkTheme;
}

// In main():
themeParametersProvider = ChangeNotifierProvider((ref) => ThemeParameters());
fromZeroThemeParametersProvider = themeParametersProvider;

// In build():
MaterialApp.router(
  themeMode: themeParameters.themeMode,
  theme: themeParameters.lightTheme,
  darkTheme: themeParameters.darkTheme,
);
```

## Key components

- `ThemeParametersFromZero` — Base theme parameters with Light/Dark support
- `ThemeSwitcher` — A combo widget for selecting theme mode
- `LocaleSwitcher` — A combo widget for selecting locale
- `LoadingApp` — Loading screen shown during Hive initialization
- `initHive` — Initializes Hive with the app's settings path

## Where Hive stores its data

`initHive(subdir)` keeps using `Hive.initFlutter(subdir)` on web and mobile, where the app documents directory is private to the app. On desktop it writes to the per-user application folder instead of Documents when Documents can be locked by a sync client (OneDrive Known Folder Move, Dropbox, Google Drive, iCloudDrive, Nextcloud and friends, or a redirected network folder), or when a previous session already died there — Hive's compaction renames `<box>.hivec` over the box file, and a client holding it open leaves the box closed for the rest of the session.

The move happens once: the data is copied, `.migrated` is written next to it, and the old folder is left untouched. If the copy fails, the app keeps using the old folder for that session and retries on the next launch. `hiveHomePath` holds the chosen directory so consumers can keep their own files (logs, for example) next to it.

- `isSyncedDocuments` — whether the Documents folder sits in a sync root; takes an `environment` map for tests
- `putSettings` — writes the `settings` box and survives a box whose file was closed, returning `false` instead of throwing

## Theming cascades properly

`ThemeParametersFromZero` uses an opinionated cascade:

```
defaultLightTheme → opaqueLightTheme → lightTheme → ThemeData
defaultDarkTheme → opaqueDarkTheme → darkTheme → ThemeData
```

Each tier overrides specific properties, so you can extend any level.


> **Requires** `FromZeroAppContentWrapper` at the app root for `fromZeroScreenProvider` and related providers. See [fz_scaffold](../fz_scaffold/#fromzeroappcontentwrapper----the-app-root) for setup.
