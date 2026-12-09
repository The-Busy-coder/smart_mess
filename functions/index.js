const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentUpdated, onDocumentCreated, onDocumentWritten } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const functionsV1 = require('firebase-functions/v1');
const admin = require('firebase-admin');
const crypto = require('crypto');
admin.initializeApp();
const db = admin.firestore();
const FV = admin.firestore.FieldValue;
const sha = (t) => crypto.createHash('sha256').update(String(t)).digest('hex');
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const page = (h, body) => `<!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><body style="font-family:sans-serif;max-width:480px;margin:40px auto;padding:0 16px"><h2>${h}</h2>${body}`;
const REVIEW_URL = `https://us-central1-${process.env.GCLOUD_PROJECT}.cloudfunctions.net/reviewAdmin`;

// Creates/refreshes the approval request and emails the college authority. Any older link stops working.
async function issueRequest(uid, email, name, cfg) {
  const token = crypto.randomBytes(24).toString('hex');
  await db.doc(`adminRequests/${uid}`).set({
    uid, email, name, status: 'pending', tokenHash: sha(token),
    createdAt: FV.serverTimestamp(), lastSentAt: FV.serverTimestamp(),
    expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 7 * 864e5),
  });
  const link = `${REVIEW_URL}?uid=${uid}&t=${token}`;
  // Sent by the "Trigger Email from Firestore" extension, which watches the `mail` collection.
  await db.collection('mail').add({
    to: cfg.authorityEmail,
    message: {
      subject: `Smart Mess: admin access request from ${name || email}`,
      html: `<p><b>${esc(name || '(no name)')}</b> (${esc(email)}) has requested catering-admin access to the Smart Mess app.</p>
             <p><a href="${link}">Review this request</a> (valid for 7 days). If you don't recognise this person, reject it or ignore this email.</p>`,
    },
  });
}

// Called once by the app after email verification. Roles are decided here, never by the client.
exports.claimRole = onCall(async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  const t = req.auth.token, uid = req.auth.uid;
  if (!t.email_verified) throw new HttpsError('failed-precondition', 'Verify your email first.');

  const userRef = db.doc(`users/${uid}`);
  const existing = await userRef.get();
  if (existing.exists) return { role: existing.data().role };

  const email = t.email.toLowerCase(), domain = email.split('@')[1];
  const cfg = (await db.doc('config/settings').get()).data() || {};
  const name = String(req.data?.name || '').trim().slice(0, 80);
  const base = { name, email, points: 0, wasteMeter: 0, streak: 0, createdAt: FV.serverTimestamp() };

  // College email -> student, automatically.
  if (cfg.collegeDomain && domain === String(cfg.collegeDomain).toLowerCase()) {
    await userRef.set({ ...base, role: 'student', rollNo: String(req.data?.rollNo || '').trim().slice(0, 30) });
    return { role: 'student' };
  }

  // Anyone else is requesting admin (catering company) access -> college authority must approve.
  if (!cfg.authorityEmail) throw new HttpsError('failed-precondition', 'Admin approval is not configured yet.');
  await userRef.set({ ...base, role: 'pending' });
  await issueRequest(uid, email, name, cfg);
  return { role: 'pending' };
});

// Lets a pending user re-send the request (e.g. link expired or email missed). Limited to once per hour.
exports.resendAdminRequest = onCall(async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  const uid = req.auth.uid;
  const u = (await db.doc(`users/${uid}`).get()).data();
  if (!u || u.role !== 'pending') throw new HttpsError('failed-precondition', 'There is no pending request to resend.');
  const r = (await db.doc(`adminRequests/${uid}`).get()).data();
  if (r?.lastSentAt && Date.now() - r.lastSentAt.toMillis() < 3600e3)
    throw new HttpsError('resource-exhausted', 'You can resend once per hour. Please try again later.');
  const cfg = (await db.doc('config/settings').get()).data() || {};
  if (!cfg.authorityEmail) throw new HttpsError('failed-precondition', 'Admin approval is not configured yet.');
  await issueRequest(uid, u.email, u.name, cfg);
  return { ok: true };
});

