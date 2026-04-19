const crypto = require("node:crypto");
const admin = require("firebase-admin");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

admin.initializeApp();
const db = admin.firestore();
const GROQ_API_KEY = { value: () => "YOUR_GROQ_API_KEY" };

const DEFAULT_MODEL = "llama-3.3-70b-versatile";
const GROQ_BASE_URL = "https://api.groq.com/openai/v1/chat/completions";
const MAX_PAYLOAD_BYTES = 6000;

const RATE_LIMITS = {
  explain: {windowMs: 60 * 1000, maxRequests: 30},
  weekly: {windowMs: 60 * 60 * 1000, maxRequests: 12},
  compare: {windowMs: 60 * 60 * 1000, maxRequests: 30},
  dashboard: {windowMs: 30 * 60 * 1000, maxRequests: 40},
};

function ensureAuth(request) {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }
  return request.auth.uid;
}

function hashPayload(kind, uid, payload) {
  return crypto
      .createHash("sha256")
      .update(JSON.stringify({kind, uid, payload}))
      .digest("hex");
}

function toMillis(hours) {
  return hours * 60 * 60 * 1000;
}

function assertObject(value, fieldName = "payload") {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", `${fieldName} must be an object.`);
  }
}

function assertString(value, fieldName, maxLen) {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${fieldName} must be a string.`);
  }
  const trimmed = value.trim();
  if (!trimmed) {
    throw new HttpsError("invalid-argument", `${fieldName} is required.`);
  }
  if (trimmed.length > maxLen) {
    throw new HttpsError("invalid-argument", `${fieldName} is too long.`);
  }
  return trimmed;
}

function assertFiniteNumber(value, fieldName, min, max) {
  const num = Number(value);
  if (!Number.isFinite(num)) {
    throw new HttpsError("invalid-argument", `${fieldName} must be a number.`);
  }
  if (num < min || num > max) {
    throw new HttpsError("invalid-argument", `${fieldName} must be between ${min} and ${max}.`);
  }
  return num;
}

function assertSmallPayload(data) {
  const bytes = Buffer.byteLength(JSON.stringify(data || {}), "utf8");
  if (bytes > MAX_PAYLOAD_BYTES) {
    throw new HttpsError("invalid-argument", "Payload too large. Send summarized metrics only.");
  }
}

async function enforceRateLimit(uid, kind, limitConfig) {
  const bucket = Math.floor(Date.now() / limitConfig.windowMs);
  const docId = `${kind}_${uid}_${bucket}`;
  const ref = db.collection("ai_rate_limits").doc(docId);

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const currentCount = snap.exists ? (snap.data().count || 0) : 0;
    if (currentCount >= limitConfig.maxRequests) {
      throw new HttpsError("resource-exhausted", "Rate limit exceeded. Please try again later.");
    }

    tx.set(ref, {
      uid,
      kind,
      bucket,
      count: currentCount + 1,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      expiresAt: admin.firestore.Timestamp.fromMillis(
          Date.now() + (limitConfig.windowMs * 2),
      ),
    }, {merge: true});
  });
}

function sanitizePondSummary(pond, fieldName) {
  assertObject(pond, fieldName);
  return {
    name: assertString(pond.name || "", `${fieldName}.name`, 60),
    fishCount: assertFiniteNumber(pond.fishCount || 0, `${fieldName}.fishCount`, 0, 1000000),
    latestStage: assertString(pond.latestStage || "", `${fieldName}.latestStage`, 40),
    daysSinceLastScan: assertFiniteNumber(
        pond.daysSinceLastScan || 0,
        `${fieldName}.daysSinceLastScan`,
        0,
        3650,
    ),
    averageConfidence: assertFiniteNumber(
        pond.averageConfidence || 0,
        `${fieldName}.averageConfidence`,
        0,
        100,
    ),
    weeklyFeedCost: assertFiniteNumber(
        pond.weeklyFeedCost || 0,
        `${fieldName}.weeklyFeedCost`,
        0,
        100000000,
    ),
  };
}

async function getCached(kind, uid, payload) {
  const id = hashPayload(kind, uid, payload);
  const ref = db.collection("ai_insights_cache").doc(id);
  const snap = await ref.get();
  if (!snap.exists) {
    return null;
  }

  const data = snap.data();
  const expiresAtMs = data && data.expiresAt && data.expiresAt.toMillis ? data.expiresAt.toMillis() : null;
  if (!expiresAtMs || Date.now() > expiresAtMs) {
    return null;
  }

  return {
    id,
    text: data.text,
  };
}

async function setCached(kind, uid, payload, text, ttlMs) {
  const id = hashPayload(kind, uid, payload);
  const now = admin.firestore.Timestamp.now();
  await db.collection("ai_insights_cache").doc(id).set({
    kind,
    uid,
    text,
    createdAt: now,
    expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + ttlMs),
  });
}

async function runGroq({apiKey, systemPrompt, userPayload}) {
  const response = await fetch(GROQ_BASE_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "Authorization": `Bearer ${apiKey}`,
    },
    body: JSON.stringify({
      model: DEFAULT_MODEL,
      messages: [
        {
          role: "system",
          content: systemPrompt,
        },
        {
          role: "user",
          content: JSON.stringify(userPayload, null, 2),
        },
      ],
      max_tokens: 700,
      temperature: 0.4,
    }),
  });

  if (!response.ok) {
    const body = await response.text();
    throw new HttpsError(
        "internal",
        `Groq request failed (${response.status}). ${body.slice(0, 240)}`,
    );
  }

  const data = await response.json();
  const text =
    data && data.choices && data.choices[0] && data.choices[0].message &&
    typeof data.choices[0].message.content === "string"
      ? data.choices[0].message.content.trim()
      : "";
  if (!text) {
    throw new HttpsError("internal", "No model response.");
  }
  return text;
}

function strictAquacultureSystemPrompt(extra) {
  return [
    "You are an aquaculture assistant for tilapia farms.",
    "Only use the data provided by the user.",
    "Do not invent missing facts.",
    "If required data is missing, say: insufficient data.",
    "Do not make disease diagnosis or medical claims.",
    "Keep advice practical, short, and actionable.",
    extra,
  ].join(" ");
}

exports.explainScanAssistant = onCall(
    async (request) => {
      const uid = ensureAuth(request);
      await enforceRateLimit(uid, "explain", RATE_LIMITS.explain);
      assertObject(request.data, "payload");
      assertSmallPayload(request.data);

      const data = {
        stage: assertString(request.data.stage || "", "stage", 40),
        confidence: assertFiniteNumber(request.data.confidence, "confidence", 0, 100),
        feedingAdvice: assertString(request.data.feedingAdvice || "", "feedingAdvice", 240),
        nextStep: assertString(request.data.nextStep || "", "nextStep", 200),
        ...(request.data.pondName ? {pondName: assertString(request.data.pondName, "pondName", 60)} : {}),
      };

      const text = await runGroq({
        apiKey: GROQ_API_KEY.value(),
        systemPrompt: strictAquacultureSystemPrompt(
            "Explain scan result in 4 bullets: stage, confidence meaning, feeding advice, next step.",
        ),
        userPayload: data,
      });

      return {text, cached: false};
    },
);

exports.weeklyFarmSummaryAssistant = onCall(
    async (request) => {
      const uid = ensureAuth(request);
      await enforceRateLimit(uid, "weekly", RATE_LIMITS.weekly);
      assertObject(request.data, "payload");
      assertSmallPayload(request.data);

      const raw = request.data;
      const data = {
        pondCount: assertFiniteNumber(raw.pondCount || 0, "pondCount", 0, 10000),
        totalFishCount: assertFiniteNumber(raw.totalFishCount || 0, "totalFishCount", 0, 100000000),
        recentScans: Array.isArray(raw.recentScans) ? raw.recentScans.slice(0, 20) : [],
        pendingSync: assertFiniteNumber(raw.pendingSync || 0, "pendingSync", 0, 10000),
        highestFeedCosts: Array.isArray(raw.highestFeedCosts) ? raw.highestFeedCosts.slice(0, 10) : [],
        pondsNotRecentlyScanned: Array.isArray(raw.pondsNotRecentlyScanned) ? raw.pondsNotRecentlyScanned.slice(0, 20) : [],
      };

      const cached = await getCached("weekly-summary", uid, data);
      if (cached) {
        return {text: cached.text, cached: true};
      }

      const text = await runGroq({
        apiKey: GROQ_API_KEY.value(),
        systemPrompt: strictAquacultureSystemPrompt(
            "Generate a weekly farm summary with key concerns and top 3 next actions.",
        ),
        userPayload: data,
      });

      await setCached("weekly-summary", uid, data, text, toMillis(24));
      return {text, cached: false};
    },
);

exports.comparePondsAssistant = onCall(
    async (request) => {
      const uid = ensureAuth(request);
      await enforceRateLimit(uid, "compare", RATE_LIMITS.compare);
      assertObject(request.data, "payload");
      assertSmallPayload(request.data);

      if (!request.data.pondA || !request.data.pondB) {
        throw new HttpsError("invalid-argument", "pondA and pondB are required.");
      }

      const data = {
        pondA: sanitizePondSummary(request.data.pondA, "pondA"),
        pondB: sanitizePondSummary(request.data.pondB, "pondB"),
      };

      const cached = await getCached("pond-compare", uid, data);
      if (cached) {
        return {text: cached.text, cached: true};
      }

      const text = await runGroq({
        apiKey: GROQ_API_KEY.value(),
        systemPrompt: strictAquacultureSystemPrompt(
            "Compare pondA and pondB. Identify which needs attention first and suggest practical next actions.",
        ),
        userPayload: data,
      });

      await setCached("pond-compare", uid, data, text, toMillis(12));
      return {text, cached: false};
    },
);

exports.dashboardInsightAssistant = onCall(
    async (request) => {
      const uid = ensureAuth(request);
      await enforceRateLimit(uid, "dashboard", RATE_LIMITS.dashboard);
      assertObject(request.data, "payload");
      assertSmallPayload(request.data);

      const raw = request.data;
      const data = {
        pondCount: assertFiniteNumber(raw.pondCount || 0, "pondCount", 0, 10000),
        totalFishCount: assertFiniteNumber(raw.totalFishCount || 0, "totalFishCount", 0, 100000000),
        pendingSync: assertFiniteNumber(raw.pendingSync || 0, "pendingSync", 0, 10000),
        pondsNeedingAttention: Array.isArray(raw.pondsNeedingAttention) ? raw.pondsNeedingAttention.slice(0, 10) : [],
        topConcern: typeof raw.topConcern === "string" ? raw.topConcern.slice(0, 120) : "",
      };

      const cached = await getCached("dashboard-insight", uid, data);
      if (cached) {
        return {text: cached.text, cached: true};
      }

      const text = await runGroq({
        apiKey: GROQ_API_KEY.value(),
        systemPrompt: strictAquacultureSystemPrompt(
            "Return exactly one short sentence suitable for a dashboard AI Insight card.",
        ),
        userPayload: data,
      });

      await setCached("dashboard-insight", uid, data, text, toMillis(6));
      return {text, cached: false};
    },
);
