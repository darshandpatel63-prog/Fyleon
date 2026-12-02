# app

The Flutter app (test shell). **Interface preview only: no real connection exists yet.**

* `lib/splash.dart`: animated start screen (pulse rings, seven device chips orbiting the logo, name, tagline, "Powered by D.D. Tech Labs"; shorter with "reduce motion").
* `lib/keycap.dart`: the raised 3D button that sinks when pressed.
* `lib/home.dart`: language switch (English, Gujarati, Hindi), demo device cards, buttons.
* `lib/strings.dart`: reads the language files (copied from `shared/l10n` at build time).
* The UI uses only Flutter's base widgets library, so it does not depend on the Material/Cupertino packages that Flutter is splitting out.
* The platform folders (`android`, `ios`, `windows`, `linux`, `macos`) are **not written by hand**: the first build for a system creates them with `flutter create`, applies the icons (`tools/build/apply_branding.py`) and commits them.

Status: **Built, untested** (the first `build` run will show whether it compiles).