// Opened from the authority's email. GET shows a confirmation page; only the POST decides,
// so mail scanners that pre-fetch links can't approve anything by accident.
exports.reviewAdmin = functionsV1.https.onRequest(async (req, res) => {
  const { uid, t, action } = { ...req.query, ...req.body };
  if (typeof uid !== 'string' || !uid || uid.includes('/')) return res.status(400).send(page('Invalid link', ''));
  const ref = db.doc(`adminRequests/${uid}`), snap = await ref.get(), r = snap.data();
  if (!snap.exists || r.status !== 'pending' || r.expiresAt.toMillis() < Date.now() || sha(t) !== r.tokenHash)
    return res.status(400).send(page('Link not valid', '<p>This request was already handled, has expired, or the link is wrong.</p>'));

  if (req.method === 'POST' && ['approve', 'reject'].includes(action)) {
    const ok = action === 'approve';
    await db.doc(`users/${uid}`).update({ role: ok ? 'admin' : 'rejected' });
    await ref.update({ status: ok ? 'approved' : 'rejected', decidedAt: FV.serverTimestamp() });
    return res.send(page(ok ? 'Approved' : 'Rejected', '<p>Decision recorded. You can close this page.</p>'));
  }
  res.send(page('Admin access request', `<p><b>${esc(r.name || '(no name)')}</b><br>${esc(r.email)}</p>
    <p>Grant this person admin access to Smart Mess (catering company)?</p>
    <form method="post"><input type="hidden" name="uid" value="${esc(uid)}"><input type="hidden" name="t" value="${esc(t)}">
    <button name="action" value="approve" style="padding:10px 18px">Approve</button>
    <button name="action" value="reject" style="padding:10px 18px">Reject</button></form>`));
});

// When an admin upholds a complaint, reverse the penalty on that meal (once).
// The Pi / reward logic records `penaltyPoints` and `meterAdded` on the meal document.
exports.onComplaintDecision = onDocumentUpdated('complaints/{id}', async (event) => {
  const before = event.data.before.data(), c = event.data.after.data();
  if (before.status === c.status || c.status !== 'upheld') return;
  const mealRef = db.doc(`meals/${c.mealId}`), userRef = db.doc(`users/${c.studentId}`);
  await db.runTransaction(async (tx) => {
    const [meal, user] = await Promise.all([tx.get(mealRef), tx.get(userRef)]);
    if (!meal.exists || !user.exists) return;
    const m = meal.data();
    if (m.studentId !== c.studentId || m.penaltyReversed) return; // not their meal, or already reversed
    tx.update(userRef, {
      points: (user.data().points || 0) + Number(m.penaltyPoints || 0),
      wasteMeter: Math.max(0, (user.data().wasteMeter || 0) - Number(m.meterAdded || 0)),
    });
    tx.update(mealRef, { penaltyReversed: true, flagged: false });
  });
});

// Evidence photos are kept for 4 days only.
exports.deleteOldEvidence = onSchedule('every 24 hours', async () => {
  const cutoff = admin.firestore.Timestamp.fromMillis(Date.now() - 4 * 864e5);
  for (;;) {
    const snap = await db.collection('evidence').where('createdAt', '<', cutoff).limit(400).get();
    if (snap.empty) break;
    const batch = db.batch();
    snap.docs.forEach((d) => batch.delete(d.ref));
    await batch.commit();
    if (snap.size < 400) break;
  }
});

// ===================== Phase 2B: rewards =====================
// Defaults can be overridden by editing the Firestore document config/rewards.
const DEFAULTS = {
  cleanMax: 5, lowMax: 20, moderateMax: 50,                      // waste % bands
  cleanPoints: 10, lowPoints: 5, moderatePoints: 0, highPoints: -5,
  moderateMeter: 10, highMeter: 25, resetDays: 5, optOutPoints: 2,
  incidentMeter: 75, incidentGraceHours: 24, countUnverified: true,                     // report threshold; hours the student gets to respond
};
async function loadRules() {
  const [r, p] = await Promise.all([db.doc('config/rewards').get(), db.doc('config/public').get()]);
  return { ...DEFAULTS, utcOffsetMinutes: 330, ...(p.data() || {}), ...(r.data() || {}) };
}
const dayStr = (ms, off) => new Date(ms + off * 60000).toISOString().slice(0, 10);
const prevDay = (d) => new Date(Date.parse(`${d}T00:00:00Z`) - 864e5).toISOString().slice(0, 10);
const shortName = (n) => { const p = String(n || 'Student').trim().split(/\s+/); return p.length > 1 ? `${p[0]} ${p[p.length - 1][0]}.` : p[0]; };

