<img src="Resources/AppIcon.png" width="100" alt="Klipper Vista app icon">

# Klipper Vista

Monitor a Klipper 3D printer from your Mac’s desktop. A small window shows live video, print progress, estimated time remaining, and nozzle and bed temperatures. Keep it above your other windows or leave it on the desktop.

<img src="docs/panel.png" width="336" alt="Klipper Vista showing a live print at 26% with the nozzle at 240 °C and the bed at 100 °C">

## Installation

You need macOS 14 or later on Apple silicon or Intel, a printer running Klipper and Moonraker, and an MJPEG camera.

1. [Download Klipper Vista 1.2 for macOS](https://github.com/gonzalezcalleja/klipper_viewer/releases/download/v1.2/Klipper-Vista-1.2-macOS.zip?download=1).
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

## Everyday use

- Drag the panel to move it. Double-click to open your printer’s web interface.
- Right-click the panel or click the orange printer icon in the menu bar to open **Settings**.
- Enable **Always on Top** to keep the camera visible while using other apps.
- Enable **Hide When Idle** to show the panel during active and paused prints, as well as printer faults.
- Select **Open at Login** to launch the app when you sign in.

The time estimate uses elapsed print time and the progress reported by Klipper. It can change as the print speed varies.

## Status notifications

Klipper Vista 1.2 requests permission to show local macOS notifications. Use **Settings → Print status → Status notifications** to turn them on or off. Click **Test alert** to check delivery. If access was denied, this opens macOS notification settings.

While the app is running, it checks for changes at the configured refresh interval, even when the panel is hidden. It reports starts, pauses, resumes, completions, cancellations, errors, shutdowns, and returns to idle. A Klipper shutdown takes priority over a paused print. Existing faults are reported at launch. Other initial states are silent.

Three consecutive failed status checks trigger an availability alert. When the printer responds again, the app reports the new state or a restored connection. Brief changes between checks can be missed. Alerts include the printer name and may include the first line of an error from Klipper.

## Privacy

Klipper Vista reads printer status and camera video without sending print commands. It stores the API key in macOS Keychain and sends it only to Moonraker. URLs are stored in local preferences. Keep credentials out of URLs and use HTTPS to encrypt the connection.

The screenshots show a real print with sample names and addresses.

## Build from source

Klipper Vista is written in Swift using SwiftUI and AppKit. With Xcode installed, run this command from the repository root.

```bash
./build.sh
```

The script creates a universal macOS app in `build/Klipper-Vista-1.2-macOS.zip` and prints its SHA-256 checksum.
