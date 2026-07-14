# Auto-USSD Connection Monitor & Recovery

A premium Flutter application designed to monitor device internet connectivity and perform automatic carrier recovery using USSD codes when a connection drop is detected.

## What It Does

The app continuously monitors the device's internet connectivity state. If it detects that the device has connected to a network but has no internet access (e.g., due to an expired data plan), it automatically dials a predefined USSD code (like `*804#`) in the background to trigger data recovery.

## How It Works

```mermaid
graph TD
    A[Connectivity Monitor Service] -->|Check Connection| B{Internet Available?}
    B -->|Yes| C[Update Status to Online]
    B -->|No| D[Check Cooldown & Failure Count]
    D -->|Valid| E[Invoke Local Plugin ussd_channel]
    E -->|MethodChannel| F[Native Android UssdHandler]
    F -->|Intent ACTION_CALL| G[Place USSD call from Background]
    G -->|Result| H[Write log to SharedPreferences]
    H -->|Poll every 5s| I[Update Flutter UI]
```

1. **Background Service**: A persistent Android foreground service (`flutter_foreground_task`) is spawned to prevent the operating system from terminating the process.
2. **Connectivity Checks**: The service runs a background isolate that listens for connectivity changes and performs periodic HTTP pings to verify real internet connectivity.
3. **Local Plugin Execution**: When a recovery trigger is fired, the background isolate calls the custom local plugin (`ussd_channel`) via a platform MethodChannel.
4. **Native Dialing**: On Android, the plugin uses `Intent.ACTION_CALL` and `Intent.FLAG_ACTIVITY_NEW_TASK` with the `applicationContext` to dial the USSD code even if the UI/Activity is closed.
5. **Data Sync & UI Polling**: The recovery logs are written directly to `SharedPreferences` in the background. The main Flutter UI periodically polls these preferences to update the recovery history and status screens seamlessly.

## Tech Stack Used

- **Frontend Framework**: [Flutter](https://flutter.dev) (Dart)
- **UI Design**: Material 3 Design with sleek dark modes, custom gradients, and pulse glow animations.
- **Native Implementation**: Kotlin (Android SDK) for telecom/telephony management.
- **Plugins**:
  - `flutter_foreground_task`: Handles Android foreground service lifecycle and background isolate execution.
  - `connectivity_plus`: Monitors network status changes (Wi-Fi, Mobile Data).
  - `shared_preferences`: Synchronizes settings and logs across background and UI isolates.
  - `permission_handler`: Manages phone and notification permission flows.
  - `http`: Performs Google connectivity check pings.

