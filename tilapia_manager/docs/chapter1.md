CHAPTER I
INTRODUCTION

This chapter presents the background of the study, project context, conceptual framework, statement of objectives, significance of the study, scope and limitations, and technical background of the proposed system.

1.1 Background of the Study

Aquaculture is one of the fastest-growing food production sectors worldwide, and tilapia farming remains a major contributor to affordable protein supply (Author, Year). In many local pond operations, fish growth monitoring and feed-stage decisions are still performed through manual observation, which can be time-consuming and inconsistent (Author, Year). This condition creates a need for a practical, technology-assisted monitoring system that can support timely and data-driven farm decisions.

To address this need, the researchers developed TilapAI, a mobile-based system that applies computer vision and machine learning for image-based growth-stage assessment. The system supports real-time or near real-time decision support through on-device inference and dashboard reporting.

1.2 Project Context

TilapAI is designed as a Flutter-based Android application integrated with Firebase services and TensorFlow Lite inference. Users can capture or select fish images, process them through an embedded model, and review results in a dashboard interface. The architecture supports user authentication, result storage, and monitoring workflows aligned with small to medium aquaculture operations.

1.3 Conceptual Framework

The study uses the Input-Process-Output (IPO) framework.

Input:
1. Tilapia image data from pond operations
2. User profile and pond records
3. Trained TensorFlow Lite model and label mapping

Process:
1. Image capture or image upload
2. Image preprocessing and normalization
3. On-device model inference
4. Result interpretation and dashboard display
5. Optional cloud synchronization

Output:
1. Predicted growth stage and confidence score
2. Monitoring records for farm decision support
3. Historical scan data for tracking and review

[Insert Figure 1 here: Input-Process-Output Framework of TilapAI]
Figure 1. Conceptual Input-Process-Output framework for TilapAI.

1.4 Statement of Objectives

General Objective

To design and develop TilapAI, a mobile monitoring and analysis system that uses machine learning to support tilapia growth-stage assessment and aquaculture decision-making.

Specific Objectives

1. To develop an Android-based application that captures or uploads tilapia images for analysis.
2. To implement an image preprocessing workflow suitable for real pond conditions.
3. To train and optimize a lightweight classification model for growth-stage recognition.
4. To deploy the model using TensorFlow Lite for on-device inference.
5. To provide a dashboard-based interface for practical farm monitoring.
6. To evaluate system quality using ISO/IEC 25010 criteria.

1.5 Significance of the Study

Farmers:
The system provides faster and more consistent monitoring support for feed-stage planning and fish growth management.

Researchers:
The study contributes a practical implementation of mobile AI for aquaculture monitoring.

Students and Educators:
The project demonstrates real-world integration of machine learning, mobile development, and domain-specific decision support.

Aquaculture Managers:
TilapAI supports data-driven operations through centralized records and actionable outputs.

1.6 Scope and Limitations

Scope:
This study covers the design, development, and evaluation of TilapAI as a mobile application using Flutter, Firebase, and TensorFlow Lite. It includes image-based inference, result presentation, and dashboard-oriented monitoring.

Limitations:
1. Prediction quality depends on image clarity, lighting, and fish visibility.
2. Extreme turbidity, occlusion, and blur may reduce reliability.
3. Device capability affects inference speed and responsiveness.
4. The system provides decision support and does not replace expert farm judgment.

1.7 Technical Background

The implementation is grounded on the following technologies:
1. Flutter and Dart for mobile app development.
2. TensorFlow and TensorFlow Lite for model training and on-device inference.
3. Firebase Authentication for secure access control.
4. Cloud Firestore and Firebase Storage for data and media management.
5. Visual Studio Code for development and maintenance.

Citation note:
Replace all citation placeholders such as (Author, Year) with your approved sources in your required format.
