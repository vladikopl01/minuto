# Minuto

Minuto is a lightweight menu bar timer for Apple silicon Macs running macOS 26 or later.

## Local development

Open `Package.swift` in Xcode or use Apple’s command-line tools. The build script creates an ad hoc-signed app in `.build`.

```sh
sh scripts/build-app.sh
open .build/Minuto.app
```

Run the timer tests with `sh scripts/test.sh`.
