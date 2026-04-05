# Technologies Used

This document summarizes the main technologies and libraries used by this project.

## Core
- **Flutter**: UI toolkit for building natively compiled applications for mobile, web, and desktop from a single codebase.
- **Dart**: Programming language used by Flutter (see `environment.sdk` in `pubspec.yaml`).

## Platforms
- **Android**: Built with Gradle (android/). Android Studio recommended for native debugging.
- **iOS**: Built with Xcode (ios/). Requires macOS and Xcode for signing and building.
- **Web**: Project contains web support (web/).
- **Desktop**: macOS, Linux, and Windows targets are present (macos/, linux/, windows/), using platform-specific build tools (Xcode on macOS, CMake on Linux/Windows).

## Key Flutter packages (from `pubspec.yaml`)
- **camera** (^0.10.5+5): Camera capture and preview.
- **google_ml_kit** (^0.16.3): On-device ML features (e.g., barcode scanning, face detection, text recognition) via ML Kit.
- **path_provider** (^2.1.2): Find commonly used locations on the filesystem.
- **gallery_saver** (^2.3.2): Save images/videos to the device gallery.
- **cupertino_icons** (^1.0.8): iOS-style icons.

## Build & Tooling
- **Gradle**: Android build system (android/).
- **CMake**: Native desktop builds (linux/, windows/ runner CMakeLists.txt).
- **Xcode**: iOS and macOS builds.
- **flutter CLI**: `flutter run`, `flutter build`, and `flutter pub` commands to run and manage the app.

## Notes / Recommendations
- Use the Flutter stable channel matching the project's Dart SDK constraint (`sdk: ^3.11.4`) for best compatibility.
- For platform-specific debugging, use Android Studio (Android), Xcode (iOS/macOS), or a suitable IDE for desktop targets.

If you'd like, I can expand this file to include exact setup steps, required SDK versions, or how to enable specific ML Kit features used by the app.