// Runs when the Pi saves a meal: points, Waste Meter, streak, 5-clean-day reset, leaderboard.
exports.onMealCreated = onDocumentCreated('meals/{id}', async (event) => {
  const R = await loadRules();
  const mealRef = event.data.ref, m = event.data.data();
  if (!m.studentId || !m.date) return;
  const userRef = db.doc(`users/${m.studentId}`);
  const pct = Number(m.wastePct) || 0;
  const cat = pct < R.lowMax ? 'low' : pct < R.moderateMax ? 'moderate' : 'high';
  const clean = pct <= R.cleanMax;
  const day = dayStr(m.date.toMillis(), R.utcOffsetMinutes);
  const optRef = db.doc(`optouts/${m.studentId}_${day}`);

  await db.runTransaction(async (tx) => {
    const [meal, user, opt] = await Promise.all([tx.get(mealRef), tx.get(userRef), tx.get(optRef)]);
    if (!meal.exists || !user.exists || meal.data().rewardsApplied) return;   // already processed
    const u = user.data();
    const optedOut = opt.exists && (opt.data().meals || []).includes(m.meal);

    let dPoints = clean ? R.cleanPoints : cat === 'low' ? R.lowPoints : cat === 'moderate' ? R.moderatePoints : R.highPoints;
    const dMeter = cat === 'moderate' ? R.moderateMeter : cat === 'high' ? R.highMeter : 0;
    if (optedOut) dPoints -= R.optOutPoints;      // opted out but still ate: take back the opt-out reward

    let streak = u.streak || 0, streakDay = u.streakDay || null, dirtyDay = u.dirtyDay || null;
    if (!clean) { streak = 0; streakDay = null; dirtyDay = day; }
    else if (dirtyDay !== day && streakDay !== day) {   // first clean meal of a day that has had no waste
      streak = (streakDay === prevDay(day) ? streak : 0) + 1;
      streakDay = day;
    }
    const oldPoints = u.points || 0, newPoints = Math.max(0, oldPoints + dPoints);
    const meter = streak >= R.resetDays ? 0 : Math.min(100, Math.max(0, (u.wasteMeter || 0) + dMeter));

    tx.update(userRef, { points: newPoints, wasteMeter: meter, streak, streakDay, dirtyDay, bestStreak: Math.max(u.bestStreak || 0, streak) });
    tx.update(mealRef, {
      category: cat, rewardsApplied: true, pointsDelta: newPoints - oldPoints,
      penaltyPoints: Math.max(0, oldPoints - newPoints), meterAdded: dMeter, optedOut,   // used by complaint refunds
    });
    tx.set(db.doc(`leaderboard/${m.studentId}`), { name: shortName(u.name), streak, updatedAt: FV.serverTimestamp() });
    if (meter >= R.incidentMeter && (u.wasteMeter || 0) < R.incidentMeter) {   // Waste Meter just crossed the limit: flag for admin review
      tx.set(db.doc(`incidents/${mealRef.id}`), {
        studentId: m.studentId, studentName: u.name || '', rollNo: u.rollNo || '', mealId: mealRef.id,
        meter, wastePct: pct, status: 'pending', createdAt: FV.serverTimestamp(),
      });
    }
  });
});

