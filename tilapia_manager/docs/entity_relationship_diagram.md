# TilapAI Manager Entity-Relationship Diagram

This document provides two ERD views:
- Full system ERD (app data, AI backend, and offline queue)
- Simplified business ERD (for presentation/manuscript)

## 1) Full System ERD

```mermaid
erDiagram
    AUTH_USER ||--|| USER_PROFILE : has
    USER_PROFILE ||--o{ POND : owns
    POND ||--o{ SCAN : records
    POND ||--o{ HARVEST : has
    POND ||--o{ FEED_HISTORY : logs
    AUTH_USER ||--o{ FEED_HISTORY : creates

    AUTH_USER ||--o{ AI_RATE_LIMIT : throttled_by
    AUTH_USER ||--o{ AI_INSIGHTS_CACHE : receives_cached
    CONFIG_GROQ ||--o{ AI_INSIGHTS_CACHE : powers_ai

    USER_PROFILE ||--o{ PENDING_SCAN_JOB : queues_locally
    POND ||--o{ PENDING_SCAN_JOB : target_pond

    AUTH_USER {
      string uid PK
      string email
      string displayName
      datetime createdAt
    }

    USER_PROFILE {
      string uid PK
      string farmName
      string location
      datetime updatedAt
    }

    POND {
      string pondId PK
      string uid FK
      string name
      int fishCount
      datetime stockedDate
      datetime harvestDate
      datetime createdAt
      map latestScan
    }

    SCAN {
      string scanId PK
      string pondId FK
      string uid FK
      float size
      float representativeSizeCm
      string sizeRangeCm
      string weightRangeG
      string sizeMode
      float confidence
      string stage
      int stageNumber
      string feedType
      string feedAmount
      string feedFrequency
      string nextStage
      int daysToNextStage
      string imageUrl
      string pondName
      string scanType
      int framesAnalyzed
      datetime scannedAt
    }

    HARVEST {
      string harvestId PK
      string pondId FK
      string uid FK
      int fishHarvested
      float averageWeight
      float totalWeight
      datetime harvestDate
      string notes
      datetime createdAt
    }

    FEED_HISTORY {
      string feedHistoryId PK
      string uid FK
      string pondId FK
      string pondName
      datetime date
      float fryMash
      float booster
      float starter
      float grower
      float finisher
      float fryMashPrice
      float boosterPrice
      float starterPrice
      float growerPrice
      float finisherPrice
      float total
    }

    CONFIG_GROQ {
      string docId PK
      string api_key
    }

    AI_INSIGHTS_CACHE {
      string cacheId PK
      string uid FK
      string kind
      string text
      datetime createdAt
      datetime expiresAt
    }

    AI_RATE_LIMIT {
      string rateLimitId PK
      string uid FK
      string kind
      int bucket
      int count
      datetime updatedAt
      datetime expiresAt
    }

    PENDING_SCAN_JOB {
      string jobId PK
      string uid FK
      string pondId FK
      string pondName
      string scanType
      int queuedAtEpochMs
      int retryCount
      string lastError
      int lastTriedAtEpochMs
      map scanData
      map latestScanData
    }
```

## 2) Simplified Business ERD

```mermaid
erDiagram
    USER ||--o{ POND : owns
    POND ||--o{ SCAN : has
    POND ||--o{ HARVEST : has
    POND ||--o{ FEED_HISTORY : incurs

    USER {
      string uid PK
      string farmName
      string location
    }

    POND {
      string pondId PK
      string uid FK
      string name
      int fishCount
      datetime stockedDate
      datetime harvestDate
      string latestStage
      float latestConfidence
    }

    SCAN {
      string scanId PK
      string pondId FK
      datetime scannedAt
      string stage
      int stageNumber
      float confidence
      float representativeSizeCm
      string feedType
      string nextStage
      int daysToNextStage
    }

    HARVEST {
      string harvestId PK
      string pondId FK
      datetime harvestDate
      int fishHarvested
      float averageWeight
      float totalWeight
      string notes
    }

    FEED_HISTORY {
      string feedHistoryId PK
      string pondId FK
      string uid FK
      datetime date
      float total
      string pondName
    }
```

## Notes

- Firestore structure is owner-scoped under users/{uid}, with nested ponds/{pondId}, scans/{scanId}, and harvests/{harvestId}.
- feedHistory is currently a top-level collection keyed by uid and pondId fields.
- latestScan in pond is denormalized for faster dashboard reads.
- AI_INSIGHTS_CACHE and AI_RATE_LIMIT are backend support collections used by Cloud Functions.
- PENDING_SCAN_JOB is a local on-device JSON queue, not a Firestore collection.

## 3) Export-Ready Source Files

- Simplified ERD source: `docs/erd_simplified.mmd`
- Full system ERD source: `docs/erd_full_system.mmd`

If Mermaid CLI is installed (`npm i -g @mermaid-js/mermaid-cli`), run:

```powershell
mmdc -i docs/erd_simplified.mmd -o docs/erd_simplified.svg -t neutral -b transparent
mmdc -i docs/erd_simplified.mmd -o docs/erd_simplified.png -t neutral -b white -w 2400
mmdc -i docs/erd_full_system.mmd -o docs/erd_full_system.svg -t neutral -b transparent
```

These outputs are suitable for chapter/manuscript insertion.
