<img src="Resources/AppIcon.png" width="100" alt="Klipper Vista app icon">

# Klipper Vista

Monitor a Klipper 3D printer from your Mac’s desktop. A small window shows live video, print progress, estimated time remaining, and nozzle and bed temperatures. Keep it above your other windows or leave it on the desktop.

<img src="docs/panel.png" width="336" alt="Klipper Vista demo with print progress, layer number, temperature targets, finish time and emergency stop">

## Installation

You need macOS 14 or later on Apple silicon or Intel, a printer running Klipper and Moonraker, and an MJPEG camera.

1. [Download Klipper Vista 1.3 for macOS](https://github.com/gonzalezcalleja/klipper_viewer/releases/download/v1.3/Klipper-Vista-1.3-macOS.zip?download=1) or [build it from source](#build-from-source).
2. Unzip the download and drag **Klipper Vista** to **Applications**.
3. Open the app and allow local network access if prompted.

The app uses an ad hoc signature and is not notarized by Apple. If macOS blocks the first launch, verify the download source and follow [Apple’s instructions](https://support.apple.com/en-us/102445).

## Connect your printer

**Settings** opens on first launch. The app follows your macOS language preferences by default. Choose **English** or **Español** to override them.

Enter your Moonraker URL and camera path. Click **Test Connection** to check the printer status and receive a video frame, then click **Save**.

<img src="docs/settings.png" width="530" alt="Settings for language, Moonraker, camera rotation, notifications, and print status updates">

| Setting | What to enter |
| --- | --- |
| Moonraker URL | The API base URL, such as `http://printer.local`. Include the port if you connect directly to Moonraker. |
| Web interface | Your Mainsail or Fluidd URL. Leave it blank if it matches the Moonraker URL. |
| API key | Optional. Enter a key if Moonraker requires authentication. |
| MJPEG path or URL | A path such as `/webcam/?action=stream`, or the full MJPEG URL if the camera uses another server or port. |
| Rotation | 0°, 90°, 180°, or 270°. |
| Refresh interval | 1–120 seconds. This affects print status updates only. |

## Emergency stop

**STOP** opens a confirmation dialog with the printer name and server address. Cancel is the default. Confirming sends a [Moonraker emergency stop](https://moonraker.readthedocs.io/en/latest/external_api/printer/#emergency-stop) to the configured printer. Klipper enters shutdown, the current print cannot resume, and firmware must be restarted before printing again. The app does not restart the printer. The button is disabled if Klipper is already shut down.

This software control depends on the network and Moonraker. It does not disconnect power or replace a physical emergency stop. If the app cannot confirm the command, check the printer directly.

## Everyday use

- Choose **Demo mode** from the menu or **Demo** during first setup to try the controls without a printer. Live monitoring pauses during the demo. STOP only simulates a shutdown in this mode. Toggle demo mode off to return to the printer.
- Choose **Small**, **Medium**, or **Large**. **Compact mode** overlays progress and STOP on the camera. The menu bar shows progress during active and paused jobs.
- Temperatures show current and target values. Model previews and layer counts depend on the G-code metadata. An approximate layer inferred from Z height is marked with ≈ and can vary with Z hops or variable layers.

<img src="docs/compact.png" width="280" alt="Compact demo panel with progress and STOP">


- Drag the panel to move it. Double-click to open your printer’s web interface.
- Right-click the panel or click the orange printer icon in the menu bar to open **Settings**.
- Enable **Always on Top** to keep the camera visible while using other apps.
- Enable **Hide When Idle** to show the panel during active and paused prints, as well as printer faults.
- Select **Open at Login** to launch the app when you sign in.

The panel shows the estimated local finish time below the time remaining, with a day label for overnight prints. Pausing hides the finish time until printing resumes. The estimate blends slicer metadata with elapsed time and Klipper progress early in a print. From 50% onward it uses elapsed time and progress alone. It can change as the print speed varies.

## Status notifications

Klipper Vista requests permission to show local macOS notifications. Use **Settings → Print status → Status notifications** to turn them on or off. Click **Test alert** to check delivery. If access was denied, this opens macOS notification settings.

While the app is running, it checks for changes at the configured refresh interval, even when the panel is hidden. It reports starts, pauses, resumes, completions, cancellations, errors, shutdowns, and returns to idle. A Klipper shutdown takes priority over a paused print. Existing faults are reported at launch. Other initial states are silent.

Three consecutive failed status checks trigger an availability alert. When the printer responds again, the app reports the new state or a restored connection. Brief changes between checks can be missed. Alerts include the printer name and may include the first line of an error from Klipper.

**Camera photo on completion or error** is enabled by default. When a frame is available, the app attaches it to completion, error and shutdown notifications. macOS may display it on the lock screen according to your notification settings. Turn this off in Settings for text-only alerts.

## Privacy

Klipper Vista reads printer status and camera video using read-only requests during monitoring. The only printer control is the explicitly confirmed emergency stop. It stores the API key in macOS Keychain and sends it only to Moonraker. URLs are stored in local preferences. Keep credentials out of URLs and use HTTPS to encrypt the connection.

The screenshots use the built-in demo and example settings.

## Build from source

Klipper Vista is written in Swift using SwiftUI and AppKit. With Xcode installed, run this command from the repository root.

```bash
./build.sh
```

The script creates a universal macOS app in `build/Klipper-Vista-1.3-macOS.zip` and prints its SHA-256 checksum.