// Points for opting out in advance. The award count only ever goes up, so toggling can't farm points.
exports.onOptOutWritten = onDocumentWritten('optouts/{id}', async (event) => {
  const after = event.data.after.data();
  if (!after) return;
  const R = await loadRules();
  const n = (after.meals || []).length, awardRef = db.doc(`optoutAwards/${event.params.id}`);
  await db.runTransaction(async (tx) => {
    const [aw, user] = await Promise.all([tx.get(awardRef), tx.get(db.doc(`users/${after.uid}`))]);
    const prev = aw.exists ? aw.data().count : 0;
    if (n <= prev || !user.exists) return;
    tx.update(user.ref, { points: (user.data().points || 0) + (n - prev) * R.optOutPoints });
    tx.set(awardRef, { count: n });
  });
});

async function requireAdmin(req) {
  if (!req.auth || !req.auth.token.email_verified) throw new HttpsError('unauthenticated', 'Sign in with a verified email.');
  const u = await db.doc(`users/${req.auth.uid}`).get();
  if (!u.exists || u.data().role !== 'admin') throw new HttpsError('permission-denied', 'Admins only.');
}

// Points a student has this month: same formula as the app's Home screen (lib/month_stats.dart).
async function monthlyPoints(uid, R, tx) {
  const get = (q) => tx.get(q);
  const off = R.utcOffsetMinutes, today = dayStr(Date.now(), off), monthKey = today.slice(0, 7);
  const [meals, opts, reds] = await Promise.all([
    get(db.collection('meals').where('studentId', '==', uid)),
    get(db.collection('optouts').where('uid', '==', uid)),
    get(db.collection('redemptions').where('studentId', '==', uid)),
  ]);
  let pts = 0;
  const eaten = new Set();
  meals.forEach((d) => {
    const m = d.data();
    if (!m.date) return;
    const day = dayStr(m.date.toMillis(), off);
    if (!day.startsWith(monthKey) || (m.identityVerified === false && !R.countUnverified)) return;
    const p = Number(m.wastePct) || 0;
    pts += p <= R.cleanMax ? R.cleanPoints : p < R.lowMax ? R.lowPoints : p < R.moderateMax ? R.moderatePoints : R.highPoints;
    eaten.add(`${day}|${m.meal}`);
  });
  opts.forEach((d) => {
    const o = d.data();
    if (!o.date || !o.date.startsWith(monthKey) || o.date > today) return;
    (o.meals || []).forEach((m) => { if (!eaten.has(`${o.date}|${m}`)) pts += R.optOutPoints; });
  });
  reds.forEach((d) => {
    const r = d.data();
    if (r.createdAt && dayStr(r.createdAt.toMillis(), off).startsWith(monthKey)) pts -= Number(r.cost) || 0;
  });
  return Math.max(0, pts);
}

// Student spends points and gets a one-time code to show at the counter.
exports.redeemReward = onCall(async (req) => {
  if (!req.auth || !req.auth.token.email_verified) throw new HttpsError('unauthenticated', 'Sign in with a verified email.');
  const uid = req.auth.uid, rewardId = String(req.data?.rewardId || '');
  if (!rewardId || rewardId.includes('/')) throw new HttpsError('invalid-argument', 'Unknown reward.');
  const code = crypto.randomBytes(4).toString('hex').toUpperCase();
  const R = await loadRules();
  return db.runTransaction(async (tx) => {
    const [rw, user] = await Promise.all([tx.get(db.doc(`rewards/${rewardId}`)), tx.get(db.doc(`users/${uid}`))]);
    if (!rw.exists || !rw.data().active) throw new HttpsError('not-found', 'This reward is not available.');
    if (!user.exists || user.data().role !== 'student') throw new HttpsError('permission-denied', 'Only students can redeem rewards.');
    const cost = Number(rw.data().cost), points = await monthlyPoints(uid, R, tx);
    if (!(cost > 0) || points < cost) throw new HttpsError('failed-precondition', 'Not enough points.');
    tx.create(db.doc(`redemptions/${code}`), {
      studentId: uid, studentName: user.data().name || '', rollNo: user.data().rollNo || '',
      rewardId, title: rw.data().title, cost, status: 'issued',
      createdAt: FV.serverTimestamp(), expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 30 * 864e5),
    });
    return { code, title: rw.data().title };
  });
});

