# Repforge

A personal Android training tracker for strength, hypertrophy and calisthenics:
form cues, a training journal, a rest timer that survives the app being closed, and
progression suggestions. Built with Flutter as a learning project.

> Working title. See [DESIGN.md](DESIGN.md) for every product and architecture decision
> and the milestone plan.

## Status

**M0 — project skeleton.** Theme, tab shell, CI. Feature work starts in M1.

## Development

Requirements: Flutter (stable), JDK 17, Android SDK command-line tools, and Visual Studio 2022
with the *Desktop development with C++* workload for the Windows target.

```sh
flutter pub get
flutter run -d windows        # day-to-day development, phone-width window
flutter run                   # on the phone (wireless debugging)
flutter analyze
flutter test
```

### Phone over wireless debugging (Android 11+)

1. On the phone: *Developer options → Wireless debugging → Pair device with pairing code*.
2. `adb pair <ip>:<pairing-port>` and enter the code (once).
3. `adb connect <ip>:<port>` (the port shown on the Wireless debugging screen; it changes after reboot).

PC and phone must be on the same network.

## Licence

[MIT](LICENSE)

## Credits

- Exercise data and photos: [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (Unlicense).
- Number font: [Oswald](https://github.com/googlefonts/OswaldFont), SIL Open Font License 1.1 (`assets/fonts/OFL-Oswald.txt`).
# fitness-app
