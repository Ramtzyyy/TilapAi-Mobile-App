# TilapAI Manager Manuscript: Complete Feature and Screen Documentation

## 1. System Overview
TilapAI Manager is a mobile aquaculture support application that combines on-device artificial intelligence, farm record management, and cloud-backed storage to assist tilapia growers in day-to-day decisions. The system is designed around three main goals:

1. Estimate fish growth stage from image or short video input.
2. Translate AI output into practical feeding guidance.
3. Organize farm, pond, and historical records in a single application.

The application is implemented in Flutter and connected to Firebase services. Authentication controls user access, Firestore stores farm and pond data, and the TensorFlow Lite model performs fish-stage classification directly on the device.

## 2. Technical Architecture and Data Services

### 2.1 Frontend and Navigation
The application uses a route-based navigation model in Flutter. The root entry point initializes Firebase, sets global error handlers, and declares named routes for all main screens.

### 2.2 Authentication Layer
Firebase Authentication is used for:

1. Email and password sign-in.
2. Account registration.
3. Password reset workflow.
4. Session-aware routing through an authentication wrapper.

### 2.3 Database Layer
Cloud Firestore is used to store:

1. User profile and farm metadata.
2. Pond records.
3. Pond scan histories.
4. Feed-cost history entries.
5. Pond harvest records.

### 2.4 AI Inference Layer
The Tilapia detector service loads a TensorFlow Lite model and classifies fish stage into five categories:

1. Fry
2. Booster
3. Starter
4. Grower
5. Finisher

It returns stage, confidence, representative size, stage size range, weight range, and feed recommendations. For videos, the service analyzes multiple frames and uses vote-based aggregation.

### 2.5 Reliability and Offline Behavior
The system uses resilient read/write operations with retry logic. When network-dependent save operations fail, scan jobs are written to a local queue and synchronized once connectivity becomes available.

## 3. Startup and Session Flow

### 3.1 Application Startup
At launch, the app performs:

1. Flutter binding initialization.
2. Firebase initialization.
3. Error handling setup for uncaught UI errors.
4. Material app bootstrapping and route registration.

### 3.2 Wrapper-Based Session Check
The wrapper screen listens to authentication state changes.

1. If authentication state is loading, a branded loading view is shown.
2. If a user is authenticated, navigation proceeds to Home.
3. If no user session exists, navigation proceeds to Login.

This guarantees that protected screens are not shown before session validation.

## 4. Screen-by-Screen Functional Manuscript

### 4.1 Wrapper Screen
Purpose: Session gateway for authenticated vs unauthenticated users.

Key features:

1. Real-time `authStateChanges()` listener.
2. Loading placeholder while Firebase resolves user state.
3. Automatic redirect to Home or Login.

### 4.2 Login Screen
Purpose: Secure user sign-in.

Key features:

1. Email/password login through Firebase Authentication.
2. Google sign-in support.
3. Navigation to Sign Up and Forgot Password.
4. User feedback for authentication success/failure.

Output behavior:

1. Successful login transitions user to app flow.
2. Failed login prompts actionable error messages.

### 4.3 Sign Up Screen
Purpose: New account registration.

Key features:

1. Email/password account creation.
2. Display name assignment to user profile.
3. Validation of user inputs before account creation.
4. Immediate access to the app after successful registration.

### 4.4 Forgot Password Screen
Purpose: Account recovery.

Key features:

1. Email capture for password reset request.
2. Firebase reset-email dispatch.
3. Clear status messaging for request success or failure.

### 4.5 Home Screen (Dashboard)
Purpose: Operational command center of the application.

Key features:

1. Branded dashboard header and personalized greeting.
2. Quick entry to scan workflow.
3. High-level status cards for growth and management views.
4. Feed-stage-per-pond summary modal with latest scan snapshots.
5. Offline and pending-sync indicators.
6. Manual sync trigger for queued scan jobs.
7. Background migration/backfill for legacy pond records without `latestScan` summaries.

Diagnostics controls:

1. Diagnostics UI is hidden by default for normal users.
2. In debug mode, a long-press gesture can unlock diagnostics controls.
3. Performance snapshots display extraction time, inference time, total latency, and queue status.

### 4.6 Scan Screen
Purpose: Entry point for capture and analysis.

Key features:

