# TilapAI System Flowchart

```mermaid
flowchart TD
  A[Create Firebase Project] --> B[Enable Firebase Auth]
  A --> C[Create Firestore Database]
  A --> D[Configure Firebase Storage]
  A --> E[Download google-services.json and firebase_options.dart]
  E --> F[Flutter App Setup]

  F --> G[App Launch]
  G --> H[Initialize Firebase in main.dart]
  H --> I{Auth State?}

  I -->|Not Signed In| J[Login Screen]
  I -->|Signed In| K[Home Dashboard]

  J --> J1[Email and Password Login]
  J --> J2[Google Sign-In]
  J --> J3[Go to Sign Up]
  J --> J4[Forgot Password]

  J3 --> L[Sign Up Screen]
  L --> L1[Create User in Firebase Auth]
  L1 --> K

  J4 --> M[Forgot Password Screen]
  M --> M1[Send Reset Email via Firebase Auth]
  M1 --> J

  J1 --> K
  J2 --> K

  K --> N[Scan Feature]
  K --> O[Analytics Feature]
  K --> P[Profile Feature]
  K --> Q[Pond Management]
  K --> R[Pending Sync and Offline Queue]
  K --> S[Hidden Diagnostics Toggle via Long Press Logo]

  N --> N1{Capture Type}
  N1 -->|Photo Camera| N2[Open Scan Preview]
  N1 -->|Gallery Image| N2
  N1 -->|Video| N3[Open Video Preview]

  N2 --> N4[Run TFLite Inference via tilapia_detector]
  N4 --> N5[Show Stage, Size, Feed, Confidence]
  N5 --> N6{Save Result?}
  N6 -->|Online| N7[Write Scan to Firestore under Pond]
  N6 -->|Offline| N8[Queue via PendingScanQueue]
  N8 --> R

  N3 --> N9[Extract Frames]
  N9 --> N10[Analyze Multiple Frames]
  N10 --> N11[Aggregate Result and Recommendations]
  N11 --> N6

  R --> R1[Process Pending Queue when Network Returns]
  R1 --> N7

  O --> O1[Read Scan and Pond Data from Firestore]
  O1 --> O2[Compute Metrics and Trends]
  O2 --> O3[Save Feed Cost History]

  P --> P1[View Account Profile]
  P1 --> P2[Open Account Settings]
  P2 --> P3[Update Farm Profile to Firestore]
  P --> P4[Logout]
  P4 --> J

  Q --> Q1[Create and Edit Pond]
  Q1 --> Q2[Open Pond Details]
  Q2 --> Q3[View Scans and Harvest Records]

  N7 --> T[Firestore Collections Updated]
  O3 --> T
  P3 --> T
  Q3 --> T

  T --> U[Dashboard and Analytics Refresh]
  U --> K
```

## Notes

- This flowchart reflects the current app architecture: Flutter frontend, Firebase backend, and TensorFlow Lite on-device inference.
- The hidden diagnostics section is debug-oriented and unlocked through long press on the dashboard logo.
- Offline saves are queued and synced later through the pending queue service.