// Admin at the counter enters the student's code; each code works once.
exports.fulfillRedemption = onCall(async (req) => {
  await requireAdmin(req);
  const code = String(req.data?.code || '').trim().toUpperCase();
  if (!code || code.includes('/')) throw new HttpsError('invalid-argument', 'Enter the code.');
  const ref = db.doc(`redemptions/${code}`);
  return db.runTransaction(async (tx) => {
    const d = await tx.get(ref);
    if (!d.exists) throw new HttpsError('not-found', 'No reward with this code.');
    const r = d.data();
    if (r.status !== 'issued') throw new HttpsError('failed-precondition', 'This code was already used.');
    if (r.expiresAt.toMillis() < Date.now()) throw new HttpsError('failed-precondition', 'This code has expired.');
    tx.update(ref, { status: 'fulfilled', fulfilledAt: FV.serverTimestamp(), fulfilledBy: req.auth.uid });
    return { title: r.title, studentName: r.studentName, rollNo: r.rollNo };
  });
});

// ===================== Phase 3 =====================
const MEALS = ['breakfast', 'lunch', 'dinner'];

// Summarises one day (per meal: plates, average waste, categories, opt-outs) into dailyStats/<day>.
async function computeDay(day, off, students) {
  const start = Date.parse(`${day}T00:00:00Z`) - off * 60000, end = start + 864e5;
  const ts = (ms) => admin.firestore.Timestamp.fromMillis(ms);
  const [meals, opts] = await Promise.all([
    db.collection('meals').where('date', '>=', ts(start)).where('date', '<', ts(end)).get(),
    db.collection('optouts').where('date', '==', day).get(),
  ]);
  const out = {};
  for (const m of MEALS) out[m] = { served: 0, wasteSum: 0, low: 0, moderate: 0, high: 0, optedOut: 0 };
  meals.forEach((d) => {
    const x = d.data(), o = out[x.meal];
    if (!o) return;
    o.served++; o.wasteSum += Number(x.wastePct) || 0;
    if (['low', 'moderate', 'high'].includes(x.category)) o[x.category]++;
  });
  opts.forEach((d) => (d.data().meals || []).forEach((m) => { if (out[m]) out[m].optedOut++; }));
  for (const o of Object.values(out)) o.avgWaste = o.served ? Math.round((o.wasteSum / o.served) * 10) / 10 : 0;
  await db.doc(`dailyStats/${day}`).set({ day, students, meals: out, updatedAt: FV.serverTimestamp() });
}
const countStudents = async () => (await db.collection('users').where('role', '==', 'student').count().get()).data().count;

// Every night, summarise yesterday.
exports.buildDailyStats = onSchedule({ schedule: '30 0 * * *', timeZone: 'Asia/Kolkata' }, async () => {
  const R = await loadRules();
  await computeDay(dayStr(Date.now() - 864e5, R.utcOffsetMinutes), R.utcOffsetMinutes, await countStudents());
});

// Admin button "Refresh stats": (re)build the last N days, including today.
exports.rebuildStats = onCall(async (req) => {
  await requireAdmin(req);
  const n = Math.min(60, Math.max(1, Number(req.data?.days) || 14));
  const R = await loadRules(), students = await countStudents();
  for (let i = 0; i < n; i++) await computeDay(dayStr(Date.now() - i * 864e5, R.utcOffsetMinutes), R.utcOffsetMinutes, students);
  return { days: n };
});