1. Three acquisition options: take photo, choose from gallery, record video.
2. Capture-mode presets: Auto, High Quality, Performance.
3. Device-aware auto capture settings to balance quality and responsiveness.
4. Navigation to image or video preview-analysis screens.

### 4.7 Scan Preview Screen (Image Analysis)
Purpose: AI analysis and save flow for still images.

Key features:

1. Automatic image preparation for preview efficiency.
2. Model initialization and immediate inference after screen load.
3. Classification outcomes:
   - Uncertain classification (quality warning and retry)
   - Valid stage result (detailed feed guidance)
4. Pond selection before save.
5. Storage of scan result under selected pond in Firestore.
6. Update of pond-level `latestScan` summary for dashboard display.
7. Offline queue fallback when network errors occur.

Result payload includes:

1. Representative stage size.
2. Stage size range.
3. Approximate weight range.
4. Confidence.
5. Stage and stage number.
6. Feed type, amount, and frequency.
7. Next stage and estimated days to transition.
8. Saved local image path for recall.

### 4.8 Video Preview Screen (Video Analysis)
Purpose: Multi-frame AI analysis workflow for short videos.

Key features:

1. Video initialization and playback preview.
2. Automatic frame extraction at selected intervals.
3. Adaptive frame budget for lower-end devices.
4. Model inference across multiple frames.
5. Aggregated classification via vote count and confidence tie-breaking.
6. Best-frame selection for stored visual reference.
7. Save flow to pond scans and `latestScan` summary.
8. Offline queueing if write operations fail due to network conditions.

Additional metadata:

1. Number of frames analyzed.
2. Total frames extracted.
3. Vote summary across model classes.

### 4.9 Analytics Screen
Purpose: Feed-cost computation and cost history tracking.

Key features:

1. User inputs by feed category (fry mash, booster, starter, grower, finisher).
2. Editable price-per-kilogram values.
3. Real-time subtotal and total cost computation.
4. Pond-specific assignment for each cost record.
5. Firestore-backed save to feed history collection.
6. Pond-filtered history view support.

Operational value:

1. Helps farmers estimate feed spending.
2. Creates a historical record for budgeting and monitoring.

### 4.10 Profile Screen
Purpose: User-facing account and farm overview.

Key features:

1. Displays user identity details and derived initials avatar.
2. Real-time farm metadata retrieval from Firestore.
3. Pond statistics summary, including total ponds and fish count.
4. Navigation to account settings.
5. Secure logout with user confirmation dialog.

### 4.11 Account Settings Screen
Purpose: Farm profile maintenance and management access.

Key features:

1. Editable farm name and location fields.
2. Form validation before persistence.
3. Save operation to user document in Firestore.
4. Embedded pond overview list.
5. Navigation to full pond management module.

### 4.12 Pond Management Screen
Purpose: CRUD operations for pond records.

Key features:

1. Load all ponds for authenticated user.
2. Add new pond using structured dialog form.
3. Input validation for pond identity and fish count.
4. Stocked-date selection.
5. Delete workflow with confirmation.
6. Open pond detail page for advanced tracking.

### 4.13 Pond Detail Screen
Purpose: Detailed lifecycle monitoring per pond.

Key features:

1. Display pond profile and current fish count.
2. Update fish population values.
3. Edit stocked/harvest-relevant dates.
4. Record harvest events with:
   - Fish harvested count
   - Average weight
   - Total weight
   - Harvest date
   - Notes
5. Historical list of harvest records for review.

## 5. Cross-Cutting Functional Capabilities

### 5.1 AI Stage-to-Feeding Translation
The detector maps stage predictions to stage-specific feeding plans and reference growth ranges. Size and weight are reported as stage-derived references, not direct pixel measurements. Each result includes feed type, feeding percentage, feeding frequency, and progression estimates to the next stage.

### 5.2 Confidence and Decision Policy
The current production policy applies a single uncertainty gate:

1. If confidence is below 60%, the output is labeled as uncertain classification.
2. If confidence is 60% or higher, the top predicted stage is accepted.

Important note: confidence is a model score and not a calibrated probability. Threshold choice must therefore be validated empirically on local farm data.

### 5.3 Robust Network Handling
Network-aware helpers identify transient connectivity failures and apply retry behavior. User-facing messages distinguish network issues from permission-related failures.

### 5.4 Offline Queue and Deferred Sync
When saving scan results fails due to network instability:

