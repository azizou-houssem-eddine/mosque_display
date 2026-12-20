/// Self-contained, 100% offline mobile-first web app for Mosque TV Remote Administration.
/// Zero external CDN links, inline SVG icons, native-app 4-tab bottom navigation,
/// instant-apply Appearance Studio, live prayer calibration, Iqamah steppers,
/// Wilaya + Commune picker, announcement presets, and full TV state/occasion simulation.
String buildRemoteAdminDashboardHtml(String token) {
  return '''<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">
<meta name="theme-color" content="#050508">
<title>منارة المساجد — لوحة الإدارة والتحكم عن بُعد</title>
<style>
:root {
  --bg: #050508;
  --surface: #111118;
  --surface-2: #181822;
  --surface-3: #222230;
  --border: rgba(255, 255, 255, 0.09);
  --border-gold: rgba(242, 201, 76, 0.34);
  --gold: #facc15;
  --gold-soft: #f2c94c;
  --gold-dim: rgba(250, 204, 21, 0.14);
  --cyan: #38bdf8;
  --text: #f8f6f1;
  --text-muted: #9ca3af;
  --green: #22c55e;
  --red: #ef4444;
  --radius: 16px;
  --radius-sm: 12px;
  --nav-h: 72px;
}
* { box-sizing: border-box; margin: 0; padding: 0; -webkit-tap-highlight-color: transparent; }
html, body {
  background: var(--bg);
  color: var(--text);
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Cairo", "Noto Sans Arabic", sans-serif;
  line-height: 1.45;
  min-height: 100vh;
  overflow-x: hidden;
}
body {
  padding: 12px 12px calc(var(--nav-h) + 24px + env(safe-area-inset-bottom, 0px));
  background: radial-gradient(ellipse at top, #141422 0%, var(--bg) 55%);
}
.app { max-width: 720px; margin: 0 auto; }

/* ── Top Live TV Mirror Card ── */
.hero {
  background: linear-gradient(155deg, #171724 0%, #0b0b11 100%);
  border: 1px solid var(--border-gold);
  border-radius: 20px;
  padding: 14px 16px;
  margin-bottom: 14px;
  box-shadow: 0 10px 30px rgba(0,0,0,0.55);
}
.hero-top {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 10px;
  margin-bottom: 10px;
}
.mosque-title {
  font-size: 1.15rem;
  font-weight: 800;
  color: var(--gold);
  line-height: 1.25;
}
.mosque-date {
  font-size: 0.78rem;
  color: var(--text-muted);
  margin-top: 2px;
}
.conn-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: 999px;
  font-size: 0.72rem;
  font-weight: 700;
  white-space: nowrap;
  border: 1px solid rgba(34, 197, 94, 0.4);
  background: rgba(34, 197, 94, 0.14);
  color: #4ade80;
}
.conn-pill.offline {
  border-color: rgba(239, 68, 68, 0.5);
  background: rgba(239, 68, 68, 0.16);
  color: #f87171;
}
.dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: currentColor;
  animation: pulse 1.8s infinite;
}
@keyframes pulse { 0%, 100% { opacity: 1; } 50% { opacity: 0.35; } }

.hero-metrics {
  display: grid;
  grid-template-columns: 1.15fr 1fr 1fr;
  gap: 8px;
}
.metric {
  background: rgba(255,255,255,0.035);
  border: 1px solid var(--border);
  border-radius: 12px;
  padding: 8px 6px;
  text-align: center;
}
.metric-lbl { font-size: 0.68rem; color: var(--text-muted); }
.metric-val {
  font-size: 1.08rem;
  font-weight: 900;
  color: #fff;
  font-variant-numeric: tabular-nums;
  margin-top: 2px;
  direction: ltr;
}
.metric-val.gold { color: var(--gold); }
.metric-val.rtl { direction: rtl; }

.state-strip {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  margin-top: 10px;
  padding-top: 10px;
  border-top: 1px solid var(--border);
  font-size: 0.78rem;
  color: var(--text-muted);
}
.state-badge {
  color: var(--gold-soft);
  font-weight: 700;
}
.sim-stop-btn {
  display: none;
  padding: 5px 12px;
  border-radius: 999px;
  background: rgba(239, 68, 68, 0.2);
  border: 1px solid var(--red);
  color: #fca5a5;
  font-size: 0.74rem;
  font-weight: 700;
  cursor: pointer;
}
.sim-stop-btn.show { display: inline-flex; align-items: center; gap: 4px; }

/* ── PIN Auth Bar ── */
.auth-bar {
  display: none;
  background: rgba(250, 204, 21, 0.1);
  border: 1px solid var(--gold);
  border-radius: var(--radius);
  padding: 14px;
  margin-bottom: 14px;
}
.auth-bar.show { display: block; }
.auth-row { display: flex; gap: 8px; margin-top: 10px; }
.auth-row input {
  flex: 1;
  text-align: center;
  letter-spacing: 8px;
  font-size: 1.2rem;
  font-weight: 800;
}

/* ── Panels & Cards ── */
.tab-panel { display: none; animation: fadeIn 0.16s ease; }
.tab-panel.active { display: block; }
@keyframes fadeIn { from { opacity: 0; transform: translateY(4px); } to { opacity: 1; transform: translateY(0); } }

.card {
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 15px;
  margin-bottom: 12px;
}
.card-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  margin-bottom: 12px;
}
.card-title {
  font-size: 0.98rem;
  font-weight: 800;
  color: var(--gold-soft);
  display: flex;
  align-items: center;
  gap: 7px;
}
.card-sub {
  font-size: 0.76rem;
  color: var(--text-muted);
  margin-top: -6px;
  margin-bottom: 12px;
}

/* ── Buttons ── */
button {
  font-family: inherit;
  cursor: pointer;
  border: none;
  transition: transform 0.12s, background 0.15s, border-color 0.15s;
}
button:active { transform: scale(0.97); }
.btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 7px;
  min-height: 46px;
  padding: 10px 14px;
  border-radius: var(--radius-sm);
  font-size: 0.9rem;
  font-weight: 700;
  color: var(--text);
  background: var(--surface-2);
  border: 1px solid var(--border);
}
.btn-primary {
  background: linear-gradient(135deg, var(--gold), #eab308);
  color: #09090b;
  border: none;
  font-weight: 800;
}
.btn-danger {
  background: rgba(239, 68, 68, 0.16);
  color: #fca5a5;
  border: 1px solid rgba(239, 68, 68, 0.45);
}
.btn-sm {
  min-height: 34px;
  padding: 5px 11px;
  font-size: 0.78rem;
  border-radius: 10px;
}
.btn-block { width: 100%; }

/* ── Prayer Mirror List (Tab 1) ── */
.prayer-list { display: flex; flex-direction: column; gap: 9px; }
.p-card {
  background: var(--surface-2);
  border: 1px solid var(--border);
  border-radius: 14px;
  padding: 12px 13px;
}
.p-card.current {
  background: linear-gradient(135deg, rgba(250, 204, 21, 0.16), #15120a);
  border-color: var(--gold);
}
.p-card.next {
  border-color: rgba(250, 204, 21, 0.45);
}
.p-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
}
.p-info { display: flex; align-items: center; gap: 8px; }
.p-name { font-size: 1.05rem; font-weight: 800; }
.p-card.current .p-name { color: var(--gold); }
.p-chip {
  font-size: 0.68rem;
  font-weight: 800;
  padding: 2px 8px;
  border-radius: 999px;
  background: var(--gold);
  color: #09090b;
}
.p-chip.next-chip {
  background: rgba(250, 204, 21, 0.18);
  color: var(--gold);
  border: 1px solid rgba(250, 204, 21, 0.45);
}
.p-time-col { text-align: left; }
.p-adhan {
  font-size: 1.45rem;
  font-weight: 900;
  direction: ltr;
  font-variant-numeric: tabular-nums;
  line-height: 1.05;
}
.p-card.current .p-adhan { color: var(--gold); }
.p-iq {
  font-size: 0.74rem;
  color: var(--text-muted);
  margin-top: 2px;
}
.p-stepper {
  display: grid;
  grid-template-columns: 1fr auto 1fr;
  align-items: center;
  gap: 8px;
  margin-top: 10px;
  padding-top: 9px;
  border-top: 1px solid var(--border);
}
.step-btn {
  min-height: 40px;
  border-radius: 10px;
  background: var(--surface-3);
  border: 1px solid var(--border-gold);
  color: var(--gold);
  font-size: 1.2rem;
  font-weight: 900;
}
.offset-val {
  min-width: 68px;
  text-align: center;
  font-size: 0.85rem;
  font-weight: 800;
  color: var(--text-muted);
  font-variant-numeric: tabular-nums;
}
.offset-val.active { color: var(--gold); }

/* ── Iqamah Touch Editor ── */
.iq-list { display: flex; flex-direction: column; gap: 10px; }
.iq-item {
  background: var(--surface-2);
  border: 1px solid var(--border);
  border-radius: 13px;
  padding: 11px 12px;
}
.iq-item-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 8px;
}
.iq-item-name { font-weight: 800; font-size: 0.95rem; color: var(--gold-soft); }
.iq-controls {
  display: grid;
  grid-template-columns: 44px 1fr 44px;
  gap: 8px;
  align-items: center;
}
.iq-readout {
  text-align: center;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: 10px;
  padding: 8px;
  font-weight: 800;
  font-size: 0.95rem;
  font-variant-numeric: tabular-nums;
}
.iq-fixed-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  margin-top: 8px;
  font-size: 0.78rem;
  color: var(--text-muted);
}
.iq-fixed-row input[type="time"] {
  width: 130px;
  min-height: 36px;
  padding: 5px 10px;
  font-size: 0.85rem;
}

/* ── Visual Choice Cards (Tab 2: Appearance Studio) ── */
.choice-list { display: flex; flex-direction: column; gap: 8px; }
.choice-card {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  width: 100%;
  text-align: right;
  padding: 12px 14px;
  border-radius: 14px;
  background: var(--surface-2);
  border: 1.5px solid var(--border);
  color: var(--text);
}
.choice-card.selected {
  background: linear-gradient(135deg, rgba(250, 204, 21, 0.14), #16140c);
  border-color: var(--gold);
}
.choice-main { display: flex; align-items: center; gap: 11px; flex: 1; min-width: 0; }
.choice-icon {
  width: 40px;
  height: 40px;
  border-radius: 11px;
  background: rgba(255,255,255,0.05);
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 1.2rem;
  flex-shrink: 0;
}
.choice-card.selected .choice-icon {
  background: var(--gold);
  color: #09090b;
}
.choice-title { font-size: 0.92rem; font-weight: 800; }
.choice-desc { font-size: 0.74rem; color: var(--text-muted); margin-top: 2px; }
.check-dot {
  width: 22px;
  height: 22px;
  border-radius: 50%;
  border: 2px solid var(--border);
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 0.75rem;
  flex-shrink: 0;
}
.choice-card.selected .check-dot {
  background: var(--gold);
  border-color: var(--gold);
  color: #09090b;
  font-weight: 900;
}

.theme-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 8px;
}
.theme-card {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 8px;
  padding: 12px;
  border-radius: 14px;
  background: var(--surface-2);
  border: 1.5px solid var(--border);
  color: var(--text);
  text-align: right;
}
.theme-card.selected { border-color: var(--gold); background: rgba(250, 204, 21, 0.1); }
.swatches { display: flex; gap: 6px; align-items: center; width: 100%; justify-content: space-between; }
.swatch-pair { display: flex; gap: 5px; }
.swatch { width: 22px; height: 22px; border-radius: 50%; border: 1.5px solid rgba(255,255,255,0.25); }

/* ── Scale Slider & Toggles ── */
.slider-head { display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; }
.scale-pill {
  padding: 3px 10px;
  border-radius: 999px;
  background: var(--gold-dim);
  color: var(--gold);
  font-weight: 800;
  font-size: 0.85rem;
}
input[type="range"] {
  width: 100%;
  accent-color: var(--gold);
  height: 6px;
}
.switch-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 12px 0;
  border-bottom: 1px solid var(--border);
}
.switch-row:last-child { border-bottom: none; padding-bottom: 0; }
.switch-label { font-size: 0.9rem; font-weight: 700; }
.switch-sub { font-size: 0.73rem; color: var(--text-muted); }
.switch {
  position: relative;
  width: 48px;
  height: 28px;
  flex-shrink: 0;
}
.switch input { opacity: 0; width: 0; height: 0; }
.slider {
  position: absolute;
  inset: 0;
  background: var(--surface-3);
  border-radius: 999px;
  transition: 0.2s;
  border: 1px solid var(--border);
}
.slider:before {
  content: "";
  position: absolute;
  width: 22px;
  height: 22px;
  left: 2px;
  top: 2px;
  background: #fff;
  border-radius: 50%;
  transition: 0.2s;
}
.switch input:checked + .slider { background: var(--gold); border-color: var(--gold); }
.switch input:checked + .slider:before { transform: translateX(20px); background: #09090b; }

/* ── Tab 3: Control & Announcements ── */
.preset-chips {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin-bottom: 10px;
}
.chip-btn {
  padding: 6px 11px;
  border-radius: 999px;
  background: var(--surface-2);
  border: 1px solid var(--border-gold);
  color: var(--gold-soft);
  font-size: 0.76rem;
  font-weight: 700;
}
.action-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 8px;
}
.action-tile {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 6px;
  padding: 14px 10px;
  border-radius: 14px;
  background: var(--surface-2);
  border: 1px solid var(--border);
  color: var(--text);
  font-size: 0.84rem;
  font-weight: 700;
  text-align: center;
}
.action-tile .ico { font-size: 1.4rem; }
.action-tile.gold-tile { border-color: var(--border-gold); background: rgba(250, 204, 21, 0.08); }
.action-tile.danger-tile { border-color: rgba(239,68,68,0.45); background: rgba(239,68,68,0.12); color: #fca5a5; }

.sim-inline {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 8px;
  margin-bottom: 10px;
}

/* ── Forms (Tab 4: Settings) ── */
.field { margin-bottom: 12px; }
.field:last-child { margin-bottom: 0; }
.field label {
  display: block;
  font-size: 0.8rem;
  font-weight: 700;
  color: var(--text-muted);
  margin-bottom: 5px;
}
input[type="text"], input[type="number"], input[type="password"], input[type="time"], select, textarea {
  width: 100%;
  min-height: 46px;
  padding: 10px 12px;
  border-radius: var(--radius-sm);
  background: var(--bg);
  border: 1px solid var(--border-gold);
  color: var(--text);
  font-size: 0.94rem;
  font-family: inherit;
  direction: rtl;
}
textarea { min-height: 82px; resize: vertical; }
input:focus, select:focus, textarea:focus {
  outline: none;
  border-color: var(--gold);
  box-shadow: 0 0 0 3px rgba(250, 204, 21, 0.18);
}
.seg-row {
  display: grid;
  grid-template-columns: repeat(5, 1fr);
  gap: 6px;
}
.seg-btn {
  min-height: 42px;
  border-radius: 10px;
  background: var(--surface-2);
  border: 1px solid var(--border);
  color: var(--text);
  font-weight: 800;
  font-size: 0.9rem;
}
.seg-btn.active {
  background: var(--gold);
  color: #09090b;
  border-color: var(--gold);
}

/* ── Fixed Bottom Navigation Bar ── */
.bottom-nav {
  position: fixed;
  bottom: 0;
  left: 0;
  right: 0;
  z-index: 100;
  background: rgba(10, 10, 15, 0.96);
  backdrop-filter: blur(14px);
  border-top: 1px solid rgba(250, 204, 21, 0.22);
  padding: 6px 8px calc(6px + env(safe-area-inset-bottom, 0px));
  display: flex;
  justify-content: center;
}
.bottom-nav-inner {
  width: 100%;
  max-width: 720px;
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 4px;
}
.nav-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 3px;
  min-height: 54px;
  border-radius: 12px;
  background: transparent;
  color: var(--text-muted);
  font-size: 0.72rem;
  font-weight: 700;
}
.nav-item svg { width: 22px; height: 22px; stroke: currentColor; fill: none; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
.nav-item.active {
  background: var(--gold-dim);
  color: var(--gold);
}

/* ── Toast ── */
.toast {
  position: fixed;
  bottom: calc(var(--nav-h) + 14px);
  left: 50%;
  transform: translateX(-50%);
  background: #16a34a;
  color: #fff;
  padding: 11px 20px;
  border-radius: 999px;
  font-size: 0.86rem;
  font-weight: 800;
  box-shadow: 0 8px 24px rgba(0,0,0,0.65);
  display: none;
  z-index: 200;
  max-width: 92vw;
  text-align: center;
}
.toast.error { background: var(--red); }
</style>
</head>
<body>
<div class="app">

  <!-- Top Live TV Mirror -->
  <header class="hero">
    <div class="hero-top">
      <div>
        <div class="mosque-title" id="headerMosqueName">🕌 منارة المساجد</div>
        <div class="mosque-date" id="headerDate">التحكم اللاسلكي عبر شبكة المسجد</div>
      </div>
      <span class="conn-pill" id="tvConnectionBadge"><span class="dot"></span> متصل</span>
    </div>
    <div class="hero-metrics">
      <div class="metric">
        <div class="metric-lbl">ساعة التلفاز</div>
        <div class="metric-val" id="stTime">--:--:--</div>
      </div>
      <div class="metric">
        <div class="metric-lbl">الصلاة القادمة</div>
        <div class="metric-val gold rtl" id="stNextPrayer">--</div>
      </div>
      <div class="metric">
        <div class="metric-lbl">المتبقي</div>
        <div class="metric-val gold" id="stCountdown">--:--</div>
      </div>
    </div>
    <div class="state-strip">
      <span>الشاشة الآن: <span class="state-badge" id="stState">الواجهة الرئيسية</span></span>
      <button type="button" class="sim-stop-btn" id="simStopBtn" onclick="sendAction('resetSimulation')">✕ إيقاف المحاكاة</button>
    </div>
  </header>

  <!-- PIN Unlock Bar (only shown when token missing/unauthorized) -->
  <div class="auth-bar" id="authBar">
    <div style="font-weight:800;color:var(--gold);font-size:0.88rem;">🔐 أدخل رمز PIN (4 أرقام) لفتح التعديل:</div>
    <div class="auth-row">
      <input type="password" id="loginPin" maxlength="4" inputmode="numeric" placeholder="••••">
      <button type="button" class="btn btn-primary" onclick="unlockWithPin()">دخول</button>
    </div>
  </div>

  <!-- ═══ TAB 1: TIMETABLE & IQAMAH ═══ -->
  <section id="tab-timetable" class="tab-panel active">
    <div class="card">
      <div class="card-head">
        <div class="card-title">🕌 مواقيت التلفاز ومعايرة الدقائق</div>
        <button type="button" class="btn btn-sm" onclick="resetAllOffsets()">تصفير (0)</button>
      </div>
      <div class="prayer-list" id="prayerList">
        <div style="text-align:center;color:var(--text-muted);padding:18px;">جاري تحميل المواقيت...</div>
      </div>
    </div>

    <div class="card">
      <div class="card-head">
        <div class="card-title">⏳ ضبط أوقات الإقامة</div>
        <button type="button" class="btn btn-primary btn-sm" onclick="saveIqamahOnly()">💾 حفظ الإقامة</button>
      </div>
      <div class="card-sub">عدّل دقائق التأخير بعد الأذان أو حدد وقتاً ثابتاً اختيارياً لكل صلاة.</div>
      <div class="iq-list" id="iqamahList"></div>
    </div>
  </section>

  <!-- ═══ TAB 2: LIVE APPEARANCE STUDIO (INSTANT APPLY) ═══ -->
  <section id="tab-appearance" class="tab-panel">
    <div class="card">
      <div class="card-head"><div class="card-title">📺 قالب شاشة المسجد (تطبيق فوري)</div></div>
      <div class="choice-list" id="watchFaceCards"></div>
    </div>

    <div class="card">
      <div class="card-head"><div class="card-title">🎨 الطابع اللوني</div></div>
      <div class="theme-grid" id="themeCards"></div>
    </div>

    <div class="card">
      <div class="card-head"><div class="card-title">🔎 حجم العرض وخيارات الشاشة</div></div>
      <div class="slider-head">
        <span style="font-size:0.85rem;font-weight:700;">مقياس تكبير الخطوط والعناصر</span>
        <span class="scale-pill" id="scaleLabel">100%</span>
      </div>
      <input type="range" id="uiScaleSlider" min="80" max="120" step="5" value="100"
             oninput="document.getElementById('scaleLabel').textContent=this.value+'%'"
             onchange="patchSettings({uiScaleFactor: parseFloat(this.value)/100})">

      <div style="margin-top:14px;">
        <div class="switch-row">
          <div><div class="switch-label">إظهار الثواني في الساعة</div><div class="switch-sub">عرض HH:MM:SS بدلاً من HH:MM</div></div>
          <label class="switch"><input type="checkbox" id="showSeconds" onchange="patchSettings({showSeconds: this.checked})"><span class="slider"></span></label>
        </div>
        <div class="switch-row">
          <div><div class="switch-label">إظهار التاريخ الميلادي</div><div class="switch-sub">أسفل التاريخ الهجري في الأعلى</div></div>
          <label class="switch"><input type="checkbox" id="showGregorianDate" onchange="patchSettings({showGregorianDate: this.checked})"><span class="slider"></span></label>
        </div>
        <div class="switch-row">
          <div><div class="switch-label">إظهار الإمساك والإفطار</div><div class="switch-sub">في رمضان وأيام الصيام المباركة</div></div>
          <label class="switch"><input type="checkbox" id="showFastingTimes" onchange="patchSettings({showFastingTimes: this.checked})"><span class="slider"></span></label>
        </div>
        <div class="switch-row">
          <div><div class="switch-label">وضع الشاشة الخافتة أثناء الصلاة</div><div class="switch-sub">تعتيم خفيف بدلاً من السواد التام</div></div>
          <label class="switch"><input type="checkbox" id="blackoutDimMode" onchange="patchSettings({blackoutDimMode: this.checked})"><span class="slider"></span></label>
        </div>
      </div>
    </div>

    <div class="card">
      <div class="card-head"><div class="card-title">✍️ الخط القرآني للأدعية والأذكار</div></div>
      <div class="choice-list" id="fontCards"></div>
    </div>
  </section>

  <!-- ═══ TAB 3: LIVE TV CONTROL & ANNOUNCEMENTS ═══ -->
  <section id="tab-control" class="tab-panel">
    <div class="card">
      <div class="card-head"><div class="card-title">📢 إعلان فوري على الشريط السفلي</div></div>
      <div class="preset-chips">
        <button type="button" class="chip-btn" onclick="applyAnnouncementPreset('يرجى إغلاق الهواتف النقالة وتسوية الصفوف وتراصّوها رحمكم الله')">📱 إغلاق الهواتف</button>
        <button type="button" class="chip-btn" onclick="applyAnnouncementPreset('درس ديني اليوم بعد صلاة المغرب مباشرة — حضوركم يشرفنا')">📖 درس بعد المغرب</button>
        <button type="button" class="chip-btn" onclick="applyAnnouncementPreset('حملة تنظيف وصيانة المسجد هذا السبت صباحاً — الدال على الخير كفاعله')">🧹 حملة تنظيف</button>
      </div>
      <div class="field">
        <textarea id="quickMarquee" placeholder="اكتب الإعلان (كل سطر يظهر كرسالة مستقلة)..."></textarea>
      </div>
      <button type="button" class="btn btn-primary btn-block" onclick="publishQuickAnnouncement()">📢 نشر على شاشة التلفاز فوراً</button>
    </div>

    <div class="card">
      <div class="card-head"><div class="card-title">⚡ تبديل حالة شاشة التلفاز</div></div>
      <div class="action-grid">
        <button type="button" class="action-tile gold-tile" onclick="sendAction('dismiss')"><span class="ico">🏠</span>الشاشة الرئيسية</button>
        <button type="button" class="action-tile" onclick="sendAction('blackout')"><span class="ico">🕋</span>بدء صلاة الجماعة</button>
        <button type="button" class="action-tile" onclick="sendAction('adhkar')"><span class="ico">📿</span>تشغيل الأذكار</button>
        <button type="button" class="action-tile" onclick="sendAction('jumuah')"><span class="ico">🕌</span>وضع خطبة الجمعة</button>
      </div>
    </div>

    <div class="card">
      <div class="card-head"><div class="card-title">⏱️ تجربة شاشة الإقامة / الأذان</div></div>
      <div class="sim-inline">
        <div class="field" style="margin:0;">
          <label>الصلاة:</label>
          <select id="simPrayer">
            <option value="fajr">الفجر</option>
            <option value="dhuhr">الظهر</option>
            <option value="asr" selected>العصر</option>
            <option value="maghrib">المغرب</option>
            <option value="isha">العشاء</option>
          </select>
        </div>
        <div class="field" style="margin:0;">
          <label>المدة (دقائق):</label>
          <select id="simMinutes">
            <option value="1">1 دقيقة</option>
            <option value="3" selected>3 دقائق</option>
            <option value="5">5 دقائق</option>
            <option value="10">10 دقائق</option>
          </select>
        </div>
      </div>
      <div class="action-grid">
        <button type="button" class="btn btn-primary" onclick="triggerSimIqamah()">⏱️ تشغيل عداد الإقامة</button>
        <button type="button" class="btn" onclick="triggerSimAdhan()">🔔 تنبيه الأذان</button>
      </div>
    </div>

    <div class="card">
      <div class="card-head"><div class="card-title">🌙 محاكاة المناسبات الإسلامية</div></div>
      <div class="action-grid">
        <button type="button" class="action-tile" onclick="sendAction('simulateOccasion', {occasion: 'friday'})"><span class="ico">🕌</span>يوم الجمعة</button>
        <button type="button" class="action-tile" onclick="sendAction('simulateOccasion', {occasion: 'ramadan'})"><span class="ico">🌙</span>شهر رمضان</button>
        <button type="button" class="action-tile" onclick="sendAction('simulateOccasion', {occasion: 'eidFitr'})"><span class="ico">✨</span>عيد الفطر</button>
        <button type="button" class="action-tile" onclick="sendAction('simulateOccasion', {occasion: 'eidAdha'})"><span class="ico">🐑</span>عيد الأضحى</button>
        <button type="button" class="action-tile" onclick="sendAction('simulateOccasion', {occasion: 'arafah'})"><span class="ico">⛰️</span>يوم عرفة</button>
        <button type="button" class="action-tile danger-tile" onclick="sendAction('resetSimulation')"><span class="ico">🔄</span>العودة للوقت الحقيقي</button>
      </div>
    </div>
  </section>

  <!-- ═══ TAB 4: MOSQUE, LOCATION & SECURITY SETTINGS ═══ -->
  <section id="tab-settings" class="tab-panel">
    <form id="settingsForm" onsubmit="saveSettings(event)">
      <div class="card">
        <div class="card-head"><div class="card-title">🏛️ هوية المسجد والموقع</div></div>
        <div class="field">
          <label>اسم المسجد:</label>
          <input type="text" id="mosqueName" required>
        </div>
        <div class="field">
          <label>الولاية الجزائرية (1 - 58):</label>
          <select id="selectedWilayaCode" onchange="loadCommunesForWilaya(this.value, null)"></select>
        </div>
        <div class="field">
          <label>البلدية (مواقيت دقيقة حسب الإحداثيات):</label>
          <select id="selectedCommuneCode">
            <option value="">مركز الولاية (الافتراضي)</option>
          </select>
        </div>
        <div class="field">
          <label>تصنيف الشريط الإعلاني:</label>
          <select id="tickerCategory">
            <option value="all">الكل (أحاديث، آيات، أذكار وإعلانات المسجد)</option>
            <option value="hadith">أحاديث نبوية شريفة</option>
            <option value="quran">آيات قرآنية كريمة</option>
            <option value="adhkar">أذكار وأدعية مأثورة</option>
            <option value="custom">إعلان المسجد المخصص فقط</option>
          </select>
        </div>
        <div class="field">
          <label>نص إعلان المسجد:</label>
          <textarea id="marqueeText"></textarea>
        </div>
      </div>

      <div class="card">
        <div class="card-head"><div class="card-title">🗓️ التوقيت الهجري ومدد الشاشات</div></div>
        <div class="field">
          <label>تعديل التاريخ الهجري (أيام):</label>
          <div class="seg-row" id="hijriSeg">
            <button type="button" class="seg-btn" data-val="-2" onclick="selectHijri(-2)">-2</button>
            <button type="button" class="seg-btn" data-val="-1" onclick="selectHijri(-1)">-1</button>
            <button type="button" class="seg-btn active" data-val="0" onclick="selectHijri(0)">0</button>
            <button type="button" class="seg-btn" data-val="1" onclick="selectHijri(1)">+1</button>
            <button type="button" class="seg-btn" data-val="2" onclick="selectHijri(2)">+2</button>
          </div>
          <input type="hidden" id="hijriOffsetDays" value="0">
        </div>
        <div class="field">
          <label>مدة شاشة صلاة الجماعة (5 - 45 دقيقة):</label>
          <div class="iq-controls">
            <button type="button" class="step-btn" onclick="stepNumber('blackoutDurationMinutes', -1, 5, 45)">−</button>
            <div class="iq-readout"><span id="blackoutDurationMinutesVal">20</span> دقيقة</div>
            <button type="button" class="step-btn" onclick="stepNumber('blackoutDurationMinutes', 1, 5, 45)">+</button>
          </div>
          <input type="hidden" id="blackoutDurationMinutes" value="20">
        </div>
        <div class="field">
          <label>مدة أذكار ما بعد الصلاة (2 - 15 دقيقة):</label>
          <div class="iq-controls">
            <button type="button" class="step-btn" onclick="stepNumber('adhkarDurationMinutes', -1, 2, 15)">−</button>
            <div class="iq-readout"><span id="adhkarDurationMinutesVal">7</span> دقائق</div>
            <button type="button" class="step-btn" onclick="stepNumber('adhkarDurationMinutes', 1, 2, 15)">+</button>
          </div>
          <input type="hidden" id="adhkarDurationMinutes" value="7">
        </div>
      </div>

      <div class="card">
        <div class="card-head"><div class="card-title">🔒 الأمان ورمز PIN</div></div>
        <div class="field">
          <label>تغيير رمز PIN (4 أرقام — اتركه فارغاً للإبقاء على الحالي):</label>
          <input type="password" id="pinCode" maxlength="4" inputmode="numeric" placeholder="••••">
        </div>
      </div>

      <button type="submit" class="btn btn-primary btn-block" style="min-height:52px;font-size:1rem;">
        💾 حفظ جميع الإعدادات على التلفاز
      </button>
    </form>
  </section>

</div>

<!-- Fixed Bottom App Navigation -->
<nav class="bottom-nav" role="tablist" aria-label="التنقل الرئيسي">
  <div class="bottom-nav-inner">
    <button type="button" class="nav-item active" role="tab" aria-selected="true" onclick="switchTab('timetable', this)">
      <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>
      <span>المواقيت</span>
    </button>
    <button type="button" class="nav-item" role="tab" aria-selected="false" onclick="switchTab('appearance', this)">
      <svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/></svg>
      <span>المظهر</span>
    </button>
    <button type="button" class="nav-item" role="tab" aria-selected="false" onclick="switchTab('control', this)">
      <svg viewBox="0 0 24 24"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"/></svg>
      <span>التحكم</span>
    </button>
    <button type="button" class="nav-item" role="tab" aria-selected="false" onclick="switchTab('settings', this)">
      <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
      <span>الإعدادات</span>
    </button>
  </div>
</nav>

<div id="toast" class="toast"></div>

<script>
const TOKEN = '$token';
let SAVED_PIN = '';
try { SAVED_PIN = localStorage.getItem('mosque_admin_pin') || ''; } catch (_) {}

let CURRENT_SETTINGS = {};
let CURRENT_OFFSETS = { fajr: 0, sunrise: 0, dhuhr: 0, asr: 0, maghrib: 0, isha: 0 };
let CURRENT_IQAMAH = { fajr: 20, dhuhr: 15, asr: 15, maghrib: 5, isha: 15, jumuah: 40, fixedTimes: {} };
let COMMUNES_CACHE = [];

const WILAYAS = [
  [1,"أدرار"],[2,"الشلف"],[3,"الأغواط"],[4,"أم البواقي"],[5,"باتنة"],[6,"بجاية"],[7,"بسكرة"],[8,"بشار"],[9,"البليدة"],[10,"البويرة"],
  [11,"تمنراست"],[12,"تبسة"],[13,"تلمسان"],[14,"تيارت"],[15,"تيزي وزو"],[16,"الجزائر العاصمة"],[17,"الجلفة"],[18,"جيجل"],[19,"سطيف"],[20,"سعيدة"],
  [21,"سكيكدة"],[22,"سيدي بلعباس"],[23,"عنابة"],[24,"قالمة"],[25,"قسنطينة"],[26,"المدية"],[27,"مستغانم"],[28,"المسيلة"],[29,"معسكر"],[30,"ورقلة"],
  [31,"وهران"],[32,"البيض"],[33,"إليزي"],[34,"برج بوعريريج"],[35,"بومرداس"],[36,"الطارف"],[37,"تندوف"],[38,"تيسمسيلت"],[39,"الوادي"],[40,"خنشلة"],
  [41,"سوق أهراس"],[42,"تيبازة"],[43,"ميلة"],[44,"عين الدفلى"],[45,"النعامة"],[46,"عين تموشنت"],[47,"غرداية"],[48,"غليزان"],[49,"تيميمون"],[50,"برج باجي مختار"],
  [51,"أولاد جلال"],[52,"بني عباس"],[53,"إن صالح"],[54,"إن قزام"],[55,"تقرت"],[56,"جانت"],[57,"المغير"],[58,"المنيعة"]
];

const WATCH_FACES = [
  { key: 'mosqueWall', icon: '📺', title: 'شاشة المحراب الكبرى (الأوضح عن بُعد)', desc: 'ساعة عملاقة + شريط مواقيت عريض لقراءة 25م+' },
  { key: 'classicAstrolabe', icon: '🧭', title: 'الأسطرلاب الكلاسيكي المتوازن', desc: '3 صلوات يميناً و3 يساراً مع قرص عداد ذهبي' },
  { key: 'modernHorizontal', icon: '▦', title: 'الشريط الأفقي العصري', desc: 'بطاقة الصلاة القادمة بالأعلى وصف أفقي للصلوات' },
  { key: 'grandClock', icon: '🕒', title: 'الساعة الملكية الكبرى', desc: 'ساعة كبيرة مع عمود مواقيت جانبي عريض' },
  { key: 'traditionalMinbar', icon: '🕌', title: 'المحراب الأندلسي التقليدي', desc: 'إطار مقوس بطابع العمارة الإسلامية المغاربية' }
];

const THEMES = [
  { key: 'kiswahBlack', title: 'سواد الكسوة OLED', c1: '#040406', c2: '#f2c94c' },
  { key: 'royalEmerald', title: 'الزمرد الملكي', c1: '#06231a', c2: '#f2c94c' },
  { key: 'midnightSapphire', title: 'الياقوت الأزرق', c1: '#040f1d', c2: '#5ac8fa' },
  { key: 'andalusianOnyx', title: 'العقيق الأندلسي', c1: '#0c0e12', c2: '#ffaa00' }
];

const FONTS = [
  { key: 'amiriQuran', icon: '📖', title: 'الخط القرآني (Amiri Quran)', desc: 'خط المصحف الشريف بالتشكيل والمدّات' },
  { key: 'scheherazadeNew', icon: '✒️', title: 'خط شهرزاد المطور', desc: 'خط النسخ القرآني التراثي' },
  { key: 'amiri', icon: '📜', title: 'خط النسخ (Amiri)', desc: 'خط المطبعة الأميرية الكلاسيكي' },
  { key: 'arefRuqaa', icon: '🖋️', title: 'خط الرقعة الأصيل', desc: 'لمسة عربية دافئة وواضحة' },
  { key: 'cairo', icon: 'Aa', title: 'الخط الحديث (Cairo)', desc: 'واضح وعصري للقراءة السريعة' }
];

const IQAMAH_SPEC = [
  { key: 'fajr', name: 'الفجر', min: 5, max: 60 },
  { key: 'dhuhr', name: 'الظهر', min: 5, max: 45 },
  { key: 'asr', name: 'العصر', min: 5, max: 45 },
  { key: 'maghrib', name: 'المغرب', min: 3, max: 30 },
  { key: 'isha', name: 'العشاء', min: 5, max: 45 },
  { key: 'jumuah', name: 'خطبة الجمعة', min: 15, max: 90 }
];

function authHeaders() {
  const h = { 'Content-Type': 'application/json' };
  if (TOKEN) h['X-Admin-Token'] = TOKEN;
  if (SAVED_PIN) h['X-Pin-Code'] = SAVED_PIN;
  return h;
}

function switchTab(id, btn) {
  document.querySelectorAll('.tab-panel').forEach(p => p.classList.remove('active'));
  document.querySelectorAll('.nav-item').forEach(b => {
    b.classList.remove('active');
    b.setAttribute('aria-selected', 'false');
  });
  const panel = document.getElementById('tab-' + id);
  if (panel) panel.classList.add('active');
  if (btn) {
    btn.classList.add('active');
    btn.setAttribute('aria-selected', 'true');
  }
  window.scrollTo(0, 0);
  document.documentElement.scrollTop = 0;
  document.body.scrollTop = 0;
}

function showToast(msg, isError = false) {
  const t = document.getElementById('toast');
  t.textContent = msg;
  t.className = isError ? 'toast error' : 'toast';
  t.style.display = 'block';
  clearTimeout(window._toastTimer);
  window._toastTimer = setTimeout(() => { t.style.display = 'none'; }, 2800);
}

function formatCountdown(sec) {
  if (sec <= 0) return '00:00';
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  if (h > 0) return `\${h}:\${m.toString().padStart(2,'0')}:\${s.toString().padStart(2,'0')}`;
  return `\${m.toString().padStart(2,'0')}:\${s.toString().padStart(2,'0')}`;
}

function initStaticUI() {
  document.getElementById('selectedWilayaCode').innerHTML = WILAYAS.map(
    ([c, n]) => `<option value="\${c}">\${c.toString().padStart(2,'0')} - \${n}</option>`
  ).join('');
  renderAppearanceCards();
  renderIqamahEditor();
}

function renderAppearanceCards() {
  const activeFace = CURRENT_SETTINGS.watchFaceTemplate || 'mosqueWall';
  document.getElementById('watchFaceCards').innerHTML = WATCH_FACES.map(w => {
    const sel = w.key === activeFace;
    return `<button type="button" class="choice-card \${sel ? 'selected' : ''}" onclick="patchSettings({watchFaceTemplate:'\${w.key}'})">
      <div class="choice-main">
        <div class="choice-icon">\${w.icon}</div>
        <div><div class="choice-title">\${w.title}</div><div class="choice-desc">\${w.desc}</div></div>
      </div>
      <div class="check-dot">\${sel ? '✓' : ''}</div>
    </button>`;
  }).join('');

  const activeTheme = CURRENT_SETTINGS.colorTheme || 'kiswahBlack';
  document.getElementById('themeCards').innerHTML = THEMES.map(t => {
    const sel = t.key === activeTheme;
    return `<button type="button" class="theme-card \${sel ? 'selected' : ''}" onclick="patchSettings({colorTheme:'\${t.key}'})">
      <div class="swatches">
        <div class="swatch-pair">
          <span class="swatch" style="background:\${t.c1}"></span>
          <span class="swatch" style="background:\${t.c2}"></span>
        </div>
        <div class="check-dot">\${sel ? '✓' : ''}</div>
      </div>
      <div class="choice-title">\${t.title}</div>
    </button>`;
  }).join('');

  const activeFont = CURRENT_SETTINGS.islamicFont || 'amiriQuran';
  document.getElementById('fontCards').innerHTML = FONTS.map(f => {
    const sel = f.key === activeFont;
    return `<button type="button" class="choice-card \${sel ? 'selected' : ''}" onclick="patchSettings({islamicFont:'\${f.key}'})">
      <div class="choice-main">
        <div class="choice-icon">\${f.icon}</div>
        <div><div class="choice-title">\${f.title}</div><div class="choice-desc">\${f.desc}</div></div>
      </div>
      <div class="check-dot">\${sel ? '✓' : ''}</div>
    </button>`;
  }).join('');
}

function renderIqamahEditor() {
  const ft = CURRENT_IQAMAH.fixedTimes || {};
  document.getElementById('iqamahList').innerHTML = IQAMAH_SPEC.map(s => {
    const val = CURRENT_IQAMAH[s.key] ?? s.min;
    const fix = ft[s.key] || '';
    return `<div class="iq-item">
      <div class="iq-item-head">
        <span class="iq-item-name">\${s.name}</span>
        <span style="font-size:0.74rem;color:var(--text-muted);">(\${s.min} – \${s.max} د)</span>
      </div>
      <div class="iq-controls">
        <button type="button" class="step-btn" onclick="stepIqamah('\${s.key}', -1, \${s.min}, \${s.max})">−</button>
        <div class="iq-readout" id="iqVal_\${s.key}">\${val} دقيقة</div>
        <button type="button" class="step-btn" onclick="stepIqamah('\${s.key}', 1, \${s.min}, \${s.max})">+</button>
      </div>
      <div class="iq-fixed-row">
        <span>أو وقت ثابت (اختياري):</span>
        <input type="time" id="fix_\${s.key}" value="\${fix}" onchange="setFixedIqamah('\${s.key}', this.value)">
      </div>
    </div>`;
  }).join('');
}

function stepIqamah(key, delta, minV, maxV) {
  const next = Math.max(minV, Math.min(maxV, (CURRENT_IQAMAH[key] || minV) + delta));
  CURRENT_IQAMAH[key] = next;
  const el = document.getElementById('iqVal_' + key);
  if (el) el.textContent = next + ' دقيقة';
}

function setFixedIqamah(key, val) {
  if (!CURRENT_IQAMAH.fixedTimes) CURRENT_IQAMAH.fixedTimes = {};
  if (val) CURRENT_IQAMAH.fixedTimes[key] = val;
  else delete CURRENT_IQAMAH.fixedTimes[key];
}

async function saveIqamahOnly() {
  await patchSettings({ iqamahDelays: CURRENT_IQAMAH }, '✓ تم حفظ أوقات الإقامة على التلفاز');
}

function stepNumber(id, delta, minV, maxV) {
  const inp = document.getElementById(id);
  const next = Math.max(minV, Math.min(maxV, (parseInt(inp.value, 10) || minV) + delta));
  inp.value = next;
  const lbl = document.getElementById(id + 'Val');
  if (lbl) lbl.textContent = next;
}

function selectHijri(val) {
  document.getElementById('hijriOffsetDays').value = val;
  document.querySelectorAll('#hijriSeg .seg-btn').forEach(b => {
    b.classList.toggle('active', parseInt(b.dataset.val, 10) === val);
  });
}

function renderPrayers(prayers) {
  if (!Array.isArray(prayers) || !prayers.length) return;
  document.getElementById('prayerList').innerHTML = prayers.map(p => {
    CURRENT_OFFSETS[p.key] = p.offset || 0;
    const cls = p.isCurrent ? 'p-card current' : (p.isNext ? 'p-card next' : 'p-card');
    const chip = p.isCurrent ? '<span class="p-chip">★ الآن</span>' : (p.isNext ? '<span class="p-chip next-chip">✦ القادمة</span>' : '');
    const iq = p.iqamah
      ? (p.fixedIqamah ? `الإقامة \${p.iqamah} (ثابت)` : `الإقامة \${p.iqamah} (+\${p.iqamahDelay} د)`)
      : 'وقت الشروق';
    const off = p.offset || 0;
    const offStr = off === 0 ? '0 د' : (off > 0 ? `+\${off} د` : `\${off} د`);
    return `<div class="\${cls}">
      <div class="p-top">
        <div class="p-info"><span class="p-name">\${p.nameAr}</span>\${chip}</div>
        <div class="p-time-col"><div class="p-adhan">\${p.adhan}</div><div class="p-iq">\${iq}</div></div>
      </div>
      <div class="p-stepper">
        <button type="button" class="step-btn" onclick="adjustOffset('\${p.key}', -1)">−</button>
        <div class="offset-val \${off !== 0 ? 'active' : ''}">\${offStr}</div>
        <button type="button" class="step-btn" onclick="adjustOffset('\${p.key}', 1)">+</button>
      </div>
    </div>`;
  }).join('');
}

async function patchSettings(partial, successMsg) {
  try {
    const res = await fetch('/api/settings', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ token: TOKEN, pin: SAVED_PIN, settings: partial })
    });
    const data = await res.json();
    if (res.ok) {
      if (data.settings) {
        CURRENT_SETTINGS = data.settings;
        renderAppearanceCards();
      }
      if (data.prayers) renderPrayers(data.prayers);
      showToast(successMsg || '✓ تم التطبيق فوراً على شاشة التلفاز');
      fetchStatus();
      return true;
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(data.error || 'يرجى إدخال رمز PIN أولاً', true);
      return false;
    }
  } catch (e) {
    showToast('تعذر الاتصال بشاشة التلفاز', true);
    return false;
  }
}

async function adjustOffset(key, delta) {
  const nextVal = Math.max(-60, Math.min(60, (CURRENT_OFFSETS[key] || 0) + delta));
  const updated = { ...CURRENT_OFFSETS, [key]: nextVal };
  await patchSettings({ offsets: updated }, `✓ تم تحديث المعايرة (\${nextVal > 0 ? '+' + nextVal : nextVal} د)`);
}

async function resetAllOffsets() {
  const zero = { fajr: 0, sunrise: 0, dhuhr: 0, asr: 0, maghrib: 0, isha: 0 };
  await patchSettings({ offsets: zero }, '✓ تمت إعادة ضبط جميع المعايرات إلى 0');
}

async function loadCommunesForWilaya(wilayaCode, selectedCode) {
  const sel = document.getElementById('selectedCommuneCode');
  sel.innerHTML = '<option value="">جاري تحميل البلديات...</option>';
  try {
    const res = await fetch('/api/communes?wilaya=' + encodeURIComponent(wilayaCode));
    const data = await res.json();
    COMMUNES_CACHE = Array.isArray(data.communes) ? data.communes : [];
    sel.innerHTML = '<option value="">مركز الولاية (الافتراضي)</option>' +
      COMMUNES_CACHE.map(c => `<option value="\${c.code}">\${c.nameAr}</option>`).join('');
    if (selectedCode) sel.value = String(selectedCode);
  } catch (_) {
    sel.innerHTML = '<option value="">مركز الولاية (الافتراضي)</option>';
  }
}

async function unlockWithPin() {
  const pin = document.getElementById('loginPin').value.trim();
  if (!/^\\d{4}\$/.test(pin)) { showToast('أدخل 4 أرقام صحيحة', true); return; }
  SAVED_PIN = pin;
  try { localStorage.setItem('mosque_admin_pin', pin); } catch (_) {}
  const ok = await fetchSettings();
  if (ok) {
    document.getElementById('authBar').classList.remove('show');
    showToast('✓ تم فتح لوحة التحكم');
  } else {
    showToast('رمز PIN غير صحيح', true);
  }
}

async function fetchStatus() {
  try {
    const res = await fetch('/api/status?token=' + encodeURIComponent(TOKEN));
    if (!res.ok) return;
    const d = await res.json();
    const badge = document.getElementById('tvConnectionBadge');
    badge.className = 'conn-pill';
    badge.innerHTML = '<span class="dot"></span> متصل';
    document.getElementById('stTime').textContent = d.effectiveTime || '--:--:--';
    document.getElementById('stState').textContent = d.displayStateAr || 'الرئيسية';
    document.getElementById('stNextPrayer').textContent = d.nextPrayerAr || '--';
    document.getElementById('stCountdown').textContent = formatCountdown(d.countdownSeconds || 0);
    if (d.mosqueName) document.getElementById('headerMosqueName').textContent = '🕌 ' + d.mosqueName;
    if (d.hijriDate) {
      document.getElementById('headerDate').textContent =
        d.hijriDate + (d.gregorianDate ? '  •  ' + d.gregorianDate : '');
    }
    document.getElementById('simStopBtn').classList.toggle('show', !!d.isSimulationActive);
    if (d.prayers) renderPrayers(d.prayers);
  } catch (_) {
    const badge = document.getElementById('tvConnectionBadge');
    badge.className = 'conn-pill offline';
    badge.innerHTML = '<span class="dot"></span> غير متصل';
  }
}

async function fetchSettings() {
  try {
    const res = await fetch('/api/settings?token=' + encodeURIComponent(TOKEN), { headers: authHeaders() });
    if (res.status === 403) { document.getElementById('authBar').classList.add('show'); return false; }
    if (!res.ok) return false;
    document.getElementById('authBar').classList.remove('show');
    const { settings } = await res.json();
    if (!settings) return false;
    CURRENT_SETTINGS = settings;

    document.getElementById('mosqueName').value = settings.mosqueName || '';
    document.getElementById('marqueeText').value = settings.marqueeText || '';
    document.getElementById('quickMarquee').value = settings.marqueeText || '';
    document.getElementById('selectedWilayaCode').value = settings.selectedWilayaCode || 16;
    document.getElementById('tickerCategory').value = settings.tickerCategory || 'all';
    await loadCommunesForWilaya(settings.selectedWilayaCode || 16, settings.selectedCommuneCode);

    if (settings.iqamahDelays) {
      CURRENT_IQAMAH = {
        fajr: settings.iqamahDelays.fajr || 20,
        dhuhr: settings.iqamahDelays.dhuhr || 15,
        asr: settings.iqamahDelays.asr || 15,
        maghrib: settings.iqamahDelays.maghrib || 5,
        isha: settings.iqamahDelays.isha || 15,
        jumuah: settings.iqamahDelays.jumuah || 40,
        fixedTimes: { ...(settings.iqamahDelays.fixedTimes || {}) }
      };
      renderIqamahEditor();
    }
    if (settings.offsets) CURRENT_OFFSETS = { ...CURRENT_OFFSETS, ...settings.offsets };

    const blk = settings.blackoutDurationMinutes || 20;
    document.getElementById('blackoutDurationMinutes').value = blk;
    document.getElementById('blackoutDurationMinutesVal').textContent = blk;
    const adh = settings.adhkarDurationMinutes || 7;
    document.getElementById('adhkarDurationMinutes').value = adh;
    document.getElementById('adhkarDurationMinutesVal').textContent = adh;
    selectHijri(settings.hijriOffsetDays || 0);

    const pct = Math.round((settings.uiScaleFactor || 1.0) * 100);
    document.getElementById('uiScaleSlider').value = pct;
    document.getElementById('scaleLabel').textContent = pct + '%';
    document.getElementById('showSeconds').checked = settings.showSeconds !== false;
    document.getElementById('showGregorianDate').checked = settings.showGregorianDate !== false;
    document.getElementById('showFastingTimes').checked = settings.showFastingTimes !== false;
    document.getElementById('blackoutDimMode').checked = !!settings.blackoutDimMode;

    renderAppearanceCards();
    return true;
  } catch (e) {
    return false;
  }
}

function applyAnnouncementPreset(text) {
  document.getElementById('quickMarquee').value = text;
}

async function publishQuickAnnouncement() {
  const txt = document.getElementById('quickMarquee').value.trim();
  const ok = await patchSettings({ marqueeText: txt }, '✓ تم نشر الإعلان على شاشة المسجد فوراً');
  if (ok) document.getElementById('marqueeText').value = txt;
}

async function sendAction(action, extra = {}) {
  try {
    const res = await fetch('/api/action', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ action, token: TOKEN, pin: SAVED_PIN, ...extra })
    });
    const d = await res.json();
    if (res.ok) {
      showToast(d.message || '✓ تم تنفيذ الأمر');
      fetchStatus();
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(d.error || 'فشل تنفيذ الأمر', true);
    }
  } catch (_) {
    showToast('تعذر الاتصال بشاشة التلفاز', true);
  }
}

function triggerSimIqamah() {
  const prayer = document.getElementById('simPrayer').value;
  const mins = parseInt(document.getElementById('simMinutes').value, 10) || 3;
  sendAction('simulateState', { state: 'iqamahCountdown', prayer, seconds: mins * 60 });
}

function triggerSimAdhan() {
  const prayer = document.getElementById('simPrayer').value;
  sendAction('simulateState', { state: 'adhanAlert', prayer, seconds: 90 });
}

async function saveSettings(e) {
  e.preventDefault();
  const communeVal = document.getElementById('selectedCommuneCode').value;
  const communeCode = communeVal ? parseInt(communeVal, 10) : null;
  const communeObj = communeCode ? COMMUNES_CACHE.find(c => c.code === communeCode) : null;
  const newPin = document.getElementById('pinCode').value.trim();

  const payload = {
    mosqueName: document.getElementById('mosqueName').value.trim(),
    marqueeText: document.getElementById('marqueeText').value.trim(),
    selectedWilayaCode: parseInt(document.getElementById('selectedWilayaCode').value, 10),
    selectedCommuneCode: communeCode,
    selectedCommuneName: communeObj ? communeObj.nameAr : null,
    clearCommune: !communeCode,
    tickerCategory: document.getElementById('tickerCategory').value,
    blackoutDurationMinutes: parseInt(document.getElementById('blackoutDurationMinutes').value, 10),
    adhkarDurationMinutes: parseInt(document.getElementById('adhkarDurationMinutes').value, 10),
    hijriOffsetDays: parseInt(document.getElementById('hijriOffsetDays').value, 10),
    iqamahDelays: CURRENT_IQAMAH,
    offsets: CURRENT_OFFSETS
  };
  if (newPin) payload.pinCode = newPin;

  const ok = await patchSettings(payload, '✓ تم حفظ جميع الإعدادات وتحديث شاشة المسجد');
  if (ok) {
    if (newPin) {
      SAVED_PIN = newPin;
      try { localStorage.setItem('mosque_admin_pin', newPin); } catch (_) {}
      document.getElementById('pinCode').value = '';
    }
    document.getElementById('quickMarquee').value = payload.marqueeText;
  }
}

initStaticUI();
fetchSettings();
fetchStatus();
setInterval(fetchStatus, 3000);
</script>
</body>
</html>''';
}