// Admin approves an incident: email the report to management/caretaker (and family, only with consent), then reset the meter.
exports.sendIncidentReport = onCall(async (req) => {
  await requireAdmin(req);
  const id = String(req.data?.incidentId || '');
  if (!id || id.includes('/')) throw new HttpsError('invalid-argument', 'Unknown report.');
  const ref = db.doc(`incidents/${id}`), R = await loadRules();

  // Claim the report first so two admins can't send it twice.
  const inc = await db.runTransaction(async (tx) => {
    const s = await tx.get(ref);
    if (!s.exists) throw new HttpsError('not-found', 'Report not found.');
    const d = s.data();
    if (d.status !== 'pending') throw new HttpsError('failed-precondition', 'This report was already handled.');
    const readyAt = d.createdAt.toMillis() + R.incidentGraceHours * 3600e3;
    if (Date.now() < readyAt) {
      const when = new Date(readyAt + R.utcOffsetMinutes * 60000).toISOString().slice(0, 16).replace('T', ' ');
      throw new HttpsError('failed-precondition', `Please wait until ${when} so the student has time to respond.`);
    }
    tx.update(ref, { status: 'sending' });
    return d;
  });

  try {
    const pending = await db.collection('complaints').where('studentId', '==', inc.studentId).where('status', '==', 'pending').limit(1).get();
    if (!pending.empty) throw new HttpsError('failed-precondition', 'The student has a complaint under review. Decide it first.');
    const [stu, ev, settings, mealsSnap] = await Promise.all([
      db.doc(`users/${inc.studentId}`).get(), db.doc(`evidence/${inc.mealId}`).get(), db.doc('config/settings').get(),
      db.collection('meals').where('studentId', '==', inc.studentId).get(),
    ]);
    const s = stu.data() || {}, cfg = settings.data() || {};
    const staff = [...(cfg.managementEmails || []), ...(cfg.caretakerEmails || [])];
    const family = s.familyConsent === true && s.familyEmail ? s.familyEmail : null;
    if (!staff.length && !family) throw new HttpsError('failed-precondition', 'No recipients. Add managementEmails / caretakerEmails to config/settings.');

    const local = (m) => new Date(m.date.toMillis() + R.utcOffsetMinutes * 60000).toISOString().slice(0, 10);
    const recent = mealsSnap.docs.map((d) => d.data()).sort((a, b) => b.date.toMillis() - a.date.toMillis()).slice(0, 5);
    const rows = recent.map((m) => `<tr><td>${esc(local(m))}</td><td>${esc(m.meal)}</td><td>${esc(m.wastePct)}%</td><td>${esc(m.category)}</td></tr>`).join('');
    const table = `<table border="1" cellpadding="6" style="border-collapse:collapse"><tr><th>Date</th><th>Meal</th><th>Waste</th><th>Level</th></tr>${rows}</table>`;
    let photos = ev.data()?.photos || [];
    if (photos.join('').length > 700000) photos = photos.slice(0, 1);          // keep the mail document under 1 MB
    const attachments = photos.map((p, i) => ({ filename: `plate-${i + 1}.jpg`, content: p, encoding: 'base64' }));

    if (staff.length) await db.collection('mail').add({ to: staff, message: {
      subject: `Smart Mess: food-waste report for ${inc.studentName}`, attachments,
      html: `<p>The Waste Meter of <b>${esc(inc.studentName)}</b> (${esc(inc.rollNo)}) reached <b>${esc(inc.meter)}%</b> after repeated food waste. Recent meals:</p>${table}<p>Plate photos are attached. This report was reviewed and approved by the mess admin.</p>` } });
    if (family) await db.collection('mail').add({ to: family, message: {
      subject: 'Smart Mess: food-waste awareness notice', attachments,
      html: `<p>This is an awareness notice about <b>${esc(inc.studentName)}</b>, who has repeatedly left food uneaten in the mess. Recent meals:</p>${table}<p>We share this to encourage responsible eating. You are receiving it because a family contact was provided with consent.</p>` } });

    await Promise.all([
      ref.update({ status: 'sent', sentAt: FV.serverTimestamp(), sentBy: req.auth.uid, sentToStaff: staff.length, sentToFamily: !!family }),
      db.doc(`users/${inc.studentId}`).update({ wasteMeter: 0 }),      // meter resets after the accountability action
      db.collection('auditLog').add({ adminId: req.auth.uid, studentId: inc.studentId, type: 'report_sent', note: `meter ${inc.meter}%`, at: FV.serverTimestamp() }),
    ]);
    return { staff: staff.length, family: !!family };
  } catch (e) {
    await ref.update({ status: 'pending' });   // release the claim so the admin can try again
    throw e;
  }
});