1. A structured job is serialized locally.
2. Job details preserve both historical scan entry and `latestScan` summary payload.
3. The queue is processed later via automatic or user-triggered sync.

This reduces data loss risk in low-connectivity aquaculture environments.

### 5.5 Performance Diagnostics (Debug-Oriented)
The app includes optional diagnostic instrumentation that records:

1. Source type (image or video).
2. Frame extraction duration.
3. Inference duration.
4. End-to-end processing latency.

Controls are intentionally hidden from production users unless debug-unlocked.

## 6. Confidence-Threshold Validation Protocol
This protocol defines how to replace heuristic threshold selection with evidence-based calibration.

### 6.1 Objective
Select a confidence threshold that balances:

1. Safety: minimize wrong accepted classifications.
2. Coverage: retain enough accepted predictions for operational use.
3. Practicality: avoid excessive re-capture burden.

### 6.2 Validation Dataset Design
Build a labeled validation set from your target deployment context.

1. Include all five classes with balanced or explicitly weighted sampling.
2. Capture real-world variability: lighting, turbidity, camera angles, distances, and fish density.
3. Include at least 200 to 500 samples per class when feasible for stable threshold curves.
4. Keep this set separate from training and augmentation sources.

### 6.3 Evaluation Procedure
For each sample:

1. Run inference once using the app-equivalent preprocessing pipeline.
2. Record ground-truth class, predicted class, and top confidence.
3. Sweep threshold values (example: 40%, 45%, ..., 95%).
4. At each threshold $t$, accept predictions where confidence $>= t$ and mark others as uncertain.

### 6.4 Metrics to Compute at Each Threshold
Let:

1. Accepted = samples with confidence $>= t$.
2. CorrectAccepted = accepted samples where predicted class equals ground truth.
3. IncorrectAccepted = accepted samples where predicted class is wrong.
4. Total = all validation samples.

Compute:

1. Accepted Accuracy = $CorrectAccepted / Accepted$.
2. Coverage = $Accepted / Total$.
3. False Acceptance Rate (FAR) = $IncorrectAccepted / Total$.
4. Uncertainty Rate = $1 - Coverage$.

### 6.5 Threshold Selection Rule (Recommended)
Select the smallest threshold that simultaneously satisfies your target constraints, for example:

1. Accepted Accuracy $>= 0.90$.
2. FAR $<= 0.05$.
3. Coverage $>= 0.60$.

If no threshold satisfies all constraints, prioritize safety first (Accepted Accuracy, FAR), then optimize coverage.

### 6.6 Reporting Template (Fill With Experimental Results)
| Threshold (%) | Accepted Accuracy | Coverage | FAR | Uncertainty Rate | Decision |
|---|---|---|---|---|---|
| 40 |  |  |  |  |  |
| 45 |  |  |  |  |  |
| 50 |  |  |  |  |  |
| 55 |  |  |  |  |  |
| 60 |  |  |  |  |  |
| 65 |  |  |  |  |  |
| 70 |  |  |  |  |  |
| 75 |  |  |  |  |  |
| 80 |  |  |  |  |  |
| 85 |  |  |  |  |  |
| 90 |  |  |  |  |  |
| 95 |  |  |  |  |  |

### 6.7 Practical Deployment Notes

1. Recalibrate threshold whenever model weights or preprocessing change.
2. Recalibrate after major seasonal/environmental changes in pond conditions.
3. Keep a fixed holdout set for version-to-version comparability.
4. Document selected threshold and rationale in release notes and thesis methodology.

## 7. End-to-End User Journey
A typical operational cycle is:

1. User signs in.
2. User opens Scan and captures an image or video.
3. AI returns growth stage and feeding guidance.
4. User selects target pond and saves result.
5. Dashboard and pond records update with the latest scan.
6. If offline, data is queued and later synchronized.
7. User consults Analytics for feed-cost tracking and Profile/Account Settings for farm management.

## 8. Conclusion
TilapAI Manager provides a complete, screen-integrated aquaculture workflow, from authentication and pond setup to AI-driven growth assessment, feeding guidance, financial monitoring, and offline-resilient record keeping. The combined architecture of Flutter, Firebase, TensorFlow Lite, and queue-based synchronization enables practical deployment in real farm conditions where connectivity and device capacity may vary.

This manuscript section can be incorporated into Chapter III (System Design and Implementation) or Chapter IV (Results and Discussion), depending on adviser formatting requirements.
