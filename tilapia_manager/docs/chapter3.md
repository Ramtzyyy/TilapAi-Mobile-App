CHAPTER III
DESIGN AND METHODOLOGY

This chapter presents the research design, development methodology, data workflow, system architecture, and evaluation process used in the development of TilapAI.

3.1 Research Design

The study used a developmental design focused on planning, building, testing, and evaluating a mobile decision-support system for tilapia growth-stage monitoring. The approach combines software engineering and machine learning implementation in an iterative cycle.

3.2 Population and Locale

System evaluation involved participants with relevant aquaculture knowledge, including students and practitioners. Test contexts were selected to reflect realistic tilapia monitoring conditions and user scenarios.

3.3 Software Development Methodology

The project followed CRISP-ML(Q), an iterative methodology for machine learning systems with quality assurance.

3.3.1 Business and Data Understanding
1. Defined the operational problem of manual growth-stage monitoring.
2. Established system goals, outputs, and quality expectations.
3. Identified users, data requirements, and deployment constraints.

3.3.2 Data Preparation
1. Collected and curated image samples representing practical pond conditions.
2. Organized labels and metadata for model training and validation.
3. Applied preprocessing and augmentation strategies.

3.3.3 Model Engineering
1. Implemented and trained a lightweight classification model.
2. Performed tuning based on validation metrics.
3. Selected a deployable model profile for mobile inference.

3.3.4 Evaluation
1. Assessed model performance using classification metrics.
2. Conducted error analysis for misclassified and low-confidence cases.
3. Updated preprocessing and model parameters iteratively.

3.3.5 Deployment
1. Converted trained model artifacts to TensorFlow Lite format.
2. Integrated on-device inference with the Flutter application.
3. Connected outputs to scan results and dashboard components.

3.3.6 Monitoring and Maintenance
1. Collected user observations and usage feedback.
2. Planned periodic model and application updates.
3. Maintained compatibility, performance, and reliability targets.

[Insert Figure 2 here: CRISP-ML(Q) development cycle used in TilapAI]
Figure 2. CRISP-ML(Q)-based methodology for TilapAI development.

3.4 Data Acquisition and Preparation

Image data were organized to represent practical variation in fish appearance and capture conditions. Preparation included standardized resizing, normalization, and augmentation to improve robustness of model behavior under field-like scenarios.

[Insert Figure 3 here: Dataset preparation workflow]
Figure 3. Dataset preparation and preprocessing workflow.

3.5 Machine Learning Workflow

The machine learning workflow consists of input preprocessing, inference, and output interpretation. The trained model is deployed as TensorFlow Lite for on-device execution.

[Insert Figure 4 here: On-device inference workflow]
Figure 4. TilapAI inference pipeline from capture to output display.

3.6 System Architecture

TilapAI is composed of three integrated layers:

1. Frontend Layer (Flutter/Dart)
1. Authentication, scan interface, and result views.
2. Dashboard and monitoring cards for user feedback.

2. Backend Layer (Firebase)
1. Firebase Authentication for account access.
2. Cloud Firestore for structured records and metadata.
3. Firebase Storage for image and asset storage.

3. Machine Learning Layer
1. Trained classification model.
2. TensorFlow Lite deployment for on-device inference.
3. Confidence-based output interpretation.

[Insert Figure 5 here: Overall system architecture]
Figure 5. Architectural view of TilapAI components and data flow.

3.7 System Evaluation

The system was evaluated based on ISO/IEC 25010-oriented criteria:
1. Functional suitability
2. Performance efficiency
3. Usability
4. Reliability
5. Portability

Evaluation feedback and observations were used to identify improvements for future iterations.

3.8 Chapter Summary

This chapter described the methodology and technical process used to build TilapAI, including data preparation, model development, deployment, architecture integration, and software quality evaluation.
