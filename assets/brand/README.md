# Agent uasge Hourglass

The hourglass silhouette appears in the app icon, menu bar, dashboard sidebar and persistent reminder. A mint tile identifies the app. The menu bar uses green, yellow and red to show the quota forecast, with a neutral mark for an unknown forecast.

The native drawing in `Sources/ResetApp/QuotaBrand.swift` supplies the icon at all sizes. `tools/render-brand.swift` exports the 1024-pixel master, and `scripts/build-icon.sh` builds the macOS ICNS file. The editable outline is in [hourglass-mark.svg](hourglass-mark.svg). The dashboard quota clock still shows measured usage.
