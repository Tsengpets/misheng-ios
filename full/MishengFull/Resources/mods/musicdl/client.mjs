// android/app/src/main/assets/mods/musicdl/client.mjs
// musicdl 2.1 for Folia Android — a pure-client Folium 2 mod.
// It registers seven Folium sources (migu / kuwo / qq / kugou / qianqian /
// netease / local) and one full-page home tab. The source clients are a Go port
// of CharlesPikachu/musicdl; all network work goes through the bundled loopback
// service on 127.0.0.1:5098 via folium.net.fetch.

const BASE = 'http://127.0.0.1:5098';

const SOURCE_META = {
    migu: { name: '咪咕音乐', short: '咪咕', mark: '咪', color: '#ff6b5e' },
    kuwo: { name: '酷我音乐', short: '酷我', mark: '酷', color: '#f6b73c' },
    qq: { name: 'QQ 音乐', short: 'QQ', mark: 'Q', color: '#39c5bb' },
    kugou: { name: '酷狗音乐', short: '酷狗', mark: 'K', color: '#4aa3ff' },
    qianqian: { name: '千千音乐', short: '千千', mark: '千', color: '#56c7a8' },
    netease: { name: '网易云音乐', short: '网易云', mark: '云', color: '#e65050' },
    local: { name: 'musicdl 已下载', short: '已下载', mark: '下', color: '#9fd6a8' },
};

const REMOTE_SOURCES = ['migu', 'kuwo', 'qq', 'kugou', 'qianqian', 'netease'];
const ALL_SOURCES = ['migu', 'kuwo', 'qq', 'kugou', 'qianqian', 'netease', 'local'];

const DEFAULT_QUALITIES = {
    migu: [
        { value: 'lossless', label: '无损音质', format: 'flac', vip: true },
        { value: 'high', label: '高品质 320k', format: 'mp3', bitrate: 320 },
        { value: 'standard', label: '标准音质 128k', format: 'mp3', bitrate: 128 },
        { value: 'low', label: '低品质 64k', format: 'mp3', bitrate: 64 },
    ],
    kuwo: [
        { value: 'hires', label: 'Hi-Res 无损', format: 'flac' },
        { value: 'high', label: '高品质 320k', format: 'mp3', bitrate: 320 },
        { value: 'standard', label: '标准音质 128k', format: 'mp3', bitrate: 128 },
    ],
    qq: [
        { value: 'lossless', label: '无损 FLAC', format: 'flac', vip: true },
        { value: 'high', label: '高品质 320k', format: 'mp3', bitrate: 320 },
        { value: 'standard', label: '标准音质 128k', format: 'mp3', bitrate: 128 },
    ],
    kugou: [
        { value: 'lossless', label: '无损 FLAC', format: 'flac', vip: true },
        { value: 'high', label: '高品质 320k', format: 'mp3', bitrate: 320 },
        { value: 'standard', label: '标准音质 128k', format: 'mp3', bitrate: 128 },
    ],
    qianqian: [
        { value: 'lossless', label: '无损 FLAC', format: 'flac', vip: true },
        { value: 'high', label: '高品质 320k', format: 'mp3', bitrate: 320 },
        { value: 'standard', label: '标准音质 128k', format: 'mp3', bitrate: 128 },
    ],
    netease: [
        { value: 'high', label: '高品质 320k', format: 'mp3', bitrate: 320 },
        { value: 'higher', label: '较高品质 192k', format: 'mp3', bitrate: 192 },
        { value: 'standard', label: '标准音质 128k', format: 'mp3', bitrate: 128 },
    ],
};

const FOLIA_QUALITY_ORDER = ['standard', 'high', 'lossless', 'hires'];

const SUGGESTIONS = ['晴天', '周杰伦', '林俊杰', '陈奕迅', '邓紫棋', '五月天'];

const CSS = `
.md-root {
  --md-bg: #09090b;
  --md-text: #f4f4f5;
  --md-muted: rgba(244, 244, 245, .72);
  --md-dim: rgba(244, 244, 245, .47);
  --md-faint: rgba(244, 244, 245, .3);
  --md-line: rgba(255, 255, 255, .085);
  --md-line-strong: rgba(255, 255, 255, .17);
  --md-surface: rgba(255, 255, 255, .043);
  --md-surface-2: rgba(255, 255, 255, .07);
  --md-primary: #f4f4f5;
  --md-primary-ink: #111114;
  --md-green: #8fe0ad;
  --md-danger: #ff8b80;
  --md-sans: 'Inter', 'Folia Noto Sans SC', 'Noto Sans CJK SC', 'PingFang SC', 'Microsoft YaHei', system-ui, sans-serif;
  --md-mono: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
  position: relative;
  display: flex;
  flex-direction: column;
  width: 100%;
  height: 100%;
  min-height: 0;
  overflow: hidden;
  isolation: isolate;
  color: var(--md-text);
  background: var(--md-bg);
  font-family: var(--md-sans);
  -webkit-font-smoothing: antialiased;
  -webkit-tap-highlight-color: transparent;
  text-align: left;
}
.md-root *, .md-root *::before, .md-root *::after { box-sizing: border-box; }
.md-root [hidden] { display: none !important; }
.md-root button { font-family: inherit; }
.md-root button:focus-visible {
  outline: 2px solid rgba(255, 255, 255, .55);
  outline-offset: 2px;
}
.md-bg {
  position: absolute; inset: 0; z-index: -1; pointer-events: none;
  background:
    radial-gradient(900px 540px at 50% -16%, rgba(255, 255, 255, .07), transparent 64%),
    radial-gradient(760px 620px at 102% 110%, rgba(255, 255, 255, .035), transparent 60%),
    #09090b;
}
.md-bg::before {
  content: ''; position: absolute; inset: 0; opacity: .7;
  background-image:
    linear-gradient(rgba(255, 255, 255, .026) 1px, transparent 1px),
    linear-gradient(90deg, rgba(255, 255, 255, .026) 1px, transparent 1px);
  background-size: 66px 66px;
  -webkit-mask-image: linear-gradient(180deg, rgba(0, 0, 0, .9), transparent 62%);
  mask-image: linear-gradient(180deg, rgba(0, 0, 0, .9), transparent 62%);
}
.md-bg::after {
  content: ''; position: absolute; inset: 0; opacity: .04; mix-blend-mode: overlay;
  background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='140' height='140'%3E%3Cfilter id='n'%3E%3CfeTurbulence type='fractalNoise' baseFrequency='.9' numOctaves='2' stitchTiles='stitch'/%3E%3C/filter%3E%3Crect width='100%25' height='100%25' filter='url(%23n)'/%3E%3C/svg%3E");
}
.md-header {
  flex: none; position: relative; z-index: 5;
  padding: calc(14px + env(safe-area-inset-top, 0px)) clamp(16px, 4.2vw, 34px) 0;
}
.md-topbar, .md-tabs { width: 100%; max-width: 1040px; margin-left: auto; margin-right: auto; }
.md-topbar { display: flex; align-items: center; justify-content: space-between; gap: 10px; }
.md-brand { display: flex; align-items: center; gap: 11px; min-width: 0; }
.md-brand-disc, .md-brand-mark {
  position: relative; flex: none; width: 38px; height: 38px; border-radius: 13px;
  display: grid; place-items: center; color: #f4f4f5;
  background: linear-gradient(145deg, rgba(255, 255, 255, .15), rgba(255, 255, 255, .045));
  border: 1px solid rgba(255, 255, 255, .13);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, .16), 0 10px 24px rgba(0, 0, 0, .32);
}
.md-brand-disc::before, .md-brand-disc::after { display: none; }
.md-brand-text { min-width: 0; }
.md-brand h1 {
  margin: 0; font-family: var(--md-sans); font-weight: 600; font-size: 22px; line-height: 1.05;
  letter-spacing: -.025em; color: var(--md-text);
}
.md-brand p { margin: 5px 0 0; font-size: 10px; letter-spacing: .02em; color: var(--md-dim); white-space: nowrap; }
.md-top-actions { display: flex; align-items: center; gap: 6px; flex: none; }
.md-status-pill {
  display: inline-flex; align-items: center; gap: 6px; height: 32px; padding: 0 11px;
  border-radius: 999px; border: 1px solid var(--md-line); background: var(--md-surface);
  color: var(--md-dim); font-size: 11px; line-height: 1; cursor: pointer; white-space: nowrap;
  transition: background .18s, color .18s, border-color .18s;
}
.md-status-pill:hover { background: var(--md-surface-2); color: var(--md-muted); border-color: var(--md-line-strong); }
.md-status-dot { width: 6px; height: 6px; border-radius: 50%; background: rgba(255, 255, 255, .45); flex: none; }
.md-status-pill[data-state="online"] .md-status-dot { background: var(--md-green); box-shadow: 0 0 0 3px rgba(143, 224, 173, .12); }
.md-status-pill[data-state="offline"] .md-status-dot { background: var(--md-danger); box-shadow: 0 0 0 3px rgba(255, 139, 128, .12); }
.md-status-pill[data-state="connecting"] .md-status-dot { animation: md-pulse 1.2s ease-in-out infinite; }
.md-icon-btn {
  width: 36px; height: 36px; display: grid; place-items: center; border-radius: 50%;
  border: 1px solid transparent; background: transparent; color: var(--md-dim); cursor: pointer;
  transition: background .18s, color .18s, transform .16s, border-color .18s;
}
.md-icon-btn:hover { background: var(--md-surface-2); border-color: var(--md-line); color: var(--md-text); }
.md-icon-btn:active { transform: scale(.94); }
.md-tabs {
  display: flex; gap: 4px; margin-top: 15px; padding: 4px;
  border-radius: 999px; border: 1px solid var(--md-line);
  background: rgba(255, 255, 255, .04);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, .045), 0 16px 40px rgba(0, 0, 0, .22);
  backdrop-filter: blur(20px); -webkit-backdrop-filter: blur(20px);
}
.md-tab {
  position: relative; flex: 1; display: inline-flex; align-items: center; justify-content: center; gap: 7px;
  height: 38px; border: 0; border-radius: 999px; background: transparent; color: var(--md-dim);
  font-size: 13px; font-weight: 500; letter-spacing: .01em; cursor: pointer;
  transition: background .2s, color .2s, box-shadow .2s;
}
.md-tab:hover { color: var(--md-muted); }
.md-tab.active {
  color: var(--md-text);
  background: rgba(255, 255, 255, .105);
  box-shadow: inset 0 0 0 1px rgba(255, 255, 255, .1), 0 6px 18px rgba(0, 0, 0, .2);
}
.md-tab.active svg { color: var(--md-text); }
.md-badge {
  min-width: 16px; height: 16px; padding: 0 4px; border-radius: 999px; display: inline-grid; place-items: center;
  background: var(--md-primary); color: var(--md-primary-ink); font-size: 9.5px; font-weight: 700; line-height: 1;
}
.md-scroll {
  flex: 1; min-height: 0; overflow-y: auto; overflow-x: hidden; -webkit-overflow-scrolling: touch;
  padding: 16px clamp(16px, 4.2vw, 34px) calc(34px + env(safe-area-inset-bottom, 0px));
  scrollbar-width: none;
}
.md-scroll::-webkit-scrollbar { display: none; }
.md-view { width: 100%; max-width: 1040px; margin: 0 auto; animation: md-fade .28s ease both; }

/* ---------- search ---------- */
.md-search-box {
  display: flex; align-items: center; gap: 8px; height: 54px; padding: 0 6px 0 16px;
  border-radius: 999px; border: 1px solid var(--md-line);
  background: linear-gradient(180deg, rgba(255, 255, 255, .06), rgba(255, 255, 255, .035));
  box-shadow: 0 18px 48px rgba(0, 0, 0, .3), inset 0 1px 0 rgba(255, 255, 255, .055);
  backdrop-filter: blur(20px); -webkit-backdrop-filter: blur(20px);
  transition: border-color .2s, box-shadow .2s;
}
.md-search-box:focus-within {
  border-color: rgba(255, 255, 255, .22);
  box-shadow: 0 18px 50px rgba(0, 0, 0, .34), 0 0 0 3px rgba(255, 255, 255, .055), inset 0 1px 0 rgba(255, 255, 255, .07);
}
.md-search-ico { color: var(--md-dim); flex: none; display: grid; place-items: center; }
.md-search-box input {
  flex: 1; min-width: 0; height: 100%; border: 0; outline: 0; background: transparent;
  color: var(--md-text); font-family: var(--md-sans); font-size: 15px; line-height: 1.2;
  caret-color: var(--md-text);
}
.md-search-box input::placeholder { color: var(--md-faint); }
.md-search-clear {
  flex: none; width: 28px; height: 28px; display: grid; place-items: center; border: 0; border-radius: 50%;
  background: var(--md-surface-2); color: var(--md-dim); cursor: pointer; padding: 0;
}
.md-search-go {
  flex: none; width: 42px; height: 42px; display: grid; place-items: center; border: 0; border-radius: 50%;
  background: var(--md-primary); color: var(--md-primary-ink); cursor: pointer;
  box-shadow: 0 6px 20px rgba(0, 0, 0, .38), inset 0 -1px 0 rgba(0, 0, 0, .12);
  transition: transform .16s, background .18s;
}
.md-search-go:hover { background: #fff; }
.md-search-go:active { transform: scale(.94); }
.md-source-row { display: flex; align-items: center; gap: 8px; margin-top: 11px; }
.md-source-chips {
  flex: 1; min-width: 0; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 6px;
}
.md-source-chip {
  min-width: 0; display: inline-flex; align-items: center; justify-content: center; gap: 6px; height: 32px; padding: 0 6px;
  border-radius: 999px; border: 1px solid transparent; background: rgba(255, 255, 255, .03);
  color: var(--md-dim); font-size: 12px; font-weight: 500; line-height: 1; cursor: pointer; white-space: nowrap;
  transition: background .18s, color .18s, border-color .18s, transform .15s;
}
.md-source-chip:active { transform: scale(.96); }
.md-source-chip .md-mark {
  width: 17px; height: 17px; border-radius: 50%; display: grid; place-items: center; flex: none;
  background: var(--chip-color); color: #111114; font-size: 9px; font-weight: 700; opacity: .88;
  box-shadow: inset 0 0 0 1px rgba(255, 255, 255, .18);
}
.md-source-chip.active {
  color: var(--md-text); border-color: rgba(255, 255, 255, .18);
  background: rgba(255, 255, 255, .095);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, .06), 0 4px 16px rgba(0, 0, 0, .18);
}
.md-source-chip.active .md-mark { opacity: 1; box-shadow: 0 0 0 2px rgba(255, 255, 255, .1), inset 0 0 0 1px rgba(255, 255, 255, .2); }
.md-quality-pill {
  flex: none; display: inline-flex; align-items: center; gap: 5px; height: 34px; padding: 0 9px 0 11px;
  max-width: 122px; border-radius: 999px; border: 1px solid var(--md-line);
  background: var(--md-surface); color: var(--md-muted); font-size: 11.5px; font-weight: 500; line-height: 1;
  cursor: pointer; transition: background .18s, border-color .18s;
}
.md-quality-pill:hover { background: var(--md-surface-2); border-color: var(--md-line-strong); color: var(--md-text); }
.md-quality-pill svg { flex: none; color: var(--md-dim); }
.md-quality-pill span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.md-hero { position: relative; margin-top: 22px; padding: 22px 2px 8px; overflow: hidden; }
.md-hero::before {
  content: ''; position: absolute; right: -64px; top: -84px; width: 250px; height: 250px; border-radius: 50%;
  background: repeating-radial-gradient(circle at center, rgba(255, 255, 255, .045) 0 1px, transparent 1px 14px);
  opacity: .8; pointer-events: none; z-index: -1;
}
.md-hero-eyebrow {
  display: inline-flex; align-items: center; gap: 6px; color: var(--md-dim);
  font-size: 10px; font-weight: 600; letter-spacing: .16em; text-transform: uppercase;
}
.md-hero h2 {
  margin: 13px 0 9px; font-family: var(--md-sans); font-weight: 600;
  font-size: clamp(26px, 6vw, 34px); line-height: 1.24; letter-spacing: -.03em; color: var(--md-text);
}
.md-hero > p { margin: 0; max-width: 30em; color: var(--md-dim); font-size: 13px; line-height: 1.75; }
.md-hero-suggest { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 20px; }
.md-chip {
  height: 34px; padding: 0 14px; border-radius: 999px; border: 1px solid var(--md-line);
  background: var(--md-surface); color: var(--md-muted); font-size: 12.5px; line-height: 1; cursor: pointer;
  transition: background .18s, color .18s, border-color .18s, transform .15s;
}
.md-chip:hover { border-color: var(--md-line-strong); color: var(--md-text); background: var(--md-surface-2); }
.md-chip:active { transform: scale(.96); }
.md-history { margin-top: 24px; }
.md-history-label {
  margin-bottom: 9px; font-size: 10px; font-weight: 600; letter-spacing: .14em; text-transform: uppercase; color: var(--md-faint);
}
.md-history-list { display: flex; flex-wrap: wrap; gap: 7px; }
.md-hero-note {
  display: flex; align-items: center; gap: 8px; margin-top: 28px;
  color: var(--md-faint); font-size: 11px; letter-spacing: .02em;
}
.md-hero-note i { width: 18px; height: 1px; background: rgba(255, 255, 255, .18); }
.md-results-head {
  display: flex; align-items: center; justify-content: space-between; gap: 10px; margin: 18px 2px 10px;
}
.md-results-title { display: flex; align-items: baseline; gap: 7px; font-size: 12px; color: var(--md-dim); letter-spacing: .02em; }
.md-results-title b { font-family: var(--md-sans); font-weight: 600; font-size: 17px; line-height: 1.1; color: var(--md-text); letter-spacing: -.015em; }
.md-results-count { font-size: 10.5px; color: var(--md-faint); letter-spacing: .02em; white-space: nowrap; }
.md-song-list { display: flex; flex-direction: column; gap: 6px; }
.md-song {
  display: flex; align-items: center; gap: 4px; padding: 8px; border-radius: 18px;
  border: 1px solid transparent; background: rgba(255, 255, 255, .03);
  transition: background .18s, border-color .18s, transform .15s;
  animation: md-rise .3s ease both; animation-delay: calc(var(--i, 0) * 20ms);
}
.md-song:hover { background: rgba(255, 255, 255, .055); border-color: var(--md-line); }
.md-song:active { transform: scale(.995); }
.md-song-main {
  flex: 1; min-width: 0; display: flex; align-items: center; gap: 11px; padding: 0; border: 0;
  background: transparent; color: inherit; text-align: left; cursor: pointer; font: inherit;
}
.md-cover {
  position: relative; flex: none; overflow: hidden; border-radius: 13px;
  background: linear-gradient(145deg, rgba(255, 255, 255, .11), rgba(255, 255, 255, .035));
  border: 1px solid rgba(255, 255, 255, .085);
}
.md-cover img { display: block; width: 100%; height: 100%; object-fit: cover; }
.md-cover-sm { width: 48px; height: 48px; }
.md-cover-fallback {
  position: absolute; inset: 0; display: none; align-items: center; justify-content: center;
  color: rgba(255, 255, 255, .42);
}
.md-cover.md-cover-broken img { display: none; }
.md-cover.md-cover-broken .md-cover-fallback,
.md-cover.md-cover-empty .md-cover-fallback { display: flex; }
.md-song-info { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 4px; }
.md-song-title {
  font-size: 14.5px; font-weight: 500; line-height: 1.25; color: var(--md-text);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.md-song-sub {
  font-size: 11.5px; line-height: 1.3; color: var(--md-dim);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.md-dot { opacity: .4; margin: 0 2px; }
.md-vip {
  display: inline-block; margin-left: 4px; padding: 1px 4px; border-radius: 4px;
  border: 1px solid rgba(255, 255, 255, .18); color: var(--md-dim);
  font-style: normal; font-size: 8.5px; font-weight: 600; line-height: 1.3; letter-spacing: .04em; vertical-align: 1px;
}
.md-song-dur {
  flex: none; margin-right: 2px; font-size: 11px; color: var(--md-faint);
  font-variant-numeric: tabular-nums;
}
.md-row-btn {
  flex: none; width: 36px; height: 36px; padding: 0; display: grid; place-items: center;
  border-radius: 50%; border: 1px solid transparent; background: transparent; color: var(--md-dim);
  cursor: pointer; transition: background .18s, color .18s, border-color .18s, transform .15s;
}
.md-row-btn:hover { background: var(--md-surface-2); color: var(--md-text); }
.md-row-btn:active { transform: scale(.93); }
.md-row-btn:disabled { opacity: .55; cursor: default; }
.md-play-btn {
  margin-left: 2px; color: var(--md-primary-ink); background: var(--md-primary);
  box-shadow: 0 5px 14px rgba(0, 0, 0, .3), inset 0 -1px 0 rgba(0, 0, 0, .1);
}
.md-play-btn:hover { color: var(--md-primary-ink); background: #fff; }
.md-play-btn.is-busy { opacity: .8; }
.md-dl-btn.is-done { color: var(--md-green); background: rgba(143, 224, 173, .1); border-color: rgba(143, 224, 173, .16); }
.md-dl-btn.is-error { color: var(--md-danger); }
.md-dl-ring {
  display: block; width: 18px; height: 18px; border-radius: 50%;
  background: conic-gradient(var(--md-text) var(--p, 0%), rgba(255, 255, 255, .16) 0);
  -webkit-mask: radial-gradient(farthest-side, transparent calc(100% - 3px), #000 calc(100% - 2.5px));
  mask: radial-gradient(farthest-side, transparent calc(100% - 3px), #000 calc(100% - 2.5px));
}
.md-mini-spinner {
  width: 14px; height: 14px; border-radius: 50%; border: 2px solid rgba(255, 255, 255, .18);
  border-top-color: var(--md-text); animation: md-rotate .9s linear infinite;
}
.md-spin { animation: md-rotate 1s linear infinite; }
.md-skeleton-list { display: flex; flex-direction: column; gap: 8px; margin-top: 18px; }
.md-skeleton {
  height: 64px; border-radius: 18px;
  background: linear-gradient(100deg, rgba(255, 255, 255, .035) 20%, rgba(255, 255, 255, .075) 40%, rgba(255, 255, 255, .035) 60%);
  background-size: 200% 100%; animation: md-shimmer 1.4s linear infinite;
}
.md-empty { display: flex; flex-direction: column; align-items: center; text-align: center; gap: 8px; padding: 44px 16px 28px; color: var(--md-dim); }
.md-empty-icon {
  width: 54px; height: 54px; margin-bottom: 4px; display: grid; place-items: center;
  border-radius: 18px; border: 1px solid var(--md-line); background: var(--md-surface); color: var(--md-muted);
}
.md-empty h3 { margin: 0; font-family: var(--md-sans); font-weight: 600; font-size: 18px; line-height: 1.3; color: var(--md-text); letter-spacing: -.015em; }
.md-empty p { margin: 0; max-width: 25em; font-size: 12.5px; line-height: 1.7; }
.md-retry-btn {
  display: inline-flex; align-items: center; gap: 6px; height: 36px; margin-top: 6px; padding: 0 14px;
  border-radius: 999px; border: 1px solid var(--md-line-strong); background: var(--md-surface);
  color: var(--md-muted); font-size: 12px; cursor: pointer;
}
.md-retry-btn:hover { color: var(--md-text); background: var(--md-surface-2); }

/* ---------- downloads ---------- */
.md-view-head { display: flex; align-items: flex-end; justify-content: space-between; gap: 10px; margin: 4px 2px 16px; }
.md-eyebrow { margin: 0 0 8px; font-size: 9.5px; font-weight: 600; line-height: 1; letter-spacing: .18em; color: var(--md-faint); }
.md-view-head h2 { margin: 0; font-family: var(--md-sans); font-weight: 600; font-size: 24px; line-height: 1.2; color: var(--md-text); letter-spacing: -.025em; }
.md-ghost-btn {
  display: inline-flex; align-items: center; gap: 5px; height: 34px; padding: 0 12px;
  border-radius: 999px; border: 1px solid var(--md-line); background: var(--md-surface);
  color: var(--md-muted); font-size: 11.5px; font-weight: 500; line-height: 1; cursor: pointer;
  transition: background .18s, color .18s;
}
.md-ghost-btn:hover { background: var(--md-surface-2); color: var(--md-text); }
.md-section-head { display: flex; align-items: baseline; justify-content: space-between; gap: 8px; margin: 18px 2px 9px; }
.md-section-head:first-child { margin-top: 0; }
.md-section-head h3 { margin: 0; font-family: var(--md-sans); font-weight: 600; font-size: 16px; color: var(--md-text); letter-spacing: -.015em; }
.md-section-head span { font-size: 10.5px; color: var(--md-faint); letter-spacing: .02em; }
.md-task {
  display: flex; align-items: center; gap: 10px; margin-bottom: 7px; padding: 10px;
  border-radius: 18px; border: 1px solid var(--md-line); background: var(--md-surface);
}
.md-task-main { flex: 1; min-width: 0; }
.md-task-top { display: flex; align-items: baseline; justify-content: space-between; gap: 8px; }
.md-task-title { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 13.5px; font-weight: 500; color: var(--md-text); }
.md-task-pct { flex: none; font-size: 10.5px; color: var(--md-muted); font-variant-numeric: tabular-nums; }
.md-task-sub { margin-top: 3px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 11px; color: var(--md-dim); }
.md-progress { height: 5px; margin: 8px 0 5px; overflow: hidden; border-radius: 999px; background: rgba(255, 255, 255, .08); }
.md-progress i {
  display: block; height: 100%; border-radius: inherit; background: linear-gradient(90deg, rgba(244, 244, 245, .72), #f4f4f5);
  box-shadow: 0 0 10px rgba(255, 255, 255, .2); transition: width .45s ease;
}
.md-task-meta { font-size: 10px; color: var(--md-faint); font-variant-numeric: tabular-nums; }
.md-task-error { margin-top: 5px; font-size: 11px; line-height: 1.5; color: #ffb1a8; }
.md-task-actions { display: flex; align-items: center; gap: 2px; flex: none; }
.md-lib-item {
  display: flex; align-items: center; gap: 10px; margin-bottom: 6px; padding: 8px;
  border-radius: 18px; border: 1px solid transparent; background: rgba(255, 255, 255, .03);
  transition: background .18s, border-color .18s;
}
.md-lib-item:hover { border-color: var(--md-line); background: rgba(255, 255, 255, .052); }
.md-lib-main { flex: 1; min-width: 0; }
.md-lib-title { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 14px; font-weight: 500; color: var(--md-text); }
.md-lib-sub { margin-top: 3px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 11px; color: var(--md-dim); }
.md-lib-tags { display: flex; flex-wrap: wrap; gap: 5px; margin-top: 6px; }
.md-lib-tag {
  padding: 3px 6px; border-radius: 6px; border: 1px solid rgba(255, 255, 255, .055);
  background: rgba(255, 255, 255, .055); color: var(--md-dim); font-size: 9.5px; font-weight: 500; line-height: 1;
}
.md-lib-actions { display: flex; align-items: center; gap: 2px; flex: none; }
.md-row-btn.md-danger:hover { color: var(--md-danger); background: rgba(255, 139, 128, .1); }
.md-row-btn.md-danger.is-confirm {
  width: auto; padding: 0 9px; border-radius: 999px; border-color: rgba(255, 139, 128, .25);
  background: rgba(255, 139, 128, .14); color: #ffc4bd; font-size: 10.5px; font-weight: 500; line-height: 1;
}
.md-path-card {
  display: flex; align-items: center; gap: 10px; margin-top: 18px; padding: 12px 14px;
  border-radius: 18px; border: 1px dashed var(--md-line); background: rgba(255, 255, 255, .022);
}
.md-path-card > svg, .md-path-card > span > svg { flex: none; color: var(--md-dim); }
.md-path-text { flex: 1; min-width: 0; }
.md-path-label { margin-bottom: 4px; font-size: 10px; font-weight: 500; line-height: 1; letter-spacing: .06em; color: var(--md-faint); }
.md-path-value {
  font-family: var(--md-mono); font-size: 10.5px; line-height: 1.45; color: var(--md-dim);
  word-break: break-all; max-height: 3em; overflow: hidden;
}

/* ---------- playlist ---------- */
.md-import-card {
  padding: 18px; border-radius: 26px; border: 1px solid var(--md-line);
  background: linear-gradient(180deg, rgba(255, 255, 255, .058), rgba(255, 255, 255, .028));
  box-shadow: 0 20px 50px rgba(0, 0, 0, .26), inset 0 1px 0 rgba(255, 255, 255, .045);
}
.md-import-top { display: flex; align-items: center; gap: 10px; }
.md-import-icon {
  width: 36px; height: 36px; flex: none; display: grid; place-items: center; border-radius: 12px;
  border: 1px solid rgba(255, 255, 255, .12); background: rgba(255, 255, 255, .07); color: var(--md-text);
}
.md-import-title { font-family: var(--md-sans); font-size: 16px; font-weight: 600; color: var(--md-text); letter-spacing: -.015em; }
.md-import-desc { margin: 10px 0 0; color: var(--md-dim); font-size: 12px; line-height: 1.7; }
.md-import-card textarea {
  display: block; width: 100%; min-height: 82px; margin-top: 12px; padding: 12px 13px; resize: none;
  border-radius: 16px; border: 1px solid var(--md-line); outline: none; background: rgba(0, 0, 0, .28);
  color: var(--md-text); font-family: var(--md-sans); font-size: 13px; line-height: 1.65;
  caret-color: var(--md-text); transition: border-color .2s, box-shadow .2s;
}
.md-import-card textarea:focus { border-color: rgba(255, 255, 255, .24); box-shadow: 0 0 0 3px rgba(255, 255, 255, .05); }
.md-import-card textarea::placeholder { color: var(--md-faint); }
.md-import-foot { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-top: 11px; }
.md-import-hint { color: var(--md-faint); font-size: 10.5px; line-height: 1.5; }
.md-primary-btn {
  flex: none; display: inline-flex; align-items: center; justify-content: center; gap: 6px;
  height: 40px; padding: 0 16px; border: 0; border-radius: 999px;
  background: var(--md-primary); color: var(--md-primary-ink);
  font-size: 12.5px; font-weight: 600; line-height: 1; cursor: pointer;
  box-shadow: 0 8px 24px rgba(0, 0, 0, .36), inset 0 -1px 0 rgba(0, 0, 0, .12);
  transition: transform .15s, background .18s;
}
.md-primary-btn:hover { background: #fff; }
.md-primary-btn:active { transform: scale(.96); }
.md-primary-btn:disabled { opacity: .48; cursor: default; }
.md-playlist-card {
  margin-top: 15px; padding: 17px; border-radius: 26px; border: 1px solid var(--md-line);
  background: linear-gradient(180deg, rgba(255, 255, 255, .05), rgba(255, 255, 255, .026));
  box-shadow: 0 18px 46px rgba(0, 0, 0, .22);
}
.md-playlist-head { display: flex; align-items: center; gap: 13px; }
.md-playlist-cover { width: 62px; height: 62px; border-radius: 18px; }
.md-playlist-meta { flex: 1; min-width: 0; }
.md-playlist-name { margin: 0 0 5px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-family: var(--md-sans); font-weight: 600; font-size: 20px; line-height: 1.28; color: var(--md-text); letter-spacing: -.025em; }
.md-playlist-sub { font-size: 11px; color: var(--md-dim); }
.md-playlist-actions { display: flex; flex-wrap: wrap; gap: 7px; margin: 14px 0 12px; }
.md-secondary-btn {
  display: inline-flex; align-items: center; justify-content: center; gap: 5px; height: 36px; padding: 0 13px;
  border-radius: 999px; border: 1px solid var(--md-line); background: rgba(255, 255, 255, .045);
  color: var(--md-text); font-size: 11.5px; font-weight: 500; line-height: 1; cursor: pointer;
  transition: background .18s, border-color .18s;
}
.md-secondary-btn:hover { background: rgba(255, 255, 255, .085); border-color: var(--md-line-strong); }
.md-secondary-btn:disabled { opacity: .58; cursor: default; }
.md-secondary-btn.md-cache-action { border-color: rgba(255, 255, 255, .17); background: rgba(255, 255, 255, .075); }
.md-playlist-empty { margin-top: 14px; padding: 18px; border-radius: 20px; border: 1px dashed var(--md-line); color: var(--md-dim); font-size: 12px; line-height: 1.75; text-align: center; }
.md-error-note {
  display: flex; align-items: flex-start; gap: 7px; margin-top: 10px; padding: 10px 12px;
  border-radius: 14px; border: 1px solid rgba(255, 139, 128, .22); background: rgba(255, 139, 128, .07);
  color: #ffc0b8; font-size: 11.5px; line-height: 1.55;
}

/* ---------- playlist cache ---------- */
.md-cache-card {
  margin: 0 0 12px; padding: 14px; border-radius: 20px; border: 1px solid rgba(255, 255, 255, .105);
  background: rgba(255, 255, 255, .055);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, .04);
}
.md-playlist-card > .md-cache-card { margin: 0 0 13px; background: rgba(0, 0, 0, .2); }
.md-cache-head { display: flex; align-items: center; gap: 10px; }
.md-cache-icon {
  width: 34px; height: 34px; flex: none; display: grid; place-items: center; border-radius: 50%;
  border: 1px solid var(--md-line); background: rgba(255, 255, 255, .06); color: var(--md-text);
}
.md-cache-card[data-state="done"] .md-cache-icon { color: var(--md-green); border-color: rgba(143, 224, 173, .2); background: rgba(143, 224, 173, .09); }
.md-cache-card[data-state="canceled"] .md-cache-icon,
.md-cache-card[data-state="error"] .md-cache-icon { color: var(--md-danger); }
.md-cache-main { flex: 1; min-width: 0; }
.md-cache-title { font-size: 13.5px; font-weight: 600; color: var(--md-text); letter-spacing: -.01em; }
.md-cache-sub { margin-top: 3px; font-size: 11px; color: var(--md-dim); line-height: 1.45; }
.md-cache-pct { flex: none; font-size: 11px; color: var(--md-muted); font-variant-numeric: tabular-nums; }
.md-cache-progress { height: 6px; margin-top: 11px; overflow: hidden; border-radius: 999px; background: rgba(255, 255, 255, .085); }
.md-cache-progress i {
  display: block; height: 100%; border-radius: inherit; background: linear-gradient(90deg, rgba(244, 244, 245, .68), #fff);
  box-shadow: 0 0 12px rgba(255, 255, 255, .18); transition: width .45s ease;
}
.md-cache-card[data-state="done"] .md-cache-progress i { background: var(--md-green); box-shadow: 0 0 12px rgba(143, 224, 173, .24); }
.md-cache-foot { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-top: 9px; }
.md-cache-now { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 10.5px; color: var(--md-dim); }
.md-cache-cancel {
  flex: none; height: 28px; padding: 0 11px; border-radius: 999px; border: 1px solid var(--md-line);
  background: transparent; color: var(--md-muted); font-size: 10.5px; font-weight: 500; cursor: pointer;
}
.md-cache-cancel:hover { color: var(--md-text); background: var(--md-surface-2); }
.md-cache-banner { margin-bottom: 14px; }
.md-cache-sheet-hero {
  display: flex; align-items: center; gap: 11px; padding: 10px; margin-bottom: 14px;
  border-radius: 18px; border: 1px solid var(--md-line); background: rgba(255, 255, 255, .035);
}
.md-cache-sheet-hero .md-cover { width: 46px; height: 46px; border-radius: 13px; }
.md-cache-sheet-main { flex: 1; min-width: 0; }
.md-cache-sheet-name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 14px; font-weight: 600; color: var(--md-text); }
.md-cache-sheet-meta { margin-top: 3px; font-size: 11px; color: var(--md-dim); }
.md-sheet-actions { margin-top: 15px; }
.md-sheet-confirm { width: 100%; height: 46px; border-radius: 999px; font-size: 13.5px; }
.md-sheet-note { margin: 9px 0 0; text-align: center; color: var(--md-faint); font-size: 10.5px; line-height: 1.55; }

/* ---------- sheets ---------- */
.md-sheet-layer { position: absolute; inset: 0; z-index: 40; display: flex; align-items: flex-end; justify-content: center; }
.md-sheet-backdrop { position: absolute; inset: 0; background: rgba(0, 0, 0, .68); backdrop-filter: blur(10px); -webkit-backdrop-filter: blur(10px); animation: md-fade .2s ease both; }
.md-sheet {
  position: relative; width: min(560px, 100%); max-height: 86%; overflow-y: auto; scrollbar-width: none;
  padding: 7px 18px calc(20px + env(safe-area-inset-bottom, 0px));
  border-radius: 30px 30px 0 0; border: 1px solid rgba(255, 255, 255, .11); border-bottom: 0;
  background: linear-gradient(180deg, #17171a 0%, #101012 100%);
  box-shadow: 0 -24px 70px rgba(0, 0, 0, .58), inset 0 1px 0 rgba(255, 255, 255, .05);
  animation: md-sheet-up .3s cubic-bezier(.22, .8, .26, 1) both;
}
.md-sheet::-webkit-scrollbar { display: none; }
.md-sheet-grip { width: 38px; height: 4px; margin: 2px auto 15px; border-radius: 999px; background: rgba(255, 255, 255, .2); }
.md-sheet-head { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-bottom: 13px; }
.md-sheet-head h3 { margin: 0; font-family: var(--md-sans); font-weight: 600; font-size: 20px; line-height: 1.3; color: var(--md-text); letter-spacing: -.025em; }
.md-sheet-sub { margin: -5px 0 14px; color: var(--md-dim); font-size: 11.5px; line-height: 1.65; }
.md-sheet-section { margin-top: 16px; }
.md-sheet-label { margin: 0 0 8px; font-size: 10px; font-weight: 600; letter-spacing: .13em; text-transform: uppercase; color: var(--md-faint); }
.md-quality-option {
  display: flex; align-items: center; gap: 11px; width: 100%; margin-bottom: 7px; padding: 13px 13px;
  border-radius: 18px; border: 1px solid var(--md-line); background: rgba(255, 255, 255, .03);
  color: var(--md-text); text-align: left; cursor: pointer; transition: background .18s, border-color .18s;
}
.md-quality-option:hover { background: rgba(255, 255, 255, .055); }
.md-quality-option.active { border-color: rgba(255, 255, 255, .26); background: rgba(255, 255, 255, .08); }
.md-quality-main { flex: 1; min-width: 0; }
.md-quality-name { display: flex; align-items: center; gap: 6px; font-size: 13.5px; font-weight: 500; }
.md-quality-meta { margin-top: 3px; font-size: 10.5px; color: var(--md-dim); }
.md-quality-check { width: 21px; height: 21px; flex: none; display: grid; place-items: center; border-radius: 50%; border: 1px solid var(--md-line); color: transparent; }
.md-quality-option.active .md-quality-check { border-color: var(--md-primary); background: var(--md-primary); color: var(--md-primary-ink); }
.md-setting-row {
  display: flex; align-items: center; gap: 10px; padding: 11px 0;
  border-bottom: 1px solid rgba(255, 255, 255, .065);
}
.md-setting-row:last-child { border-bottom: 0; }
.md-setting-mark { width: 28px; height: 28px; flex: none; display: grid; place-items: center; border-radius: 50%; background: var(--mark-color, #555); color: #111114; font-size: 11px; font-weight: 700; opacity: .9; }
.md-setting-main { flex: 1; min-width: 0; }
.md-setting-name { font-size: 13px; font-weight: 500; color: var(--md-text); }
.md-setting-sub { margin-top: 2px; font-size: 10.5px; color: var(--md-dim); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.md-setting-btn {
  flex: none; height: 32px; padding: 0 12px; border-radius: 999px; border: 1px solid var(--md-line);
  background: rgba(255, 255, 255, .045); color: var(--md-muted); font-size: 11px; cursor: pointer;
}
.md-setting-btn:hover { color: var(--md-text); background: var(--md-surface-2); }
.md-settings-foot { margin-top: 18px; padding-top: 13px; border-top: 1px solid rgba(255, 255, 255, .065); color: var(--md-faint); font-size: 10px; line-height: 1.6; text-align: center; letter-spacing: .02em; }

/* ---------- toast ---------- */
.md-toast-layer {
  position: absolute; left: 0; right: 0; bottom: calc(20px + env(safe-area-inset-bottom, 0px)); z-index: 60;
  display: flex; flex-direction: column; align-items: center; gap: 7px; padding: 0 16px; pointer-events: none;
}
.md-toast {
  max-width: min(92%, 430px); padding: 10px 15px; border-radius: 999px;
  border: 1px solid var(--md-line-strong); background: rgba(24, 24, 28, .94);
  color: var(--md-text); font-size: 12.5px; line-height: 1.45;
  box-shadow: 0 14px 36px rgba(0, 0, 0, .48); backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px);
  animation: md-toast-in .22s ease both;
}
.md-toast[data-type="success"] { border-color: rgba(143, 224, 173, .26); }
.md-toast[data-type="error"] { border-color: rgba(255, 139, 128, .32); color: #ffd8d3; }

@keyframes md-fade { from { opacity: 0; } to { opacity: 1; } }
@keyframes md-rise { from { opacity: 0; transform: translateY(7px); } to { opacity: 1; transform: none; } }
@keyframes md-shimmer { from { background-position: 180% 0; } to { background-position: -20% 0; } }
@keyframes md-rotate { to { transform: rotate(360deg); } }
@keyframes md-pulse { 0%, 100% { opacity: .45; } 50% { opacity: 1; } }
@keyframes md-sheet-up { from { opacity: .4; transform: translateY(28px); } to { opacity: 1; transform: none; } }
@keyframes md-toast-in { from { opacity: 0; transform: translateY(8px) scale(.97); } to { opacity: 1; transform: none; } }

@media (min-width: 760px) {
  .md-header { padding-top: 22px; }
  .md-song { padding: 9px 10px; }
  .md-cover-sm { width: 52px; height: 52px; }
  .md-cover-fallback { font-size: 18px; }
}
@media (max-width: 380px) {
  .md-brand p { display: none; }
  .md-song-dur { display: none; }
  .md-status-pill { padding: 0 8px; font-size: 10.5px; }
}
@media (prefers-reduced-motion: reduce) {
  .md-root *, .md-root *::before, .md-root *::after { animation-duration: .001ms !important; transition-duration: .001ms !important; }
}
`;

const ICON_PATHS = {
    search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.2-3.2"/>',
    x: '<path d="M18 6 6 18M6 6l12 12"/>',
    arrowUp: '<path d="M12 19V5M5 12l7-7 7 7"/>',
    arrowRight: '<path d="M5 12h14M13 6l6 6-6 6"/>',
    play: '<path d="M7 4.5v15l12-7.5-12-7.5Z" fill="currentColor" stroke="none"/>',
    download: '<path d="M12 3v12M7 10l5 5 5-5M5 21h14"/>',
    check: '<path d="m5 12.5 4.2 4.2L19 6.5"/>',
    trash: '<path d="M4 7h16M9 7V4h6v3M6.5 7l.8 13h9.4l.8-13M10 11v5M14 11v5"/>',
    share: '<circle cx="6" cy="12" r="2.2"/><circle cx="18" cy="5.5" r="2.2"/><circle cx="18" cy="18.5" r="2.2"/><path d="m8 11 8-4.5M8 13l8 4.5"/>',
    settings: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .34 1.88l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.7 1.7 0 0 0-1.88-.34 1.7 1.7 0 0 0-1 1.55V21a2 2 0 1 1-4 0v-.09a1.7 1.7 0 0 0-1.1-1.55 1.7 1.7 0 0 0-1.88.34l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.7 1.7 0 0 0 4.6 15a1.7 1.7 0 0 0-1.55-1H3a2 2 0 1 1 0-4h.09A1.7 1.7 0 0 0 4.6 8.9a1.7 1.7 0 0 0-.34-1.88l-.06-.06A2 2 0 1 1 7.03 4.13l.06.06A1.7 1.7 0 0 0 8.97 4.5h.08A1.7 1.7 0 0 0 10 3.05V3a2 2 0 1 1 4 0v.09a1.7 1.7 0 0 0 1 1.55 1.7 1.7 0 0 0 1.88-.34l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.7 1.7 0 0 0-.34 1.88v.08a1.7 1.7 0 0 0 1.55 1H21a2 2 0 1 1 0 4h-.09a1.7 1.7 0 0 0-1.51 1Z"/>',
    music: '<path d="M9 18V5l10-2v13"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="16.5" cy="16" r="2.5"/>',
    sparkles: '<path d="m12 3 1.3 4.2L17 8.5l-3.7 1.3L12 14l-1.3-4.2L7 8.5l3.7-1.3L12 3ZM19 14l.8 2.2L22 17l-2.2.8L19 20l-.8-2.2L16 17l2.2-.8L19 14ZM5 14l.7 2L8 16.7l-2.3.8L5 19.5l-.7-2L2 16.7l2.3-.7L5 14Z"/>',
    sliders: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
    chevronDown: '<path d="m6 9 6 6 6-6"/>',
    refresh: '<path d="M20 11a8 8 0 0 0-14.9-3M4 4v4h4M4 13a8 8 0 0 0 14.9 3M20 20v-4h-4"/>',
    list: '<path d="M8 6h12M8 12h12M8 18h12"/><circle cx="4" cy="6" r="1" fill="currentColor" stroke="none"/><circle cx="4" cy="12" r="1" fill="currentColor" stroke="none"/><circle cx="4" cy="18" r="1" fill="currentColor" stroke="none"/>',
    link: '<path d="M10 13a5 5 0 0 0 7.1.1l2-2A5 5 0 0 0 12 4.1l-1.1 1.1M14 11a5 5 0 0 0-7.1-.1l-2 2A5 5 0 0 0 12 19.9l1.1-1.1"/>',
    folder: '<path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7Z"/>',
    copy: '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h9"/>',
    alert: '<path d="M12 3 2.8 19.5h18.4L12 3Z"/><path d="M12 9v4.5M12 16.7v.3"/>',
    wifiOff: '<path d="M3 3l18 18M8.5 8.7A11 11 0 0 1 21 9M5 12.5a9 9 0 0 1 3-2M1.5 9a15 15 0 0 1 4.2-2.8M12 19.5h.01"/>',
    disc: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="2.5"/><path d="M7 7a7 7 0 0 0-1.5 2.3"/>',
    playList: '<path d="M4 6h11M4 12h8M4 18h6"/><path d="m15 14 5 3-5 3v-6Z" fill="currentColor" stroke="none"/>',
    package: '<path d="M21 8 12 3 3 8v8l9 5 9-5V8Z"/><path d="m3 8 9 5 9-5M12 13v8"/>',
    cloudDown: '<path d="M7 18a5 5 0 0 1-.6-9.96A6.5 6.5 0 0 1 19 9.5a4.5 4.5 0 0 1 .5 8.95"/><path d="M12 12v7M9 16l3 3 3-3"/>',
};

function icon(name, size = 18, strokeWidth = 1.7) {
    const path = ICON_PATHS[name] || '';
    return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${strokeWidth}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">${path}</svg>`;
}

function spinnerSvg(size = 16) {
    return `<svg class="md-spin" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" aria-hidden="true"><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-opacity=".22" stroke-width="2.2"/><path d="M21 12a9 9 0 0 0-9-9" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg>`;
}

const esc = (value) => String(value === null || value === undefined ? '' : value).replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
}[ch]));

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function formatBytes(n) {
    const value = Number(n) || 0;
    if (value <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    let v = value;
    let i = 0;
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i += 1; }
    return `${v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)} ${units[i]}`;
}

function formatDuration(seconds) {
    const s = Math.max(0, Math.round(Number(seconds) || 0));
    if (!s) return '--:--';
    const m = Math.floor(s / 60);
    const sec = s % 60;
    return `${m}:${String(sec).padStart(2, '0')}`;
}

function formatSpeed(bytesPerSec) {
    const v = Number(bytesPerSec) || 0;
    if (v <= 0) return '';
    return `${formatBytes(v)}/s`;
}

// ---------------------------------------------------------------------------
// Playlist cache helpers
// ---------------------------------------------------------------------------

function playlistCacheKey(playlist) {
    if (!playlist) return '';
    const tracks = playlist.tracks || [];
    return `${playlist.source || ''}|${playlist.link || playlist.name || ''}|${tracks.length}`;
}

function cacheJobMatchesPlaylist(job, playlist) {
    return Boolean(job && playlist && job.playlistKey && job.playlistKey === playlistCacheKey(playlist));
}

function isCacheJobActive(job) {
    return Boolean(job && (job.phase === 'queuing' || job.phase === 'running'));
}

function libraryItemKey(item) {
    if (!item || !item.id) return '';
    const source = item.originSource || item.source || '';
    const songId = item.originSongId || item.songId || '';
    if (!source || !songId || source === 'local') return '';
    return `${source}|${songId}`;
}

function findCachedLibraryForDto(dto) {
    if (!dto || dto.source === 'local') return null;
    const key = `${dto.source}|${dto.id}`;
    for (const item of panel.library) {
        if (libraryItemKey(item) === key) return item;
    }
    return null;
}

function cachedKeysForPlaylist(playlist, quality) {
    const wanted = new Set();
    const fallback = (playlist && playlist.source) || 'migu';
    for (const dto of (playlist && playlist.tracks) || []) {
        if (dto && dto.source !== 'local' && dto.id) wanted.add(`${dto.source || fallback}|${dto.id}`);
    }
    const found = new Set();
    for (const item of panel.library) {
        const key = libraryItemKey(item);
        if (!key || !wanted.has(key)) continue;
        if (quality && item.quality !== quality) continue;
        found.add(key);
    }
    return found;
}

function cacheJobStats(job) {
    const total = job ? (job.keys || []).length : 0;
    const stats = { total, done: 0, failed: 0, active: 0, current: '', bytes: 0, percent: 0 };
    if (!job || !total) return stats;
    const wanted = new Set(job.keys);
    const doneKeys = new Set();
    for (const item of panel.library) {
        const key = libraryItemKey(item);
        if (!key || !wanted.has(key)) continue;
        if (item.quality && job.quality && item.quality !== job.quality) continue;
        if (!doneKeys.has(key)) {
            doneKeys.add(key);
            stats.bytes += Number(item.size) || 0;
        }
    }
    const latest = new Map();
    for (const task of panel.tasks) {
        if (!task) continue;
        const key = `${task.source}|${task.songId}`;
        if (!wanted.has(key)) continue;
        if (task.quality && job.quality && task.quality !== job.quality) continue;
        if (!latest.has(key)) latest.set(key, task);
    }
    for (const [key, task] of latest) {
        if (doneKeys.has(key)) continue;
        if (task.status === 'done') {
            doneKeys.add(key);
            stats.bytes += Number(task.size) || 0;
        } else if (task.status === 'error') {
            stats.failed += 1;
        } else if (task.status === 'downloading' || task.status === 'queued') {
            stats.active += 1;
            if (!stats.current && task.status === 'downloading') {
                stats.current = `${task.title || '未知歌曲'}${task.artist ? ` · ${task.artist}` : ''}`;
            }
        }
    }
    stats.done = doneKeys.size;
    stats.failed += Number(job.enqueueFailed) || 0;
    stats.failed = Math.max(stats.failed, Number(job.failedFinal) || 0);
    stats.percent = total ? Math.max(0, Math.min(100, Math.round((stats.done / total) * 100))) : 0;
    return stats;
}

function reconcileCacheJob() {
    const job = panel.playlistCache;
    if (!job || job.phase !== 'running') return;
    const stats = cacheJobStats(job);
    if (stats.active > 0) return;
    // Once every enqueued task is terminal, anything not present in the local
    // library has failed (its task record may already have been pruned).
    const failed = Math.max(stats.failed, Math.max(0, stats.total - stats.done));
    job.failedFinal = failed;
    job.phase = 'done';
    job.finishedAt = Date.now();
    if (!job.notified) {
        job.notified = true;
        if (failed > 0) toast(`《${job.name}》缓存完成 · ${stats.done} 首成功，${failed} 首失败`, 'error');
        else toast(`《${job.name}》已缓存完成 · ${stats.done} 首，可离线播放`, 'success');
    }
}

function cacheActionLabel(playlist) {
    if (!playlist) return '缓存歌单';
    const tracks = playlist.tracks || [];
    const keys = new Set();
    const fallback = playlist.source || 'migu';
    for (const dto of tracks) {
        if (dto && dto.source !== 'local' && dto.id) keys.add(`${dto.source || fallback}|${dto.id}`);
    }
    const cached = cachedKeysForPlaylist(playlist).size;
    if (keys.size && cached >= keys.size) return `已缓存 ${keys.size} 首`;
    if (cached > 0) return `缓存歌单 · ${cached}/${keys.size}`;
    return '缓存歌单';
}

function estimateCacheBytes(playlist, qualityOption) {
    const tracks = (playlist && playlist.tracks) || [];
    if (!tracks.length) return 0;
    let known = 0;
    let counted = 0;
    for (const dto of tracks) {
        const d = Number(dto && dto.duration) || 0;
        if (d > 0) { known += d; counted += 1; }
    }
    const avg = counted > 0 ? known / counted : 215;
    const totalSeconds = known > 0 ? known + (tracks.length - counted) * avg : avg * tracks.length;
    const value = String((qualityOption && qualityOption.value) || '');
    let kbps = Number(qualityOption && qualityOption.bitrate) || 0;
    if (!kbps) {
        if (value === 'hires') kbps = 1500;
        else if (value === 'lossless') kbps = 900;
        else if (value === 'low') kbps = 64;
        else if (value === 'standard') kbps = 128;
        else kbps = 320;
    }
    return Math.round(totalSeconds * (kbps * 1000 / 8) * 1.03);
}

function cacheCardHtml(job) {
    const stats = cacheJobStats(job);
    let state = 'running';
    let title = '正在缓存整张歌单';
    let sub = '';
    let pctText = `${stats.percent}%`;
    let iconName = 'cloudDown';
    let action = '';
    let footText = '';
    if (job.phase === 'queuing') {
        title = '正在准备缓存';
        sub = `${job.qualityLabel || '高品质'} · 正在加入队列 ${job.attempted}/${stats.total} 首`;
        footText = `正在准备整单缓存 · 预计 ${stats.total} 首`;
        action = `<button class="md-cache-cancel" type="button" data-act="cancel-cache">取消</button>`;
    } else if (job.phase === 'running') {
        title = '正在缓存整张歌单';
        sub = `${job.qualityLabel || '高品质'} · 已缓存 ${stats.done}/${stats.total} 首${stats.failed ? ` · ${stats.failed} 首失败` : ''}`;
        footText = stats.current ? `正在缓存：${stats.current}` : (stats.active ? `等待下载 · 队列中 ${stats.active} 首` : '正在整理缓存结果…');
        action = `<button class="md-cache-cancel" type="button" data-act="cancel-cache">取消</button>`;
    } else if (job.phase === 'canceled') {
        state = 'canceled';
        title = '已取消缓存';
        sub = `${job.qualityLabel || '高品质'} · 已缓存 ${stats.done}/${stats.total} 首`;
        pctText = `${stats.percent}%`;
        iconName = 'x';
        footText = '已完成的部分会保留 · 可继续缓存剩余曲目';
        action = `<button class="md-cache-cancel" type="button" data-act="open-cache">继续</button>`;
    } else if (job.phase === 'error') {
        state = 'error';
        title = '缓存没有开始';
        sub = `${job.qualityLabel || '高品质'} · ${job.error || '本地音乐服务暂时不可用'}`;
        pctText = '';
        iconName = 'alert';
        footText = '请确认本地服务在线后重试';
        action = `<button class="md-cache-cancel" type="button" data-act="open-cache">重试</button>`;
    } else if (stats.failed > 0) {
        state = 'error';
        title = '缓存完成，部分失败';
        sub = `${job.qualityLabel || '高品质'} · 成功 ${stats.done}/${stats.total} 首 · ${stats.failed} 首失败`;
        pctText = `${stats.done}/${stats.total}`;
        iconName = 'alert';
        footText = '失败曲目可以重新选择音质再试';
        action = `<button class="md-cache-cancel" type="button" data-act="open-cache">重试失败</button>`;
    } else {
        state = 'done';
        title = '歌单已缓存';
        sub = `${job.qualityLabel || '高品质'} · ${stats.done}/${stats.total} 首${stats.bytes ? ` · 共 ${formatBytes(stats.bytes)}` : ''}`;
        pctText = '100%';
        iconName = 'check';
        footText = '已保存到本机 · 没有网络也能在 Folia 里播放';
        action = `<button class="md-cache-cancel" type="button" data-act="goto-downloads">下载页</button>`;
    }
    return `<div class="md-cache-card" data-state="${state}">
        <div class="md-cache-head">
            <span class="md-cache-icon">${job.phase === 'queuing' ? spinnerSvg(16) : icon(iconName, 16)}</span>
            <div class="md-cache-main">
                <div class="md-cache-title">${esc(title)}</div>
                <div class="md-cache-sub">${esc(sub)}</div>
            </div>
            ${pctText ? `<span class="md-cache-pct">${esc(pctText)}</span>` : ''}
        </div>
        <div class="md-cache-progress"><i style="width:${job.phase === 'done' ? 100 : Math.max(state === 'done' ? 100 : 2, stats.percent)}%"></i></div>
        <div class="md-cache-foot">
            <span class="md-cache-now">${esc(footText)}</span>
            ${action}
        </div>
    </div>`;
}

function scrollCacheCardIntoView(host = 'playlist') {
    setTimeout(() => {
        try {
            const el = panel.root && panel.root.querySelector(`[data-cache-host="${host}"] .md-cache-card`);
            if (el && typeof el.scrollIntoView === 'function') el.scrollIntoView({ behavior: 'smooth', block: 'center' });
        } catch { /* ignore */ }
    }, 90);
}

function updateCacheJobView(light = false) {
    if (!panel.mounted || !panel.root) return;
    if (!light) reconcileCacheJob();
    const job = panel.playlistCache;
    const matches = cacheJobMatchesPlaylist(job, panel.playlist);
    const html = job ? cacheCardHtml(job) : '';
    panel.root.querySelectorAll('[data-cache-host="playlist"]').forEach((el) => {
        el.innerHTML = job && matches ? html : '';
    });
    panel.root.querySelectorAll('[data-cache-host="global"]').forEach((el) => {
        const show = job && !matches && isCacheJobActive(job);
        el.innerHTML = show ? html : '';
    });
    const label = panel.root.querySelector('[data-cache-btn-label]');
    if (label && panel.playlist) label.textContent = cacheActionLabel(panel.playlist);
}

// ---------------------------------------------------------------------------
// Mod-level state (kept across home-tab unmount/mount within the app session)
// ---------------------------------------------------------------------------

let foliumRef = null;

const panel = {
    mounted: false,
    root: null,
    styleEl: null,
    refs: {},
    view: 'search',
    source: 'migu',
    qualityBySource: { migu: 'high', kuwo: 'high', qq: 'high', kugou: 'high', qianqian: 'high', netease: 'high' },
    sourceConfigs: {},
    query: '',
    draftQuery: '',
    results: [],
    searchLoading: false,
    searchError: '',
    searchSeq: 0,
    history: [],
    tasks: [],
    library: [],
    downloadDir: '',
    doneCount: -1,
    playlistInput: '',
    playlistLoading: false,
    playlistError: '',
    playlist: null,
    playlistExpanded: false,
    playlistImporting: false,
    playlistImported: false,
    playlistCache: null,
    libraryLimit: 60,
    sheet: null,
    serverStatus: 'connecting',
    serverPromise: null,
    playBusyKey: '',
    dlRequestKeys: new Set(),
    confirmDeleteId: '',
    downloadsSig: '',
    mountedAt: 0,
    health: null,
    updateImporting: false,
};

const songCache = new Map();       // "source|id" -> dto (remote)
const localLibraryCache = new Map(); // library id -> item
const dtoRegistry = new Map();     // "source|id" -> dto (remote + local)
const pendingQuality = new Map();  // "source|id" -> quality attached when getSong runs
const providerMap = { value: null };

class ApiError extends Error {
    constructor(message, status) {
        super(message);
        this.name = 'ApiError';
        this.status = status || 0;
    }
}

function friendlyNetworkError(error) {
    const msg = String((error && error.message) || error || '');
    if (/timeout|timed out|超时/i.test(msg)) return '请求超时，请检查网络后重试';
    return '无法连接本地音乐服务，请稍后重试';
}

async function api(path, options = {}) {
    const { method = 'GET', body, timeoutMs = 20000 } = options;
    let res;
    try {
        res = await foliumRef.net.fetch(BASE + path, {
            method,
            headers: body !== undefined ? { 'Content-Type': 'application/json' } : undefined,
            body: body !== undefined ? JSON.stringify(body) : undefined,
            timeoutMs,
        });
    } catch (error) {
        throw new ApiError(friendlyNetworkError(error), 0);
    }
    let data = null;
    try { data = await res.json(); } catch { data = null; }
    if (!res.ok) throw new ApiError((data && data.error) || `请求失败（${res.status}）`, res.status);
    if (data && data.error) throw new ApiError(data.error, res.status);
    return data;
}

function defaultQualities(source) {
    return DEFAULT_QUALITIES[source] ? DEFAULT_QUALITIES[source].map((item) => ({ ...item })) : [];
}

function sourceConfig(source) {
    const meta = SOURCE_META[source] || SOURCE_META.migu;
    const config = panel.sourceConfigs[source];
    return {
        id: source,
        name: (config && config.name) || meta.name,
        short: (config && config.short) || meta.short,
        mark: (config && config.mark) || meta.mark,
        color: (config && config.color) || meta.color,
        defaultQuality: (config && config.defaultQuality) || 'high',
        qualities: (config && Array.isArray(config.qualities) && config.qualities.length) ? config.qualities : defaultQualities(source),
    };
}

function qualitiesOf(source) {
    return sourceConfig(source).qualities;
}

function ensureQualitySelections() {
    for (const source of REMOTE_SOURCES) {
        const options = qualitiesOf(source).map((item) => item.value);
        if (!options.includes(panel.qualityBySource[source])) {
            const preferred = ['high', 'standard', sourceConfig(source).defaultQuality];
            const picked = preferred.find((value) => options.includes(value)) || options[0] || 'high';
            panel.qualityBySource[source] = picked;
        }
    }
}

function qualityFor(source) {
    ensureQualitySelections();
    return panel.qualityBySource[source] || 'high';
}

function qualityLabelOf(source, value) {
    const found = qualitiesOf(source).find((item) => item.value === value);
    return found ? found.label : (value || '高品质');
}

function foliaQualityLevels(source) {
    const available = new Set(qualitiesOf(source).map((item) => item.value));
    const list = FOLIA_QUALITY_ORDER.filter((value) => value === 'standard' || value === 'high' || available.has(value));
    return list.length ? list : ['standard', 'high'];
}

function splitArtists(artist) {
    const parts = String(artist || '').split(/\s*(?:、|,|，|&|\/|\|)\s*/).map((name) => name.trim()).filter(Boolean);
    if (!parts.length) parts.push('未知歌手');
    return parts.map((name) => ({ id: name, name }));
}

function cacheDto(dto) {
    if (!dto || !dto.id) return dto;
    const copy = { ...dto, source: dto.source || (dto.raw && dto.raw.Source) || 'migu' };
    const key = `${copy.source}|${copy.id}`;
    dtoRegistry.set(key, copy);
    if (copy.source !== 'local') songCache.set(key, copy);
    else {
        const localId = copy.localId || String(copy.id).replace(/^local:/, '');
        copy.localId = localId;
        dtoRegistry.set(`local|local:${localId}`, copy);
    }
    return copy;
}

function toFoliumSong(dto, quality) {
    if (!dto) return null;
    const source = dto.source || (dto.raw && dto.raw.Source) || 'migu';
    const isLocal = source === 'local';
    const raw = dto.raw ? { ...dto.raw } : {
        ID: isLocal ? `local:${dto.localId}` : dto.id,
        Name: dto.title,
        Artist: dto.artist,
        Album: dto.album,
        Duration: dto.duration || 0,
        Cover: dto.cover || '',
        Source: source,
    };
    const data = { raw, source };
    if (quality) data.quality = quality;
    if (isLocal) data.localId = dto.localId || String(dto.id).replace(/^local:/, '');
    const id = isLocal ? `local:${dto.localId || String(dto.id).replace(/^local:/, '')}` : dto.id;
    return {
        id,
        title: dto.title || '未知歌曲',
        artists: splitArtists(dto.artist),
        album: dto.album ? { id: dto.albumId || dto.album, name: dto.album, coverUrl: dto.cover || undefined } : undefined,
        durationMs: dto.duration ? Number(dto.duration) * 1000 : undefined,
        coverUrl: dto.cover || undefined,
        data,
    };
}

function localItemToDto(item) {
    const localId = item.id;
    const raw = {
        ...(item.raw || {}),
        ID: `local:${localId}`,
        Name: item.title,
        Artist: item.artist,
        Album: item.album || '',
        Duration: item.duration || 0,
        Cover: item.cover || '',
        Source: 'local',
    };
    return cacheDto({
        id: `local:${localId}`,
        localId,
        title: item.title,
        artist: item.artist,
        album: item.album || '',
        duration: item.duration || 0,
        cover: item.cover || '',
        source: 'local',
        ext: item.ext || '',
        raw,
    });
}

function localDtoById(id) {
    const localId = String(id || '').replace(/^local:/, '');
    const item = localLibraryCache.get(localId);
    return item ? localItemToDto(item) : null;
}

// ---------------------------------------------------------------------------
// Folium 2 sources
// ---------------------------------------------------------------------------

function makeSourceDef(localId) {
    const meta = SOURCE_META[localId];
    const isLocal = localId === 'local';
    const capabilities = {};

    if (!isLocal) {
        capabilities['search@1'] = {
            access: 'anonymous',
            searchSongs: async (query, limit, offset) => {
                const data = await api(`/api/search?source=${encodeURIComponent(localId)}&q=${encodeURIComponent(query)}&limit=50`, { timeoutMs: 30000 });
                const dtos = (data.songs || []).map(cacheDto);
                const slice = dtos.slice(offset, offset + limit);
                return {
                    items: slice.map((dto) => toFoliumSong(dto, qualityFor(localId))).filter(Boolean),
                    total: dtos.length,
                    hasMore: offset + limit < dtos.length,
                };
            },
        };
    }

    const getSong = async (id) => {
        if (isLocal) {
            const dto = localDtoById(id);
            return dto ? toFoliumSong(dto, 'lossless') : null;
        }
        const key = `${localId}|${id}`;
        const dto = songCache.get(key) || dtoRegistry.get(key);
        if (!dto) return null;
        return toFoliumSong(dto, pendingQuality.get(key) || qualityFor(localId));
    };

    capabilities['songs@1'] = {
        getSong,
        getSongs: async (ids) => Promise.all(ids.map((id) => getSong(id))),
        songsPerRequest: 40,
    };

    capabilities['playback.audio@1'] = {
        get audioQualityLevels() { return foliaQualityLevels(localId); },
        getAudioSource: async (song, hostQuality) => {
            if (!song) throw new Error('缺少歌曲信息');
            const data = song.data || {};
            const raw = data.raw || {};
            if (isLocal || data.localId) {
                const localIdValue = data.localId || String(song.id || '').replace(/^local:/, '');
                const res = await api('/api/audio', {
                    method: 'POST',
                    body: { source: 'local', id: `local:${localIdValue}`, quality: 'lossless', raw },
                    timeoutMs: 20000,
                });
                if (!res || !res.url) throw new Error('没有找到已下载的歌曲文件');
                return { url: res.url, quality: 'lossless', expiresAt: Date.now() + 3 * 60 * 60 * 1000 };
            }
            const source = data.source || raw.Source || localId;
            let wanted = data.quality || hostQuality || qualityFor(source);
            if (!qualitiesOf(source).some((item) => item.value === wanted)) wanted = qualityFor(source);
            const res = await api('/api/audio', {
                method: 'POST',
                body: { source, id: song.id, quality: wanted, raw },
                timeoutMs: 30000,
            });
            if (!res || !res.url) throw new Error('没有获取到音频地址');
            const allowed = ['standard', 'high', 'ultra', 'lossless', 'hires'];
            const resultQuality = allowed.includes(res.quality) ? res.quality : 'high';
            return { url: res.url, quality: resultQuality, expiresAt: Date.now() + 3 * 60 * 60 * 1000 };
        },
    };

    capabilities['lyrics@1'] = {
        getLyrics: async (song) => {
            if (!song) return null;
            try {
                const data = song.data || {};
                let body;
                if (isLocal || data.localId) body = { localId: data.localId || String(song.id || '').replace(/^local:/, '') };
                else body = { source: data.source || (data.raw && data.raw.Source) || localId, raw: data.raw || {} };
                const res = await api('/api/lyric', { method: 'POST', body, timeoutMs: 16000 });
                const text = String((res && res.lyric) || '').trim();
                if (!text) return null;
                return { main: { format: 'lrc', text } };
            } catch {
                return null;
            }
        },
    };

    return {
        id: localId,
        displayName: { 'zh-CN': `${meta.name} · musicdl`, en: `${meta.name} (musicdl)` },
        shortName: { 'zh-CN': meta.short, en: meta.short },
        mark: { letter: meta.mark, color: meta.color },
        getAvailability: () => ({ configured: true }),
        capabilities,
    };
}

const sourceHandles = [];

function registerSources() {
    for (const id of ALL_SOURCES) {
        try {
            sourceHandles.push(foliumRef.sources.register(makeSourceDef(id)));
        } catch (error) {
            try { foliumRef.log.error(`musicdl source ${id} failed`, error); } catch {}
        }
    }
}

function refreshProviderMap() {
    try {
        const list = foliumRef.omni && foliumRef.omni.listProviders ? foliumRef.omni.listProviders() : [];
        const map = {};
        for (const item of list || []) {
            if (!item || item.origin !== 'mod') continue;
            const id = String(item.providerId || '');
            if (!id.includes('musicdl')) continue;
            const tail = id.split('.').pop();
            if (tail) map[tail] = item.providerId;
        }
        providerMap.value = map;
    } catch {
        providerMap.value = {};
    }
}

function providerIdOf(localSource) {
    if (!providerMap.value) refreshProviderMap();
    return (providerMap.value && providerMap.value[localSource]) || `folium.musicdl.${localSource}`;
}
// ---------------------------------------------------------------------------
// Storage, local service and polling
// ---------------------------------------------------------------------------

let settingsLoaded = false;
let saveTimer = null;
let pollTimer = null;
let activePollSession = 0;

async function loadSettings() {
    if (settingsLoaded) return;
    try {
        const saved = await foliumRef.storage.get('settings');
        if (saved && typeof saved === 'object') {
            if (typeof saved.source === 'string' && REMOTE_SOURCES.includes(saved.source)) panel.source = saved.source;
            if (saved.qualityBySource && typeof saved.qualityBySource === 'object') {
                for (const source of REMOTE_SOURCES) {
                    if (typeof saved.qualityBySource[source] === 'string') panel.qualityBySource[source] = saved.qualityBySource[source];
                }
            }
            if (Array.isArray(saved.history)) {
                panel.history = saved.history.filter((item) => typeof item === 'string' && item.trim()).slice(0, 6);
            }
        }
    } catch { /* settings are best-effort */ }
    settingsLoaded = true;
}

function persistSettings() {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
    saveTimer = setTimeout(() => {
        saveTimer = null;
        try {
            foliumRef.storage.set('settings', {
                source: panel.source,
                qualityBySource: panel.qualityBySource,
                history: panel.history,
            }).catch(() => {});
        } catch { /* ignore */ }
    }, 260);
}

function setServerStatus(status) {
    panel.serverStatus = status;
    if (panel.mounted) updateHeaderStatus();
}

async function pingHealth() {
    try {
        const res = await foliumRef.net.fetch(`${BASE}/api/health`, { timeoutMs: 2200 });
        if (!res.ok) return null;
        return await res.json();
    } catch {
        return null;
    }
}

function kickNativeServer() {
    try {
        const bridge = window.FoliaMusicdlNative;
        if (bridge && typeof bridge.ensureServer === 'function') bridge.ensureServer();
    } catch { /* running outside the Android shell (desktop / tests) */ }
}

async function ensureServer(force = false) {
    if (!force && panel.serverStatus === 'online') return true;
    if (panel.serverPromise) return panel.serverPromise;
    kickNativeServer();
    panel.serverPromise = (async () => {
        setServerStatus('connecting');
        const deadline = Date.now() + (force ? 9000 : 22000);
        while (Date.now() < deadline) {
            const health = await pingHealth();
            if (health && health.ok) {
                panel.health = health;
                setServerStatus('online');
                providerMap.value = null;
                await refreshSources();
                if (panel.sheet && panel.sheet.type === 'settings') renderSheet();
                return true;
            }
            await sleep(650);
        }
        setServerStatus('offline');
        return false;
    })().finally(() => { panel.serverPromise = null; });
    return panel.serverPromise;
}

async function refreshSources() {
    try {
        const data = await api('/api/sources', { timeoutMs: 12000 });
        if (data && Array.isArray(data.sources)) {
            const map = {};
            for (const source of data.sources) {
                if (source && source.id) map[source.id] = source;
            }
            panel.sourceConfigs = map;
            ensureQualitySelections();
            if (panel.mounted) {
                renderSourceChips();
                renderQualityPill();
                renderSheet();
            }
        }
    } catch { /* keep built-in defaults */ }
}

function stopPoll() {
    if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }
    activePollSession += 1;
}

function schedulePoll() {
    stopPoll();
    const session = activePollSession;
    const tick = async () => {
        pollTimer = null;
        if (!panel.mounted || session !== activePollSession) return;
        const busy = panel.tasks.some((task) => task.status === 'queued' || task.status === 'downloading')
            || isCacheJobActive(panel.playlistCache);
        if (panel.serverStatus === 'online') {
            if (busy || panel.view === 'downloads') await refreshDownloads();
        } else if (panel.serverStatus === 'offline') {
            panel.offlineTicks = (panel.offlineTicks || 0) + 1;
            if (panel.offlineTicks % 2 === 0) await ensureServer(true);
        }
        if (!panel.mounted || session !== activePollSession) return;
        const busyNow = panel.tasks.some((task) => task.status === 'queued' || task.status === 'downloading')
            || isCacheJobActive(panel.playlistCache);
        const delay = busyNow ? 900 : (panel.serverStatus === 'offline' ? 3200 : (panel.view === 'downloads' ? 2800 : 9000));
        pollTimer = setTimeout(tick, delay);
    };
    pollTimer = setTimeout(tick, 900);
}

// ---------------------------------------------------------------------------
// Tasks / downloads data
// ---------------------------------------------------------------------------

function findTaskForDto(dto) {
    let fallback = null;
    if (!dto) return null;
    for (const task of panel.tasks) {
        if (task.source !== dto.source || task.songId !== dto.id) continue;
        if (task.status === 'done' || task.status === 'queued' || task.status === 'downloading') return task;
        if (!fallback || task.status === 'error') fallback = task;
    }
    return fallback;
}

function taskCoverUrl(task) {
    const raw = String((task && task.cover) || '');
    if (!raw) return '';
    if (raw.startsWith(BASE) || raw.startsWith('/api/')) return raw;
    return `${BASE}/api/cover?url=${encodeURIComponent(raw)}&source=${encodeURIComponent(task.source || 'migu')}`;
}

async function refreshDownloads(silent = true) {
    if (!foliumRef) return;
    try {
        const data = await api('/api/downloads', { timeoutMs: 12000 });
        panel.tasks = Array.isArray(data.tasks) ? data.tasks : [];
        const done = panel.tasks.filter((task) => task.status === 'done').length;
        const activeTasks = panel.tasks.filter((task) => task.status === 'queued' || task.status === 'downloading').length;
        renderDownloadBadge();
        if (panel.mounted) updateDownloadsView();
        updateSongDownloadButtons();
        updateCacheJobView(true);
        if (!isCacheJobActive(panel.playlistCache) && panel.lastDoneCount !== undefined && done > panel.lastDoneCount) {
            toast('下载完成，已保存到本机', 'success');
        }
        panel.lastDoneCount = done;
        if (panel.lastLibraryDoneCount !== done || (isCacheJobActive(panel.playlistCache) && activeTasks === 0)) {
            panel.lastLibraryDoneCount = done;
            await loadLibrary();
        }
        reconcileCacheJob();
        if (panel.mounted) updateCacheJobView(true);
    } catch (error) {
        if (!silent) toast(error.message || '刷新下载列表失败', 'error');
    }
}

async function loadLibrary() {
    try {
        const data = await api('/api/library', { timeoutMs: 15000 });
        panel.library = Array.isArray(data.items) ? data.items : [];
        panel.downloadDir = data.downloadDir || panel.downloadDir || '';
        localLibraryCache.clear();
        for (const item of panel.library) {
            if (!item || !item.id) continue;
            localLibraryCache.set(item.id, item);
            localItemToDto(item);
        }
        if (panel.mounted) {
            renderDownloadsBody();
            renderPathCard();
            updateCacheJobView(true);
            updateSongDownloadButtons();
            if (panel.sheet && panel.sheet.type === 'settings') renderSheet();
        }
    } catch { /* silent */ }
}

// ---------------------------------------------------------------------------
// HTML templates
// ---------------------------------------------------------------------------

function coverHtml(url, cls = '') {
    const clean = String(url || '').trim();
    const has = Boolean(clean);
    return `<div class="md-cover ${cls} ${has ? '' : 'md-cover-empty'}">${has ? `<img src="${esc(clean)}" alt="" loading="lazy" draggable="false">` : ''}<span class="md-cover-fallback">${icon('music', 17)}</span></div>`;
}

function downloadBtnInner(task, busy) {
    if (busy) return spinnerSvg(14);
    if (task) {
        if (task.status === 'done') return icon('check', 16);
        if (task.status === 'queued') return '<span class="md-mini-spinner"></span>';
        if (task.status === 'downloading') {
            const pct = Math.max(4, Math.min(100, Math.round((Number(task.progress) || 0) * 100)));
            return `<span class="md-dl-ring" style="--p:${pct}%"></span>`;
        }
        if (task.status === 'error') return icon('alert', 15);
    }
    return icon('download', 16);
}

function songRowHtml(dto, options = {}) {
    const key = `${dto.source}|${dto.id}`;
    const cachedItem = findCachedLibraryForDto(dto);
    const task = findTaskForDto(dto) || (cachedItem ? { status: 'done' } : null);
    const busy = panel.dlRequestKeys.has(key);
    const dlClass = task ? (task.status === 'done' ? 'is-done' : (task.status === 'error' ? 'is-error' : '')) : '';
    const index = Math.min(Number(options.index) || 0, 12);
    return `<div class="md-song" data-song-key="${esc(key)}" style="--i:${index}">
        <button class="md-song-main" data-act="play-song" data-key="${esc(key)}" aria-label="播放 ${esc(dto.title)}">
            ${coverHtml(dto.cover, 'md-cover-sm')}
            <span class="md-song-info">
                <span class="md-song-title">${esc(dto.title)}${dto.vip ? '<i class="md-vip">VIP</i>' : ''}</span>
                <span class="md-song-sub">${esc(dto.artist || '未知歌手')}${dto.album ? `<span class="md-dot">·</span>${esc(dto.album)}` : ''}</span>
            </span>
            <span class="md-song-dur">${formatDuration(dto.duration)}</span>
        </button>
        <button class="md-row-btn md-play-btn ${panel.playBusyKey === key ? 'is-busy' : ''}" data-act="play-song" data-key="${esc(key)}" data-play-key="${esc(key)}" aria-label="播放">${panel.playBusyKey === key ? spinnerSvg(15) : icon('play', 15)}</button>
        <button class="md-row-btn md-dl-btn ${dlClass}" data-act="download-song" data-key="${esc(key)}" data-dl-key="${esc(key)}" aria-label="下载" ${busy ? 'disabled' : ''}>${downloadBtnInner(task, busy)}</button>
    </div>`;
}

function idleHeroHtml() {
    const suggest = SUGGESTIONS.map((q) => `<button class="md-chip" data-act="suggest" data-q="${esc(q)}">${esc(q)}</button>`).join('');
    const history = panel.history.length
        ? `<div class="md-history"><div class="md-history-label">最近搜索</div><div class="md-history-list">${panel.history.map((q) => `<button class="md-chip" data-act="suggest" data-q="${esc(q)}">${esc(q)}</button>`).join('')}</div></div>`
        : '';
    return `<div class="md-hero">
        <div class="md-hero-eyebrow">${icon('sparkles', 13)}<span>FOLIA × MUSICDL</span></div>
        <h2>今晚，想听哪一首？</h2>
        <p>搜索、试听、选音质缓存整张歌单，再把歌单搬进 Folia 的墙面。</p>
        <div class="md-hero-suggest">${suggest}</div>
        ${history}
        <div class="md-hero-note"><i></i><span>支持 咪咕 · 酷我 · QQ 音乐 · 网易云 · 酷狗 · 千千</span></div>
    </div>`;
}

function renderSearchBody() {
    if (!panel.mounted) return;
    const body = panel.refs.searchBody;
    if (!body) return;
    if (panel.searchLoading) {
        body.innerHTML = `<div class="md-skeleton-list">${'<div class="md-skeleton"></div>'.repeat(5)}</div>`;
        return;
    }
    if (panel.searchError) {
        body.innerHTML = `<div class="md-empty">
            <div class="md-empty-icon">${icon('alert', 22)}</div>
            <h3>搜索没有成功</h3>
            <p>${esc(panel.searchError)}</p>
            <button class="md-retry-btn" data-act="do-search">${icon('refresh', 14)}<span>再试一次</span></button>
        </div>`;
        return;
    }
    if (panel.query && panel.results.length) {
        const source = sourceConfig(panel.source);
        body.innerHTML = `<div class="md-results-head">
            <div class="md-results-title"><b>搜索结果</b><span>${panel.results.length} 首</span></div>
            <div class="md-results-count">${esc(source.name)}</div>
        </div>
        <div class="md-song-list">${panel.results.map((dto, index) => songRowHtml(dto, { index })).join('')}</div>`;
        return;
    }
    if (panel.query && !panel.results.length) {
        body.innerHTML = `<div class="md-empty">
            <div class="md-empty-icon">${icon('search', 22)}</div>
            <h3>没有找到这首歌</h3>
            <p>换个关键词，或者切换一个音源再试试。有时同一首歌在别的平台会有更完整的版本。</p>
            <button class="md-retry-btn" data-act="clear-search">${icon('x', 14)}<span>换个关键词</span></button>
        </div>`;
        return;
    }
    body.innerHTML = idleHeroHtml();
}

function renderSourceChips() {
    if (!panel.mounted) return;
    const box = panel.refs.sourceChips;
    if (!box) return;
    box.innerHTML = REMOTE_SOURCES.map((id) => {
        const cfg = sourceConfig(id);
        const active = panel.source === id;
        return `<button class="md-source-chip ${active ? 'active' : ''}" data-act="switch-source" data-source="${esc(id)}" aria-pressed="${active ? 'true' : 'false'}">
            <span class="md-mark" style="--chip-color:${cfg.color}">${esc(cfg.mark)}</span><span>${esc(cfg.short)}</span>
        </button>`;
    }).join('');
}

function renderQualityPill() {
    if (!panel.mounted) return;
    const pill = panel.refs.qualityPill;
    if (!pill) return;
    const label = qualityLabelOf(panel.source, qualityFor(panel.source));
    pill.innerHTML = `${icon('sliders', 14)}<span>${esc(label)}</span>${icon('chevronDown', 11)}`;
    pill.title = `${sourceConfig(panel.source).name} · 当前音质`;
}

function updateSearchClear() {
    if (!panel.mounted || !panel.refs.searchClear) return;
    const input = panel.refs.searchInput;
    panel.refs.searchClear.hidden = !(input && input.value.length);
}

function updateHeaderStatus() {
    if (!panel.mounted || !panel.refs.statusPill) return;
    const pill = panel.refs.statusPill;
    const labels = { online: '服务在线', connecting: '启动中', offline: '重试连接' };
    pill.dataset.state = panel.serverStatus;
    pill.innerHTML = `<span class="md-status-dot"></span><span>${labels[panel.serverStatus] || '连接中'}</span>`;
    if (panel.refs.sheetLayer && panel.sheet && panel.sheet.type === 'settings') renderSheet();
}

function taskStatusShort(task) {
    if (task.status === 'downloading') return `${Math.round(Math.max(0, Math.min(1, Number(task.progress) || 0)) * 100)}%`;
    if (task.status === 'queued') return '等待中';
    if (task.status === 'error') return '失败';
    if (task.status === 'canceled') return '已取消';
    return '';
}

function taskMetaText(task) {
    if (task.status === 'downloading') {
        const parts = [];
        if (task.total > 0) parts.push(`${formatBytes(task.bytes)} / ${formatBytes(task.total)}`);
        else if (task.bytes > 0) parts.push(formatBytes(task.bytes));
        if (task.speed > 0) parts.push(formatSpeed(task.speed));
        if (task.qualityLabel) parts.push(task.qualityLabel);
        return parts.join(' · ') || '正在下载…';
    }
    if (task.status === 'queued') return `等待下载…${task.qualityLabel ? ` · ${task.qualityLabel}` : ''}`;
    if (task.status === 'error') return `${task.qualityLabel || '下载失败'} · 可以点右侧重试`;
    if (task.status === 'canceled') return '已取消下载';
    return '';
}

function taskCardHtml(task) {
    const active = task.status === 'queued' || task.status === 'downloading';
    const pct = Math.round(Math.max(0, Math.min(1, Number(task.progress) || 0)) * 100);
    let actions = '';
    if (active) {
        actions = `<button class="md-row-btn" data-act="cancel-task" data-task-id="${esc(task.id)}" aria-label="取消下载">${icon('x', 16)}</button>`;
    } else if (task.status === 'error' || task.status === 'canceled') {
        actions = `<button class="md-row-btn md-play-btn" data-act="retry-task" data-task-id="${esc(task.id)}" aria-label="重试">${icon('refresh', 15)}</button>
            <button class="md-row-btn" data-act="remove-task" data-task-id="${esc(task.id)}" aria-label="移除记录">${icon('trash', 15)}</button>`;
    }
    return `<div class="md-task" data-task-id="${esc(task.id)}">
        ${coverHtml(taskCoverUrl(task), 'md-cover-sm')}
        <div class="md-task-main">
            <div class="md-task-top"><span class="md-task-title">${esc(task.title || '未知歌曲')}</span><span class="md-task-pct">${taskStatusShort(task)}</span></div>
            <div class="md-task-sub">${esc(task.artist || '未知歌手')}</div>
            ${active ? `<div class="md-progress"><i style="width:${task.status === 'queued' ? 0 : Math.max(3, pct)}%"></i></div>` : ''}
            ${task.status === 'error' ? `<div class="md-task-error">${esc(task.error || '下载失败，请重试')}</div>` : ''}
            <div class="md-task-meta">${esc(taskMetaText(task))}</div>
        </div>
        <div class="md-task-actions">${actions}</div>
    </div>`;
}

function libraryCardHtml(item) {
    const confirming = panel.confirmDeleteId === item.id;
    const deleting = panel.deleteBusyId === item.id;
    const playKey = `local|local:${item.id}`;
    const busy = panel.playBusyKey === playKey;
    return `<div class="md-lib-item" data-lib-id="${esc(item.id)}">
        ${coverHtml(item.cover, 'md-cover-sm')}
        <div class="md-lib-main">
            <div class="md-lib-title">${esc(item.title || '未知歌曲')}</div>
            <div class="md-lib-sub">${esc(item.artist || '未知歌手')}${item.album ? `<span class="md-dot">·</span>${esc(item.album)}` : ''}</div>
            <div class="md-lib-tags">
                <span class="md-lib-tag">${esc(item.qualityLabel || '已下载')}</span>
                <span class="md-lib-tag">${esc(String(item.ext || '').toUpperCase() || 'AUDIO')}</span>
                <span class="md-lib-tag">${formatBytes(item.size)}</span>
            </div>
        </div>
        <div class="md-lib-actions">
            <button class="md-row-btn md-play-btn ${busy ? 'is-busy' : ''}" data-act="play-local" data-lib-id="${esc(item.id)}" data-play-key="${esc(playKey)}" aria-label="播放">${busy ? spinnerSvg(15) : icon('play', 15)}</button>
            <button class="md-row-btn" data-act="share-local" data-lib-id="${esc(item.id)}" aria-label="分享或导出">${icon('share', 16)}</button>
            <button class="md-row-btn md-danger ${confirming ? 'is-confirm' : ''}" data-act="delete-local" data-lib-id="${esc(item.id)}" aria-label="删除" ${deleting ? 'disabled' : ''}>${deleting ? spinnerSvg(14) : (confirming ? '确认删除' : icon('trash', 16))}</button>
        </div>
    </div>`;
}

function downloadsSignature() {
    const tasksSig = panel.tasks.map((task) => `${task.id}:${task.status}`).join(',');
    const libSig = panel.library.slice(0, panel.libraryLimit).map((item) => item.id).join(',');
    return `${tasksSig}|${libSig}|${panel.library.length}|${panel.libraryLimit}|${panel.confirmDeleteId}|${panel.deleteBusyId || ''}`;
}

function renderDownloadsBody() {
    if (!panel.mounted) return;
    const body = panel.refs.downloadsBody;
    if (!body) return;
    const queueAll = panel.tasks.filter((task) => ['queued', 'downloading', 'error', 'canceled'].includes(task.status));
    const rank = (task) => (task.status === 'downloading' ? 0 : (task.status === 'error' ? 1 : (task.status === 'queued' ? 2 : 3)));
    const queue = [...queueAll].sort((a, b) => rank(a) - rank(b)).slice(0, 80);
    let html = '';
    if (queue.length) {
        html += `<div class="md-section-head"><h3>下载队列</h3><span>${queueAll.length} 项</span></div><div>${queue.map(taskCardHtml).join('')}</div>`;
        if (queueAll.length > queue.length) {
            html += `<div class="md-cache-now" style="text-align:center;padding:5px 0 2px">当前显示前 ${queue.length} 项，其余 ${queueAll.length - queue.length} 项会在后台继续下载</div>`;
        }
    }
    html += `<div class="md-section-head"><h3>已下载到本机</h3><span>${panel.library.length} 首</span></div>`;
    if (panel.library.length) {
        const shown = panel.library.slice(0, panel.libraryLimit);
        html += `<div>${shown.map(libraryCardHtml).join('')}</div>`;
        if (panel.library.length > shown.length) {
            html += `<div style="display:flex;justify-content:center;margin-top:10px"><button class="md-secondary-btn" type="button" data-act="show-more-library">${icon('chevronDown', 14)}<span>显示更多 · 还有 ${panel.library.length - shown.length} 首</span></button></div>`;
        }
    } else {
        html += `<div class="md-empty" style="padding:28px 12px 20px">
            <div class="md-empty-icon">${icon('download', 22)}</div>
            <h3>还没有下载的歌曲</h3>
            <p>去搜索页挑一首喜欢的歌，或者到歌单页选好音质，整张歌单也能一键缓存到这里。</p>
            <button class="md-retry-btn" data-act="goto-search">${icon('search', 14)}<span>去搜索</span></button>
        </div>`;
    }
    body.innerHTML = html;
    panel.downloadsSig = downloadsSignature();
}

function updateDownloadsView() {
    if (!panel.mounted) return;
    if (panel.downloadsSig !== downloadsSignature()) {
        renderDownloadsBody();
        return;
    }
    const body = panel.refs.downloadsBody;
    if (!body) return;
    const byId = new Map(panel.tasks.map((task) => [task.id, task]));
    body.querySelectorAll('[data-task-id]').forEach((card) => {
        const task = byId.get(card.dataset.taskId);
        if (!task) return;
        const pct = Math.round(Math.max(0, Math.min(1, Number(task.progress) || 0)) * 100);
        const pctEl = card.querySelector('.md-task-pct');
        if (pctEl) pctEl.textContent = taskStatusShort(task);
        const bar = card.querySelector('.md-progress i');
        if (bar) bar.style.width = `${Math.max(3, pct)}%`;
        const meta = card.querySelector('.md-task-meta');
        if (meta) meta.textContent = taskMetaText(task);
        const err = card.querySelector('.md-task-error');
        if (err) err.textContent = task.error || '';
    });
}

function renderDownloadBadge() {
    if (!panel.mounted || !panel.refs.dlBadge) return;
    const active = panel.tasks.filter((task) => task.status === 'queued' || task.status === 'downloading').length;
    panel.refs.dlBadge.hidden = active <= 0;
    panel.refs.dlBadge.textContent = active > 99 ? '99+' : String(active);
}

function renderPathCard() {
    if (!panel.mounted || !panel.refs.pathValue) return;
    panel.refs.pathValue.textContent = panel.downloadDir || '尚未读取到下载路径';
}

function renderPlaylistResult() {
    if (!panel.mounted) return;
    const box = panel.refs.playlistResult;
    const btn = panel.refs.parseBtn;
    if (btn) {
        btn.disabled = panel.playlistLoading;
        btn.innerHTML = panel.playlistLoading
            ? `${spinnerSvg(15)}<span>解析中…</span>`
            : `${icon('sparkles', 16)}<span>解析歌单</span>`;
    }
    if (!box) return;
    if (panel.playlistLoading) {
        box.innerHTML = `<div class="md-playlist-card">
            <div class="md-skeleton" style="height:66px"></div>
            <div class="md-skeleton" style="height:58px;margin-top:8px"></div>
            <div class="md-skeleton" style="height:58px;margin-top:8px"></div>
        </div>`;
        updateCacheJobView(true);
        return;
    }
    if (panel.playlistError) {
        box.innerHTML = `<div class="md-error-note">${icon('alert', 15)}<span>${esc(panel.playlistError)}</span></div>`;
        updateCacheJobView(true);
        return;
    }
    if (!panel.playlist) {
        box.innerHTML = '<div class="md-playlist-empty">解析后的歌单会出现在这里，可以一键播放、导入 Folia，也可以选择音质把整张歌单缓存到本机。</div>';
        updateCacheJobView(true);
        return;
    }
    const pl = panel.playlist;
    const tracks = pl.tracks || [];
    const shown = panel.playlistExpanded ? tracks : tracks.slice(0, 20);
    const meta = SOURCE_META[pl.source] || SOURCE_META.migu;
    box.innerHTML = `<div class="md-playlist-card">
        <div class="md-playlist-head">
            ${coverHtml(tracks[0] ? tracks[0].cover : '', 'md-playlist-cover')}
            <div class="md-playlist-meta">
                <h3 class="md-playlist-name">${esc(pl.name || '导入的歌单')}</h3>
                <div class="md-playlist-sub">${esc(meta.name)}${pl.creator && pl.creator !== meta.name && pl.creator !== meta.short ? ` · ${esc(pl.creator)}` : ''} · ${tracks.length} 首</div>
            </div>
        </div>
        <div class="md-playlist-actions">
            <button class="md-primary-btn" data-act="play-playlist">${icon('play', 14)}<span>全部播放${tracks.length > 50 ? '（前 50 首）' : ''}</span></button>
            <button class="md-secondary-btn md-cache-action" data-act="open-cache">${icon('cloudDown', 14)}<span data-cache-btn-label>${esc(cacheActionLabel(pl))}</span></button>
            <button class="md-secondary-btn" data-act="import-playlist" ${panel.playlistImporting || panel.playlistImported ? 'disabled' : ''}>${panel.playlistImporting ? spinnerSvg(14) : icon(panel.playlistImported ? 'check' : 'folder', 14)}<span>${panel.playlistImporting ? '正在写入…' : (panel.playlistImported ? '已存入 Folia 歌单' : '导入到 Folia 歌单')}</span></button>
        </div>
        <div data-cache-host="playlist"></div>
        <div class="md-song-list">${shown.map((dto, index) => songRowHtml(dto, { index })).join('')}</div>
        ${tracks.length > 20 ? `<div style="display:flex;justify-content:center;margin-top:10px"><button class="md-secondary-btn" data-act="expand-playlist">${icon('chevronDown', 14)}<span>${panel.playlistExpanded ? '收起' : `展开全部 ${tracks.length} 首`}</span></button></div>` : ''}
    </div>`;
    updateCacheJobView(true);
}

function sheetHtml() {
    const sheet = panel.sheet;
    if (!sheet) return '';
    if (sheet.type === 'quality') {
        const cfg = sourceConfig(sheet.source);
        const selected = qualityFor(sheet.source);
        return `<div class="md-sheet" role="dialog" aria-modal="true" aria-label="${esc(cfg.name)} 音质">
            <div class="md-sheet-grip"></div>
            <div class="md-sheet-head"><h3>${esc(cfg.name)} · 音质</h3><button class="md-icon-btn" data-act="close-sheet" aria-label="关闭">${icon('x', 18)}</button></div>
            <p class="md-sheet-sub">播放和下载都会使用这里的音质；遇到 VIP 歌曲时会自动回落到可播放的音质。</p>
            ${cfg.qualities.map((q) => `<button class="md-quality-option ${q.value === selected ? 'active' : ''}" data-act="pick-quality" data-source="${esc(sheet.source)}" data-quality="${esc(q.value)}">
                <span class="md-quality-main">
                    <span class="md-quality-name">${esc(q.label)}${q.vip ? '<i class="md-vip">VIP</i>' : ''}</span>
                    <span class="md-quality-meta">${esc(String(q.format || '').toUpperCase())}${q.bitrate ? ` · ${q.bitrate}kbps` : ''}${(q.value === 'lossless' || q.value === 'hires') ? ' · 无损' : ''}</span>
                </span>
                <span class="md-quality-check">${icon('check', 13, 2.2)}</span>
            </button>`).join('')}
        </div>`;
    }
    if (sheet.type === 'cache-quality') {
        const pl = panel.playlist;
        if (!pl) return '';
        const source = pl.source || 'migu';
        const cfg = sourceConfig(source);
        const opts = (cfg.qualities && cfg.qualities.length) ? cfg.qualities : defaultQualities(source);
        const selected = opts.some((item) => item.value === sheet.quality) ? sheet.quality : ((opts[0] && opts[0].value) || 'high');
        const selectedOption = opts.find((item) => item.value === selected) || {};
        const tracks = pl.tracks || [];
        const fallback = source || 'migu';
        const totalKeys = new Set(tracks.filter((dto) => dto && dto.source !== 'local' && dto.id).map((dto) => `${dto.source || fallback}|${dto.id}`)).size;
        const cachedSameQuality = cachedKeysForPlaylist(pl, selected).size;
        const remaining = Math.max(0, totalKeys - cachedSameQuality);
        const meta = SOURCE_META[source] || SOURCE_META.migu;
        return `<div class="md-sheet" role="dialog" aria-modal="true" aria-label="缓存歌单并选择音质">
            <div class="md-sheet-grip"></div>
            <div class="md-sheet-head"><h3>缓存歌单 · 选择音质</h3><button class="md-icon-btn" data-act="close-sheet" aria-label="关闭">${icon('x', 18)}</button></div>
            <div class="md-cache-sheet-hero">
                ${coverHtml(tracks[0] ? tracks[0].cover : '', '')}
                <div class="md-cache-sheet-main">
                    <div class="md-cache-sheet-name">${esc(pl.name || '导入的歌单')}</div>
                    <div class="md-cache-sheet-meta">${esc(meta.name)} · ${tracks.length} 首${cachedSameQuality ? ` · 该音质已缓存 ${cachedSameQuality} 首` : ''}</div>
                </div>
            </div>
            <p class="md-sheet-sub">按所选音质把整张歌单缓存到本机；缓存后即使没有网络，也能在 Folia 里直接播放。</p>
            <p class="md-sheet-label">选择缓存音质</p>
            ${opts.map((q) => {
                const est = estimateCacheBytes(pl, q);
                const bits = [String(q.format || '').toUpperCase()];
                if (q.bitrate) bits.push(`${q.bitrate}kbps`);
                if (q.value === 'lossless' || q.value === 'hires') bits.push('无损');
                if (est > 0) bits.push(`预计约 ${formatBytes(est)}`);
                return `<button class="md-quality-option ${q.value === selected ? 'active' : ''}" type="button" data-act="pick-cache-quality" data-quality="${esc(q.value)}">
                    <span class="md-quality-main">
                        <span class="md-quality-name">${esc(q.label)}${q.vip ? '<i class="md-vip">VIP</i>' : ''}</span>
                        <span class="md-quality-meta">${esc(bits.filter(Boolean).join(' · '))}</span>
                    </span>
                    <span class="md-quality-check">${icon('check', 13, 2.2)}</span>
                </button>`;
            }).join('')}
            <div class="md-sheet-actions">
                <button class="md-primary-btn md-sheet-confirm" type="button" data-act="start-cache" ${totalKeys <= 0 ? 'disabled' : ''}>${icon('download', 15)}<span>${remaining <= 0 ? `重新缓存整张歌单 · ${totalKeys} 首` : (remaining < totalKeys ? `开始缓存剩余 ${remaining} 首` : `开始缓存整张歌单 · ${totalKeys} 首`)}</span></button>
            </div>
            <p class="md-sheet-note">当前音质：${esc(qualityLabelOf(source, selected))} · 整单预计占用约 ${formatBytes(estimateCacheBytes(pl, selectedOption))} · VIP 曲目会自动匹配可用音质</p>
        </div>`;
    }
    if (sheet.type === 'settings') {
        const online = panel.serverStatus === 'online';
        const hf = panel.health && panel.health.hotfix ? panel.health.hotfix : null;
        const hfLabel = hf && hf.loaded ? `当前规则 ${hf.version || '已加载'}` : (hf && hf.error ? '规则文件有误，暂用内置规则' : '当前规则 内置');
        const serverVersion = panel.health && panel.health.version ? panel.health.version : '2.4.0';
        return `<div class="md-sheet" role="dialog" aria-modal="true" aria-label="musicdl 设置">
            <div class="md-sheet-grip"></div>
            <div class="md-sheet-head"><h3>musicdl 设置</h3><button class="md-icon-btn" data-act="close-sheet" aria-label="关闭">${icon('x', 18)}</button></div>
            <div class="md-sheet-section" style="margin-top:4px">
                <p class="md-sheet-label">各音源默认音质</p>
                ${REMOTE_SOURCES.map((id) => {
                    const cfg = sourceConfig(id);
                    return `<div class="md-setting-row">
                        <span class="md-setting-mark" style="--mark-color:${cfg.color}">${esc(cfg.mark)}</span>
                        <div class="md-setting-main"><div class="md-setting-name">${esc(cfg.name)}</div><div class="md-setting-sub">${esc(qualityLabelOf(id, qualityFor(id)))}</div></div>
                        <button class="md-setting-btn" data-act="open-quality-from-settings" data-source="${esc(id)}">更换</button>
                    </div>`;
                }).join('')}
            </div>
            <div class="md-sheet-section">
                <p class="md-sheet-label">下载位置</p>
                <div class="md-path-card" style="margin-top:0">
                    ${icon('folder', 16)}
                    <div class="md-path-text"><div class="md-path-value">${esc(panel.downloadDir || '正在读取…')}</div></div>
                    <button class="md-row-btn" data-act="copy-path" aria-label="复制路径">${icon('copy', 15)}</button>
                </div>
            </div>
            <div class="md-sheet-section">
                <p class="md-sheet-label">本地音乐服务</p>
                <div class="md-setting-row">
                    <span class="md-setting-mark" style="--mark-color:${online ? '#8fe0ad' : '#ff8b80'}">${online ? '✓' : '…'}</span>
                    <div class="md-setting-main"><div class="md-setting-name">${online ? '已连接 · 127.0.0.1:5098' : (panel.serverStatus === 'offline' ? '未连接' : '正在连接…')}</div><div class="md-setting-sub">随应用启动的本地 Go 音乐服务，缓存与播放数据只在手机本地流转</div></div>
                    <button class="md-setting-btn" data-act="retry-server">检测</button>
                </div>
            </div>
            <div class="md-sheet-section">
                <p class="md-sheet-label">更新与维护</p>
                <div class="md-setting-row">
                    <span class="md-setting-mark" style="--mark-color:#f4f4f5">${icon('package', 15)}</span>
                    <div class="md-setting-main"><div class="md-setting-name">热更新包</div><div class="md-setting-sub">${esc(hfLabel)} · 导入 zip 自动更新界面与音源规则</div></div>
                    <button class="md-setting-btn" data-act="import-update" ${panel.updateImporting ? 'disabled' : ''}>${panel.updateImporting ? '导入中…' : '导入'}</button>
                </div>
                <p class="md-sheet-sub" style="margin:9px 0 0">选择 musicdl 更新包（zip）即可，无需覆盖安装 APK；导入完成后界面会自动刷新。</p>
            </div>
            <div class="md-sheet-section">
                <p class="md-sheet-label">搜索记录</p>
                <div class="md-setting-row">
                    <div class="md-setting-main"><div class="md-setting-name">最近搜索</div><div class="md-setting-sub">${panel.history.length ? esc(panel.history.slice(0, 3).join(' · ')) : '暂时还没有记录'}</div></div>
                    <button class="md-setting-btn" data-act="clear-history">清空</button>
                </div>
            </div>
            <div class="md-settings-foot">musicdl ${esc(serverVersion)} · Folia 本地音乐 · 支持整单缓存与离线播放</div>
        </div>`;
    }
    return '';
}

function renderSheet() {
    if (!panel.mounted) return;
    const layer = panel.refs.sheetLayer;
    if (!layer) return;
    if (!panel.sheet) {
        layer.hidden = true;
        layer.innerHTML = '';
        return;
    }
    layer.hidden = false;
    layer.innerHTML = `<div class="md-sheet-backdrop" data-act="close-sheet"></div>${sheetHtml()}`;
}

function toast(message, type = 'info') {
    if (!panel.mounted || !panel.refs.toastLayer) return;
    const el = document.createElement('div');
    el.className = 'md-toast';
    el.dataset.type = type;
    el.textContent = String(message || '');
    panel.refs.toastLayer.appendChild(el);
    while (panel.refs.toastLayer.children.length > 3) panel.refs.toastLayer.firstElementChild.remove();
    setTimeout(() => {
        try {
            el.style.opacity = '0';
            el.style.transform = 'translateY(5px)';
            el.style.transition = 'opacity .2s ease, transform .2s ease';
            setTimeout(() => el.remove(), 230);
        } catch { el.remove(); }
    }, 2700);
}

// ---------------------------------------------------------------------------
// Actions
// ---------------------------------------------------------------------------

function addHistory(query) {
    const q = String(query || '').trim();
    if (!q) return;
    panel.history = [q, ...panel.history.filter((item) => item !== q)].slice(0, 6);
    persistSettings();
}

function updatePlayBusy() {
    if (!panel.mounted || !panel.root) return;
    panel.root.querySelectorAll('[data-play-key]').forEach((btn) => {
        const busy = panel.playBusyKey === btn.dataset.playKey;
        btn.classList.toggle('is-busy', busy);
        if (btn.classList.contains('md-play-btn')) btn.innerHTML = busy ? spinnerSvg(15) : icon('play', 15);
    });
}

function updateSongDownloadButtons() {
    if (!panel.mounted || !panel.root) return;
    panel.root.querySelectorAll('[data-dl-key]').forEach((btn) => {
        const key = btn.dataset.dlKey;
        const dto = dtoRegistry.get(key);
        if (!dto) return;
        const cachedItem = findCachedLibraryForDto(dto);
        const task = findTaskForDto(dto) || (cachedItem ? { status: 'done' } : null);
        const busy = panel.dlRequestKeys.has(key);
        btn.innerHTML = downloadBtnInner(task, busy);
        btn.disabled = busy;
        btn.classList.toggle('is-done', Boolean(task && task.status === 'done'));
        btn.classList.toggle('is-error', Boolean(task && task.status === 'error'));
    });
}

function setView(view, doScroll = true) {
    if (!['search', 'downloads', 'playlist'].includes(view)) view = 'search';
    panel.view = view;
    if (!panel.mounted) return;
    const { refs } = panel;
    if (refs.viewSearch) refs.viewSearch.hidden = view !== 'search';
    if (refs.viewDownloads) refs.viewDownloads.hidden = view !== 'downloads';
    if (refs.viewPlaylist) refs.viewPlaylist.hidden = view !== 'playlist';
    panel.root.querySelectorAll('.md-tab').forEach((btn) => {
        const active = btn.dataset.view === view;
        btn.classList.toggle('active', active);
        btn.setAttribute('aria-selected', active ? 'true' : 'false');
    });
    if (doScroll && refs.scroll) refs.scroll.scrollTop = 0;
    if (view === 'downloads') {
        renderDownloadsBody();
        if (panel.serverStatus === 'online') refreshDownloads();
    }
    if (view === 'playlist') renderPlaylistResult();
}

function selectSource(source) {
    if (!REMOTE_SOURCES.includes(source) || panel.source === source) return;
    panel.source = source;
    persistSettings();
    renderSourceChips();
    renderQualityPill();
    if (panel.query) doSearch();
    else renderSearchBody();
}

async function doSearch(queryOverride) {
    if (!panel.mounted) return;
    const input = panel.refs.searchInput;
    const q = String(queryOverride !== undefined ? queryOverride : (input ? input.value : panel.draftQuery)).trim();
    if (!q) {
        toast('先输入歌名或歌手');
        if (input) input.focus();
        return;
    }
    panel.draftQuery = q;
    if (input) input.value = q;
    updateSearchClear();
    panel.query = q;
    panel.searchLoading = true;
    panel.searchError = '';
    panel.results = [];
    panel.searchSeq += 1;
    const seq = panel.searchSeq;
    addHistory(q);
    renderSearchBody();
    const ok = await ensureServer();
    if (!panel.mounted || seq !== panel.searchSeq) return;
    if (!ok) {
        panel.searchLoading = false;
        panel.searchError = '本地音乐服务还没有启动完成，请稍后重试';
        renderSearchBody();
        return;
    }
    const source = panel.source;
    try {
        const data = await api(`/api/search?source=${encodeURIComponent(source)}&q=${encodeURIComponent(q)}&limit=30`, { timeoutMs: 30000 });
        if (!panel.mounted || seq !== panel.searchSeq) return;
        panel.results = (data.songs || []).map(cacheDto);
        panel.searchLoading = false;
        renderSearchBody();
    } catch (error) {
        if (!panel.mounted || seq !== panel.searchSeq) return;
        panel.searchLoading = false;
        panel.searchError = error.message || '搜索失败，请稍后重试';
        renderSearchBody();
    }
}

function clearSearch() {
    panel.draftQuery = '';
    panel.query = '';
    panel.results = [];
    panel.searchError = '';
    panel.searchLoading = false;
    panel.searchSeq += 1;
    if (panel.refs.searchInput) {
        panel.refs.searchInput.value = '';
        panel.refs.searchInput.focus();
    }
    updateSearchClear();
    renderSearchBody();
}

async function startDownload(dto) {
    if (!dto || dto.source === 'local') return;
    const key = `${dto.source}|${dto.id}`;
    if (panel.dlRequestKeys.has(key)) return;
    const quality = qualityFor(dto.source);
    const existing = findTaskForDto(dto);
    const cachedItem = findCachedLibraryForDto(dto);
    if (existing && existing.status === 'done' && existing.quality === quality) { toast('这首歌已经下载好了'); return; }
    if (cachedItem && cachedItem.quality === quality) { toast('这首歌已经缓存好了'); return; }
    if (existing && (existing.status === 'queued' || existing.status === 'downloading')) { toast('已经在下载队列里了'); return; }
    panel.dlRequestKeys.add(key);
    updateSongDownloadButtons();
    try {
        const label = qualityLabelOf(dto.source, quality);
        const data = await api('/api/download', {
            method: 'POST',
            body: { source: dto.source, id: dto.id, quality, qualityLabel: label, raw: dto.raw },
            timeoutMs: 15000,
        });
        toast(data && data.existing ? '已经在下载列表里了' : `已加入下载队列 · ${label}`, 'success');
        await refreshDownloads();
        schedulePoll();
    } catch (error) {
        toast(error.message || '加入下载队列失败', 'error');
    } finally {
        panel.dlRequestKeys.delete(key);
        updateSongDownloadButtons();
        renderDownloadBadge();
    }
}

async function playDto(dto) {
    if (!dto || panel.playBusyKey) return;
    const isLocal = dto.source === 'local';
    const key = isLocal ? `local|local:${dto.localId}` : `${dto.source}|${dto.id}`;
    panel.playBusyKey = key;
    updatePlayBusy();
    try {
        const okServer = await ensureServer();
        if (!okServer) throw new Error('本地音乐服务还没有启动完成，请稍后重试');
        if (isLocal) {
            const provider = providerIdOf('local');
            const pendingKey = `local|local:${dto.localId}`;
            pendingQuality.set(pendingKey, 'lossless');
            let res;
            try {
                res = await foliumRef.omni.resolveSongs([{ source: provider, id: `local:${dto.localId}` }]);
            } finally {
                pendingQuality.delete(pendingKey);
            }
            const found = res && res[0] && res[0].status === 'found' ? res[0].song : null;
            if (!found) throw new Error('Folia 没有找到这首已下载的歌，请刷新后重试');
            const ok = await foliumRef.playback.playSong(found);
            if (!ok) throw new Error('播放失败：Folia 播放器拒绝了这首歌');
            toast(`正在播放 · ${dto.title}`, 'success');
            return;
        }
        cacheDto(dto);
        const provider = providerIdOf(dto.source);
        const pendingKey = `${dto.source}|${dto.id}`;
        pendingQuality.set(pendingKey, qualityFor(dto.source));
        let res;
        try {
            res = await foliumRef.omni.resolveSongs([{ source: provider, id: dto.id }]);
        } finally {
            pendingQuality.delete(pendingKey);
        }
        const found = res && res[0] && res[0].status === 'found' ? res[0].song : null;
        if (!found) throw new Error('Folia 暂时没有认出这首歌，请稍后再试');
        const ok = await foliumRef.playback.playSong(found);
        if (!ok) throw new Error('播放失败：Folia 播放器拒绝了这首歌');
        toast(`正在播放 · ${dto.title}`, 'success');
    } catch (error) {
        toast(error.message || '播放失败，请稍后重试', 'error');
    } finally {
        panel.playBusyKey = '';
        updatePlayBusy();
    }
}

function playFromKey(key) {
    const dto = dtoRegistry.get(key) || songCache.get(key);
    if (!dto) { toast('找不到这首歌的信息，请重新搜索', 'error'); return; }
    playDto(dto);
}

async function resolveDtoBatch(dtos) {
    const results = [];
    const pendingKeys = [];
    try {
        for (const dto of dtos) {
            if (!dto || dto.source === 'local') continue;
            cacheDto(dto);
            const key = `${dto.source}|${dto.id}`;
            pendingQuality.set(key, qualityFor(dto.source));
            pendingKeys.push(key);
        }
        for (let i = 0; i < dtos.length; i += 40) {
            const chunk = dtos.slice(i, i + 40).filter((dto) => dto && dto.source !== 'local');
            if (!chunk.length) continue;
            const res = await foliumRef.omni.resolveSongs(chunk.map((dto) => ({ source: providerIdOf(dto.source), id: dto.id })));
            for (const item of res || []) {
                if (item && item.status === 'found' && item.song) results.push(item.song);
            }
        }
    } finally {
        for (const key of pendingKeys) pendingQuality.delete(key);
    }
    return results;
}

// ---------------------------------------------------------------------------
// Import a parsed playlist into Folia's own playlist library (FoliaPlaylistsDB)
// ---------------------------------------------------------------------------

const FOLIA_PLAYLISTS_DB_NAME = 'FoliaPlaylistsDB';
const FOLIA_PLAYLISTS_CHANNEL_NAME = 'folia-playlists-changed';

function openFoliaPlaylistsDb() {
    return new Promise((resolve, reject) => {
        if (typeof indexedDB === 'undefined') {
            reject(new Error('当前环境不支持 Folia 歌单库'));
            return;
        }
        const finish = () => {
            const request = indexedDB.open(FOLIA_PLAYLISTS_DB_NAME);
            request.onerror = () => reject(request.error || new Error('打不开 Folia 歌单库'));
            request.onblocked = () => reject(new Error('Folia 歌单库正被占用，请稍后再试'));
            request.onsuccess = () => {
                const db = request.result;
                if (!db.objectStoreNames.contains('playlists') || !db.objectStoreNames.contains('entries')) {
                    try { db.close(); } catch { /* ignore */ }
                    reject(new Error('还没有生成 Folia 歌单库，请先切到 Folia 书库看一眼再回来'));
                    return;
                }
                resolve(db);
            };
        };
        if (typeof indexedDB.databases === 'function') {
            indexedDB.databases().then((list) => {
                if (!Array.isArray(list) || !list.some((item) => item && item.name === FOLIA_PLAYLISTS_DB_NAME)) {
                    reject(new Error('还没有生成 Folia 歌单库，请先切到 Folia 书库看一眼再回来'));
                    return;
                }
                finish();
            }).catch(finish);
        } else {
            finish();
        }
    });
}

function storedSongForFolia(dto) {
    const source = dto.source || (dto.raw && dto.raw.Source) || 'migu';
    const isLocal = source === 'local';
    const provider = providerIdOf(source);
    const mediaId = isLocal
        ? `local:${dto.localId || String(dto.id || '').replace(/^local:/, '')}`
        : String(dto.id);
    const raw = {
        ID: mediaId,
        Name: dto.title || '',
        Artist: dto.artist || '',
        Album: dto.album || '',
        ...(dto.albumId ? { AlbumID: dto.albumId } : {}),
        Duration: Number(dto.duration) || 0,
        Cover: dto.cover || '',
        Source: source,
        ...(dto.ext ? { Ext: dto.ext } : {}),
    };
    const data = { raw, source };
    if (isLocal) data.localId = mediaId.replace(/^local:/, '');
    const album = {
        id: dto.albumId || '',
        name: dto.album || '',
        ...(dto.cover ? { coverUrl: dto.cover } : {}),
    };
    return {
        id: mediaId,
        name: dto.title || '未知歌曲',
        artists: splitArtists(dto.artist).map((item) => ({ id: '', name: typeof item === 'string' ? item : (item && item.name) || '未知歌手' })),
        album,
        durationMs: (Number(dto.duration) || 0) * 1000,
        sourceRef: {
            kind: 'online',
            providerId: provider,
            mediaId,
            providerData: data,
        },
    };
}

async function importPlaylistToFolia(playlist) {
    if (!playlist || !Array.isArray(playlist.tracks) || !playlist.tracks.length) {
        throw new Error('这张歌单里还没有歌曲');
    }
    const db = await openFoliaPlaylistsDb();
    try {
        const now = Date.now();
        const random = Math.random().toString(36).slice(2, 10);
        const playlistId = `folia_playlist_${now}_${random}`;
        const entries = [];
        const seenKeys = new Set();
        for (const dto of playlist.tracks) {
            if (!dto || !dto.id || !dto.title) continue;
            const song = storedSongForFolia(dto);
            const key = `online:${song.sourceRef.providerId}:${song.sourceRef.mediaId}`;
            if (seenKeys.has(key)) continue;
            seenKeys.add(key);
            entries.push({
                playlistId,
                key,
                song,
                addedAt: now + entries.length,
                pos: (entries.length + 1) * 1024,
            });
        }
        if (!entries.length) throw new Error('这张歌单里没有可导入的歌曲');
        const name = String(playlist.name || '导入的歌单').trim() || '导入的歌单';
        const firstWithCover = entries.find((entry) => entry.song.album && entry.song.album.coverUrl) || entries[0];
        await new Promise((resolve, reject) => {
            const tx = db.transaction(['playlists', 'entries'], 'readwrite');
            const playlistStore = tx.objectStore('playlists');
            const entryStore = tx.objectStore('entries');
            const read = playlistStore.getAll();
            read.onerror = () => reject(read.error || new Error('读取 Folia 歌单失败'));
            read.onsuccess = () => {
                try {
                    const existing = Array.isArray(read.result) ? read.result : [];
                    const maxRank = existing.reduce((most, row) => Math.max(most, Number(row && row.rank) || 0), -1);
                    const row = {
                        id: playlistId,
                        name,
                        createdAt: now,
                        updatedAt: now,
                        rank: maxRank + 1,
                        entryCount: entries.length,
                        ...(firstWithCover.song.album && firstWithCover.song.album.coverUrl
                            ? { coverUrl: firstWithCover.song.album.coverUrl, coverKey: firstWithCover.key }
                            : {}),
                    };
                    playlistStore.put(row);
                    for (const entry of entries) entryStore.put(entry);
                } catch (error) {
                    try { tx.abort(); } catch { /* ignore */ }
                    reject(error);
                }
            };
            tx.oncomplete = () => resolve();
            tx.onerror = () => reject(tx.error || new Error('写入 Folia 歌单失败'));
            tx.onabort = () => reject(tx.error || new Error('写入 Folia 歌单被中止'));
        });
        // Folia's own storage reloads its in-memory playlist summaries when it hears this
        // channel, so the new playlist appears immediately without restarting the app.
        try {
            if (typeof BroadcastChannel === 'function') {
                const channel = new BroadcastChannel(FOLIA_PLAYLISTS_CHANNEL_NAME);
                channel.postMessage({ v: 1, from: `musicdl-${now}-${random}`, playlistIds: [playlistId], list: true });
                setTimeout(() => { try { channel.close(); } catch { /* ignore */ } }, 500);
            }
        } catch { /* the playlist is already saved; next refresh will show it */ }
        return { id: playlistId, name, count: entries.length };
    } finally {
        try { db.close(); } catch { /* ignore */ }
    }
}

async function importParsedPlaylist() {
    if (!panel.playlist || panel.playlistImporting || panel.playlistImported) return;
    panel.playlistImporting = true;
    renderPlaylistResult();
    try {
        const result = await importPlaylistToFolia(panel.playlist);
        panel.playlistImporting = false;
        panel.playlistImported = true;
        renderPlaylistResult();
        toast(`已存入 Folia 歌单「${result.name}」· ${result.count} 首，切到 Folia 书库就能看到`, 'success');
    } catch (error) {
        panel.playlistImporting = false;
        renderPlaylistResult();
        toast(error.message || '导入 Folia 歌单失败', 'error');
    }
}

async function playPlaylist() {
    const tracks = (panel.playlist && panel.playlist.tracks ? panel.playlist.tracks : []).slice(0, 50);
    if (!tracks.length) { toast('歌单里还没有歌曲'); return; }
    try {
        const okServer = await ensureServer();
        if (!okServer) throw new Error('本地音乐服务还没有启动完成，请稍后重试');
        toast('正在把歌单交给 Folia…');
        const songs = await resolveDtoBatch(tracks);
        if (!songs.length) throw new Error('这些歌曲暂时无法解析播放');
        try {
            const queue = foliumRef.playback.getQueue();
            if (queue && typeof queue.version === 'string' && typeof foliumRef.playback.replaceQueue === 'function') {
                try { await foliumRef.playback.replaceQueue(songs, { expectedVersion: queue.version }); } catch { /* play the first song anyway */ }
            }
        } catch { /* replaceQueue is optional */ }
        const ok = await foliumRef.playback.playSong(songs[0]);
        if (!ok) throw new Error('播放失败，请稍后重试');
        toast(`已载入歌单 · 从「${tracks[0].title}」开始`, 'success');
    } catch (error) {
        toast(error.message || '载入歌单失败', 'error');
    }
}

async function downloadPlaylist() {
    const tracks = (panel.playlist && panel.playlist.tracks ? panel.playlist.tracks : []).slice(0, 20);
    if (!tracks.length) { toast('歌单里还没有歌曲'); return; }
    let added = 0;
    for (const dto of tracks) {
        if (!dto || dto.source === 'local') continue;
        const key = `${dto.source}|${dto.id}`;
        if (panel.dlRequestKeys.has(key)) continue;
        const existing = findTaskForDto(dto);
        if (existing && (existing.status === 'done' || existing.status === 'queued' || existing.status === 'downloading')) continue;
        panel.dlRequestKeys.add(key);
        updateSongDownloadButtons();
        try {
            const quality = qualityFor(dto.source);
            await api('/api/download', {
                method: 'POST',
                body: { source: dto.source, id: dto.id, quality, qualityLabel: qualityLabelOf(dto.source, quality), raw: dto.raw },
                timeoutMs: 15000,
            });
            added += 1;
        } catch (error) {
            toast(error.message || '加入下载队列失败', 'error');
            break;
        } finally {
            panel.dlRequestKeys.delete(key);
        }
    }
    updateSongDownloadButtons();
    if (added > 0) {
        toast(`已加入 ${added} 首到下载队列`, 'success');
        await refreshDownloads();
        schedulePoll();
    } else {
        toast(added === 0 ? '这些歌都已在队列或已下载' : '没有加入新的歌曲');
    }
}

async function openCacheSheet() {
    const pl = panel.playlist;
    if (!pl) { toast('请先解析一张歌单'); return; }
    if (panel.playlistCache && isCacheJobActive(panel.playlistCache)) {
        toast('歌单正在缓存中，可在上方查看进度');
        return;
    }
    const ok = await ensureServer();
    if (!ok) { toast('本地音乐服务还没有启动完成，请稍后重试', 'error'); return; }
    try { await refreshDownloads(); } catch { /* ignore */ }
    await loadLibrary();
    if (!panel.mounted) return;
    const source = pl.source || 'migu';
    const opts = qualitiesOf(source);
    let defaultQ = qualityFor(source);
    const job = panel.playlistCache;
    if (job && cacheJobMatchesPlaylist(job, pl) && opts.some((item) => item.value === job.quality)) defaultQ = job.quality;
    if (!opts.some((item) => item.value === defaultQ)) defaultQ = (opts[0] && opts[0].value) || 'high';
    panel.sheet = { type: 'cache-quality', quality: defaultQ };
    renderSheet();
}

function pickCacheQuality(quality) {
    const sheet = panel.sheet;
    const pl = panel.playlist;
    if (!sheet || sheet.type !== 'cache-quality' || !pl) return;
    const source = pl.source || 'migu';
    if (!qualitiesOf(source).some((item) => item.value === quality)) return;
    sheet.quality = quality;
    renderSheet();
}

async function enqueueCacheTracks(job, pending) {
    let cursor = 0;
    const total = pending.length;
    const worker = async () => {
        while (!job.cancelRequested) {
            const idx = cursor;
            cursor += 1;
            if (idx >= total) return;
            const item = pending[idx];
            const body = {
                source: item.src,
                id: item.dto.id,
                quality: job.quality,
                qualityLabel: job.qualityLabel,
            };
            if (item.dto.raw) body.raw = item.dto.raw;
            try {
                await api('/api/download', { method: 'POST', body, timeoutMs: 15000 });
                job.queued += 1;
            } catch (error) {
                job.enqueueFailed += 1;
                job.lastEnqueueError = error.message || '';
            }
            job.attempted += 1;
            if (job.attempted % 3 === 0 || job.attempted === total) updateCacheJobView(true);
        }
    };
    const workers = Array.from({ length: Math.min(4, total) }, () => worker());
    await Promise.all(workers);
}

async function startPlaylistCache(quality) {
    const pl = panel.playlist;
    if (!pl) return;
    if (panel.playlistCache && isCacheJobActive(panel.playlistCache)) {
        toast('还有歌单正在缓存，请等它结束或先取消');
        return;
    }
    const source = pl.source || 'migu';
    const opts = qualitiesOf(source);
    const chosen = opts.find((item) => item.value === quality) || { value: quality || 'high', label: qualityLabelOf(source, quality || 'high') };
    const label = chosen.label || qualityLabelOf(source, chosen.value);
    const unique = [];
    const seen = new Set();
    for (const dto of (pl.tracks || [])) {
        if (!dto || !dto.id || dto.source === 'local') continue;
        const src = dto.source || source;
        const key = `${src}|${dto.id}`;
        if (seen.has(key)) continue;
        seen.add(key);
        unique.push({ dto, src, key });
    }
    if (!unique.length) { toast('歌单里没有可以缓存的歌曲'); return; }
    const job = {
        id: `cache-${Date.now()}`,
        playlistKey: playlistCacheKey(pl),
        name: pl.name || '导入的歌单',
        source,
        quality: chosen.value || quality,
        qualityLabel: label,
        keys: unique.map((item) => item.key),
        total: unique.length,
        attempted: 0,
        queued: 0,
        enqueueFailed: 0,
        phase: 'queuing',
        cancelRequested: false,
        createdAt: Date.now(),
        notified: false,
    };
    panel.playlistCache = job;
    panel.sheet = null;
    renderSheet();
    renderPlaylistResult();
    updateCacheJobView(true);
    scrollCacheCardIntoView();
    const ok = await ensureServer();
    if (!panel.mounted) return;
    if (!ok) {
        job.phase = 'error';
        job.error = '本地音乐服务还没有启动完成';
        renderPlaylistResult();
        updateCacheJobView(true);
        return;
    }
    await loadLibrary();
    if (!panel.mounted || panel.playlistCache !== job) return;
    const cachedSame = cachedKeysForPlaylist(pl, job.quality);
    const pending = unique.filter((item) => !cachedSame.has(item.key));
    if (!pending.length) {
        job.phase = 'done';
        job.notified = true;
        job.attempted = job.total;
        renderPlaylistResult();
        toast(`《${job.name}》已经全部缓存在本机了`, 'success');
        return;
    }
    job.enqueuePromise = enqueueCacheTracks(job, pending);
    await job.enqueuePromise;
    if (job.phase !== 'canceled') job.phase = 'running';
    await refreshDownloads();
    if (panel.mounted) {
        renderPlaylistResult();
        reconcileCacheJob();
        updateCacheJobView(true);
        schedulePoll();
    }
}

async function sweepCacheJobTasks(job) {
    try {
        await refreshDownloads();
        const wanted = new Set(job.keys || []);
        const active = panel.tasks.filter((task) => (
            wanted.has(`${task.source}|${task.songId}`)
            && (task.quality === job.quality || !task.quality)
            && (task.status === 'queued' || task.status === 'downloading')
        ));
        const ids = active.map((task) => task.id);
        if (ids.length) {
            await api('/api/downloads/cancel-batch', { method: 'POST', body: { ids }, timeoutMs: 12000 });
        }
        try { await api('/api/downloads/clear-canceled', { method: 'POST', timeoutMs: 8000 }); } catch { /* best-effort */ }
        await refreshDownloads();
        await loadLibrary();
    } catch { /* cancel is best-effort */ }
    if (panel.mounted) updateCacheJobView(true);
}

async function cancelCacheJob() {
    const job = panel.playlistCache;
    if (!job || !isCacheJobActive(job)) return;
    job.cancelRequested = true;
    job.phase = 'canceled';
    updateCacheJobView(true);
    toast('已取消缓存，已完成的歌曲会保留');
    await sweepCacheJobTasks(job);
    const enq = job.enqueuePromise;
    if (enq && typeof enq.then === 'function') {
        enq.then(() => {
            if (panel.playlistCache === job) sweepCacheJobTasks(job).catch(() => {});
        }).catch(() => {});
    }
}

async function parsePlaylist() {
    if (panel.playlistLoading) return;
    const input = panel.refs.playlistInput;
    const text = String(input ? input.value : panel.playlistInput).trim();
    if (!text) {
        toast('请先粘贴歌单链接或分享文案');
        if (input) input.focus();
        return;
    }
    panel.playlistInput = text;
    panel.playlistLoading = true;
    panel.playlistError = '';
    panel.playlist = null;
    panel.playlistImported = false;
    panel.playlistImporting = false;
    renderPlaylistResult();
    try {
        const okServer = await ensureServer();
        if (!okServer) throw new Error('本地音乐服务还没有启动完成，请稍后重试');
        // Async job + compact pages: no long bridge call and no huge single response.
        const started = await api('/api/playlist/start', { method: 'POST', body: { text }, timeoutMs: 12000 });
        const jobId = started && started.jobId;
        if (!jobId) throw new Error('歌单任务创建失败，请稍后重试');
        let meta = null;
        const deadline = Date.now() + 34000;
        while (Date.now() < deadline) {
            if (!panel.mounted) return;
            await sleep(420);
            const page = await api(`/api/playlist/job?id=${encodeURIComponent(jobId)}&offset=0&limit=100`, { timeoutMs: 10000 });
            if (page && page.status === 'error') throw new Error(page.error || '歌单解析失败，请检查链接');
            if (page && page.status === 'done') { meta = page; break; }
        }
        if (!meta) throw new Error('歌单解析超时，请稍后重试');
        let tracks = (meta.tracks || []).map(cacheDto).filter(Boolean);
        let offset = tracks.length;
        let hasMore = Boolean(meta.hasMore);
        while (hasMore) {
            if (!panel.mounted) return;
            const page = await api(`/api/playlist/job?id=${encodeURIComponent(jobId)}&offset=${offset}&limit=100`, { timeoutMs: 10000 });
            if (!page || page.status !== 'done') throw new Error('歌单读取中断，请重新解析');
            const batch = Array.isArray(page.tracks) ? page.tracks : [];
            if (!batch.length) break;
            tracks = tracks.concat(batch.map(cacheDto).filter(Boolean));
            offset += batch.length;
            hasMore = Boolean(page.hasMore);
        }
        if (!panel.mounted) return;
        const data = {
            name: meta.name || '导入的歌单',
            creator: meta.creator || '',
            source: meta.source || '',
            link: meta.link || '',
            trackCount: tracks.length,
            tracks,
        };
        panel.playlist = data;
        panel.playlistExpanded = false;
        panel.playlistImported = false;
        panel.playlistImporting = false;
        panel.playlistLoading = false;
        renderPlaylistResult();
        toast(`已解析「${data.name}」· ${data.tracks.length} 首`, 'success');
    } catch (error) {
        if (!panel.mounted) return;
        panel.playlistLoading = false;
        panel.playlistError = error.message || '歌单解析失败，请检查链接';
        renderPlaylistResult();
    }
}

async function retryServer() {
    const ok = await ensureServer(true);
    if (!panel.mounted) return;
    if (ok) {
        toast('本地音乐服务已连接', 'success');
        await Promise.allSettled([refreshDownloads(), loadLibrary()]);
        schedulePoll();
    } else {
        toast('本地音乐服务还没有响应，请稍后再试', 'error');
    }
}

async function importUpdatePackage() {
    if (panel.updateImporting) return;
    const bridge = (() => { try { return window.FoliaMusicdlNative || null; } catch { return null; } })();
    if (!bridge || typeof bridge.importUpdatePackage !== 'function') {
        toast('当前环境不支持导入更新包', 'error');
        return;
    }
    let started = '';
    try { started = String(bridge.importUpdatePackage() || ''); } catch { started = ''; }
    if (started === 'UNSUPPORTED') {
        toast('当前应用版本不支持导入更新包，请安装新版 APK', 'error');
        return;
    }
    panel.updateImporting = true;
    if (panel.sheet && panel.sheet.type === 'settings') renderSheet();
    let status = started || 'PICKING';
    const deadline = Date.now() + 300000;
    while (Date.now() < deadline) {
        if (status === 'CANCELED') {
            panel.updateImporting = false;
            if (panel.sheet && panel.sheet.type === 'settings') renderSheet();
            return;
        }
        if (status.startsWith('OK:')) {
            const id = status.slice(3).trim();
            panel.updateImporting = false;
            if (id && id !== 'musicdl') {
                renderSheet();
                toast(`更新包属于「${id}」，未应用到 musicdl`, 'error');
                return;
            }
            if (panel.sheet && panel.sheet.type === 'settings') { panel.sheet = null; renderSheet(); }
            toast('更新包已导入，正在刷新界面…', 'success');
            setTimeout(() => { try { window.location.reload(); } catch { /* ignore */ } }, 900);
            return;
        }
        if (status.startsWith('ERROR:')) {
            panel.updateImporting = false;
            if (panel.sheet && panel.sheet.type === 'settings') renderSheet();
            toast(status.slice(6) || '更新包导入失败', 'error');
            return;
        }
        await sleep(350);
        try { status = String(bridge.getUpdateImportStatus() || status); } catch { /* retry */ }
    }
    panel.updateImporting = false;
    if (panel.sheet && panel.sheet.type === 'settings') renderSheet();
    toast('导入超时，请重新选择更新包', 'error');
}

function shareLocal(id) {
    const item = localLibraryCache.get(id);
    if (!item) return;
    const bridge = (() => { try { return window.FoliaMusicdlNative || null; } catch { return null; } })();
    if (bridge && typeof bridge.shareFile === 'function') {
        try {
            const result = bridge.shareFile(String(item.filePath || ''));
            if (result) toast(String(result), 'success');
            return;
        } catch {
            toast('无法调起系统分享', 'error');
            return;
        }
    }
    const path = String(item.filePath || '');
    if (!path) { toast('找不到文件路径', 'error'); return; }
    copyText(path).then((ok) => toast(ok ? '已复制文件路径' : '复制失败，请手动记录路径', ok ? 'success' : 'error'));
}

function askDeleteLocal(id) {
    if (!id) return;
    if (panel.confirmDeleteId !== id) {
        panel.confirmDeleteId = id;
        if (panel.confirmTimer) clearTimeout(panel.confirmTimer);
        panel.confirmTimer = setTimeout(() => {
            panel.confirmDeleteId = '';
            panel.confirmTimer = null;
            if (panel.mounted) renderDownloadsBody();
        }, 3200);
        renderDownloadsBody();
        return;
    }
    if (panel.confirmTimer) { clearTimeout(panel.confirmTimer); panel.confirmTimer = null; }
    panel.confirmDeleteId = '';
    panel.deleteBusyId = id;
    renderDownloadsBody();
    deleteLocal(id);
}

async function deleteLocal(id) {
    try {
        await api(`/api/library/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 15000 });
        toast('已删除下载文件', 'success');
        await Promise.allSettled([loadLibrary(), refreshDownloads()]);
    } catch (error) {
        toast(error.message || '删除失败，请稍后重试', 'error');
    } finally {
        panel.deleteBusyId = '';
        if (panel.mounted) renderDownloadsBody();
    }
}

async function cancelTask(id) {
    try {
        await api(`/api/downloads/${encodeURIComponent(id)}/cancel`, { method: 'POST', timeoutMs: 8000 });
        toast('已取消下载');
        await refreshDownloads();
    } catch (error) { toast(error.message || '取消失败', 'error'); }
}

async function retryTask(id) {
    try {
        await api(`/api/downloads/${encodeURIComponent(id)}/retry`, { method: 'POST', timeoutMs: 8000 });
        toast('已重新加入下载队列', 'success');
        await refreshDownloads();
        schedulePoll();
    } catch (error) { toast(error.message || '重试失败', 'error'); }
}

async function removeTask(id) {
    try {
        await api(`/api/downloads/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 8000 });
        await refreshDownloads();
    } catch (error) { toast(error.message || '移除失败', 'error'); }
}

async function copyText(text) {
    const value = String(text || '');
    if (!value) return false;
    try {
        if (navigator.clipboard && navigator.clipboard.writeText) {
            await navigator.clipboard.writeText(value);
            return true;
        }
    } catch { /* fall-through */ }
    try {
        const ta = document.createElement('textarea');
        ta.value = value;
        ta.style.position = 'fixed';
        ta.style.opacity = '0';
        document.body.appendChild(ta);
        ta.select();
        const ok = document.execCommand('copy');
        ta.remove();
        return ok;
    } catch {
        return false;
    }
}

async function copyDownloadPath() {
    if (!panel.downloadDir) { toast('下载路径还没有读取到，请稍后再试'); return; }
    const ok = await copyText(panel.downloadDir);
    toast(ok ? '已复制下载路径' : '复制失败，请手动记录路径', ok ? 'success' : 'error');
}

function openQualitySheet(source, returnTo) {
    if (!REMOTE_SOURCES.includes(source)) return;
    panel.sheet = { type: 'quality', source, returnTo: returnTo || null };
    renderSheet();
}

function pickQuality(source, quality) {
    const cfg = sourceConfig(source);
    if (!cfg.qualities.some((item) => item.value === quality)) return;
    panel.qualityBySource[source] = quality;
    persistSettings();
    const label = qualityLabelOf(source, quality);
    const returnTo = panel.sheet && panel.sheet.returnTo;
    panel.sheet = returnTo === 'settings' ? { type: 'settings' } : null;
    renderSheet();
    renderQualityPill();
    toast(`${cfg.name} · 已切换为 ${label}`, 'success');
}

function closeSheet() {
    const sheet = panel.sheet;
    if (sheet && sheet.returnTo === 'settings') panel.sheet = { type: 'settings' };
    else panel.sheet = null;
    renderSheet();
}

function onImageError(event) {
    const target = event.target;
    if (!target || target.tagName !== 'IMG') return;
    const box = target.closest ? target.closest('.md-cover') : null;
    if (box) box.classList.add('md-cover-broken');
    try { target.style.display = 'none'; } catch { /* ignore */ }
}

function onRootClick(event) {
    const el = event.target && event.target.closest ? event.target.closest('[data-act]') : null;
    if (!el || !panel.root || !panel.root.contains(el)) return;
    const act = el.dataset.act;
    switch (act) {
        case 'open-settings':
            panel.sheet = { type: 'settings' };
            renderSheet();
            break;
        case 'close-sheet':
            closeSheet();
            break;
        case 'open-quality':
            openQualitySheet(panel.source, null);
            break;
        case 'open-quality-from-settings':
            openQualitySheet(el.dataset.source, 'settings');
            break;
        case 'pick-quality':
            pickQuality(el.dataset.source, el.dataset.quality);
            break;
        case 'switch-source':
            selectSource(el.dataset.source);
            break;
        case 'switch-view':
            setView(el.dataset.view);
            break;
        case 'do-search':
            doSearch();
            break;
        case 'clear-search':
            clearSearch();
            break;
        case 'suggest': {
            const q = el.dataset.q || '';
            panel.draftQuery = q;
            if (panel.refs.searchInput) panel.refs.searchInput.value = q;
            updateSearchClear();
            doSearch(q);
            break;
        }
        case 'retry-server':
            retryServer();
            break;
        case 'import-update':
            importUpdatePackage();
            break;
        case 'play-song':
            event.preventDefault();
            playFromKey(el.dataset.key);
            break;
        case 'download-song': {
            event.preventDefault();
            const dto = dtoRegistry.get(el.dataset.key);
            if (dto) startDownload(dto);
            break;
        }
        case 'play-local': {
            const dto = localDtoById(el.dataset.libId);
            if (dto) playDto(dto);
            break;
        }
        case 'share-local':
            shareLocal(el.dataset.libId);
            break;
        case 'delete-local':
            askDeleteLocal(el.dataset.libId);
            break;
        case 'cancel-task':
            cancelTask(el.dataset.taskId);
            break;
        case 'retry-task':
            retryTask(el.dataset.taskId);
            break;
        case 'remove-task':
            removeTask(el.dataset.taskId);
            break;
        case 'refresh-downloads':
            Promise.allSettled([refreshDownloads(false), loadLibrary()]);
            break;
        case 'copy-path':
            copyDownloadPath();
            break;
        case 'parse-playlist':
            parsePlaylist();
            break;
        case 'play-playlist':
            playPlaylist();
            break;
        case 'import-playlist':
            importParsedPlaylist();
            break;
        case 'download-playlist':
            downloadPlaylist();
            break;
        case 'open-cache':
            openCacheSheet();
            break;
        case 'pick-cache-quality':
            pickCacheQuality(el.dataset.quality);
            break;
        case 'start-cache': {
            const sheet = panel.sheet;
            const q = sheet && sheet.type === 'cache-quality' ? sheet.quality : qualityFor((panel.playlist && panel.playlist.source) || 'migu');
            startPlaylistCache(q);
            break;
        }
        case 'cancel-cache':
            cancelCacheJob();
            break;
        case 'goto-downloads':
            setView('downloads');
            break;
        case 'show-more-library':
            panel.libraryLimit = (panel.libraryLimit || 60) + 60;
            renderDownloadsBody();
            break;
        case 'expand-playlist':
            panel.playlistExpanded = !panel.playlistExpanded;
            renderPlaylistResult();
            break;
        case 'clear-history':
            panel.history = [];
            persistSettings();
            renderSearchBody();
            renderSheet();
            toast('已清空搜索记录');
            break;
        case 'goto-search':
            setView('search');
            if (panel.refs.searchInput) panel.refs.searchInput.focus();
            break;
        default:
            break;
    }
}

function bindEvents(root, refs) {
    root.addEventListener('click', onRootClick);
    root.addEventListener('error', onImageError, true);

    const input = refs.searchInput;
    if (input) {
        input.addEventListener('input', () => {
            panel.draftQuery = input.value;
            updateSearchClear();
        });
        input.addEventListener('keydown', (event) => {
            event.stopPropagation();
            if (event.key === 'Escape') {
                event.preventDefault();
                if (panel.sheet) closeSheet();
                else input.blur();
                return;
            }
            if (event.key === 'Enter' && !event.isComposing && event.keyCode !== 229) {
                event.preventDefault();
                doSearch();
            }
        });
        ['keyup', 'keypress'].forEach((type) => input.addEventListener(type, (event) => event.stopPropagation()));
        input.addEventListener('compositionstart', (event) => event.stopPropagation());
        input.addEventListener('compositionend', (event) => event.stopPropagation());
    }

    const ta = refs.playlistInput;
    if (ta) {
        ta.addEventListener('input', () => { panel.playlistInput = ta.value; });
        ta.addEventListener('keydown', (event) => {
            event.stopPropagation();
            if (event.key === 'Escape') {
                event.preventDefault();
                if (panel.sheet) closeSheet();
                else ta.blur();
                return;
            }
            if (event.key === 'Enter' && (event.ctrlKey || event.metaKey) && !event.isComposing) {
                event.preventDefault();
                parsePlaylist();
            }
        });
        ['keyup', 'keypress'].forEach((type) => ta.addEventListener(type, (event) => event.stopPropagation()));
        ta.addEventListener('compositionstart', (event) => event.stopPropagation());
        ta.addEventListener('compositionend', (event) => event.stopPropagation());
    }

    root.addEventListener('keydown', (event) => {
        if (event.key === 'Escape' && panel.sheet) {
            event.preventDefault();
            closeSheet();
        }
    });
}

// ---------------------------------------------------------------------------
// Mount / cleanup / render-all
// ---------------------------------------------------------------------------

function mountPanel(container) {
    if (panel.mounted) cleanupPanel();
    panel.mounted = true;
    panel.mountId = (panel.mountId || 0) + 1;
    const myMountId = panel.mountId;
    panel.mountedAt = Date.now();
    panel.sheet = null;
    panel.downloadsSig = '';

    const styleEl = document.createElement('style');
    styleEl.id = 'md-style';
    styleEl.textContent = CSS;

    const root = document.createElement('div');
    root.className = 'md-root';
    root.innerHTML = `
        <div class="md-bg" aria-hidden="true"></div>
        <header class="md-header">
            <div class="md-topbar">
                <div class="md-brand">
                    <span class="md-brand-mark" aria-hidden="true">${icon('music', 18)}</span>
                    <div class="md-brand-text">
                        <h1>musicdl</h1>
                        <p>Folia 本地音乐 · 搜索 / 缓存 / 歌单</p>
                    </div>
                </div>
                <div class="md-top-actions">
                    <button class="md-status-pill" type="button" data-act="retry-server" data-ref="statusPill" aria-label="本地音乐服务状态"></button>
                    <button class="md-icon-btn" type="button" data-act="open-settings" aria-label="musicdl 设置">${icon('settings', 18)}</button>
                </div>
            </div>
            <div class="md-tabs" role="tablist" aria-label="musicdl 页面">
                <button class="md-tab active" type="button" role="tab" data-act="switch-view" data-view="search" aria-selected="true">${icon('search', 15)}<span>搜索</span></button>
                <button class="md-tab" type="button" role="tab" data-act="switch-view" data-view="downloads" aria-selected="false">${icon('download', 15)}<span>下载</span><span class="md-badge" data-ref="dlBadge" hidden></span></button>
                <button class="md-tab" type="button" role="tab" data-act="switch-view" data-view="playlist" aria-selected="false">${icon('list', 15)}<span>歌单</span></button>
            </div>
        </header>
        <div class="md-scroll" data-ref="scroll">
            <section class="md-view" data-ref="viewSearch">
                <div class="md-search-box">
                    <span class="md-search-ico">${icon('search', 19)}</span>
                    <input data-ref="searchInput" type="text" inputmode="search" enterkeyhint="search" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="搜一首歌，或者一位歌手…" aria-label="搜索歌曲或歌手">
                    <button class="md-search-clear" type="button" data-act="clear-search" data-ref="searchClear" aria-label="清空搜索" hidden>${icon('x', 15)}</button>
                    <button class="md-search-go" type="button" data-act="do-search" aria-label="搜索">${icon('arrowUp', 18)}</button>
                </div>
                <div class="md-source-row">
                    <div class="md-source-chips" data-ref="sourceChips" role="group" aria-label="选择音源"></div>
                    <button class="md-quality-pill" type="button" data-act="open-quality" data-ref="qualityPill" aria-label="选择音质"></button>
                </div>
                <div data-ref="searchBody"></div>
            </section>
            <section class="md-view" data-ref="viewDownloads" hidden>
                <div class="md-view-head">
                    <div><p class="md-eyebrow">DOWNLOADS</p><h2>下载与收藏</h2></div>
                    <button class="md-ghost-btn" type="button" data-act="refresh-downloads">${icon('refresh', 15)}<span>刷新</span></button>
                </div>
                <div data-ref="downloadsBody"></div>
                <div class="md-path-card">
                    <span data-ref="pathIcon">${icon('folder', 16)}</span>
                    <div class="md-path-text"><div class="md-path-label">下载文件保存在</div><div class="md-path-value" data-ref="pathValue">正在读取…</div></div>
                    <button class="md-row-btn" type="button" data-act="copy-path" aria-label="复制下载路径">${icon('copy', 16)}</button>
                </div>
            </section>
            <section class="md-view" data-ref="viewPlaylist" hidden>
                <div class="md-view-head">
                    <div><p class="md-eyebrow">PLAYLIST &amp; CACHE</p><h2>歌单与缓存</h2></div>
                </div>
                <div class="md-import-card">
                    <div class="md-import-top"><div class="md-import-icon">${icon('link', 18)}</div><div class="md-import-title">解析歌单</div></div>
                    <p class="md-import-desc">粘贴歌单链接或整段分享文案，自动识别 网易云 / QQ / 酷我 / 咪咕 / 酷狗 / 千千；解析后可选择音质整单缓存到本机。</p>
                    <textarea data-ref="playlistInput" rows="3" placeholder="https://music.163.com/playlist?id=…" spellcheck="false" inputmode="url" aria-label="歌单链接或分享文案"></textarea>
                    <div class="md-import-foot">
                        <span class="md-import-hint">整段分享文案也可以，会自动提取链接</span>
                        <button class="md-primary-btn" type="button" data-act="parse-playlist" data-ref="parseBtn">${icon('sparkles', 16)}<span>解析歌单</span></button>
                    </div>
                </div>
                <div data-cache-host="global" class="md-cache-banner"></div>
                <div data-ref="playlistResult"></div>
            </section>
        </div>
        <div class="md-sheet-layer" data-ref="sheetLayer" hidden></div>
        <div class="md-toast-layer" data-ref="toastLayer"></div>
    `;

    panel.root = root;
    panel.styleEl = styleEl;
    const refs = {};
    root.querySelectorAll('[data-ref]').forEach((el) => { refs[el.dataset.ref] = el; });
    panel.refs = refs;

    if (refs.playlistInput && panel.playlistInput) refs.playlistInput.value = panel.playlistInput;
    if (refs.searchInput) refs.searchInput.value = panel.draftQuery || '';

    bindEvents(root, refs);
    try {
        container.append(styleEl, root);
    } catch {
        container.innerHTML = '';
        container.append(styleEl, root);
    }

    updateHeaderStatus();
    renderSourceChips();
    renderQualityPill();
    updateSearchClear();
    renderSearchBody();
    renderDownloadsBody();
    renderPathCard();
    renderPlaylistResult();
    renderSheet();
    setView(panel.view, false);
    refreshProviderMap();

    (async () => {
        try { await loadSettings(); } catch { /* ignore */ }
        if (!panel.mounted || panel.mountId !== myMountId) return;
        ensureQualitySelections();
        if (refs.searchInput) refs.searchInput.value = panel.draftQuery || '';
        updateSearchClear();
        updateHeaderStatus();
        renderSourceChips();
        renderQualityPill();
        renderSheet();
        const ok = await ensureServer();
        if (!panel.mounted || panel.mountId !== myMountId) return;
        if (ok) {
            await Promise.allSettled([refreshDownloads(), loadLibrary()]);
            if (!panel.mounted || panel.mountId !== myMountId) return;
            renderDownloadsBody();
            renderPathCard();
        }
        if (panel.mounted && panel.mountId === myMountId) schedulePoll();
    })();

    return cleanupPanel;
}

function cleanupPanel() {
    panel.mounted = false;
    panel.playlistLoading = false;
    panel.playlistImporting = false;
    panel.playlistImported = false;
    stopPoll();
    if (panel.confirmTimer) { clearTimeout(panel.confirmTimer); panel.confirmTimer = null; }
    panel.confirmDeleteId = '';
    panel.deleteBusyId = '';
    panel.sheet = null;
    panel.downloadsSig = '';
    try { if (panel.root) panel.root.remove(); } catch { /* ignore */ }
    try { if (panel.styleEl) panel.styleEl.remove(); } catch { /* ignore */ }
    panel.root = null;
    panel.styleEl = null;
    panel.refs = {};
}

// ---------------------------------------------------------------------------
// Mod entry
// ---------------------------------------------------------------------------

export default function activate(folium) {
    foliumRef = folium;
    refreshProviderMap();
    registerSources();
    refreshProviderMap();

    const tabHandle = folium.registries.homeTabs.register({
        id: 'musicdl',
        order: 220,
        label: { 'zh-CN': 'musicdl', en: 'musicdl' },
        mount(container) {
            return mountPanel(container);
        },
    });

    let commandHandle = null;
    try {
        commandHandle = folium.registries.commands.register({
            id: 'open',
            label: { 'zh-CN': '打开 musicdl', en: 'Open musicdl' },
            icon: 'music',
            run: () => { folium.ui.openHomeTab('musicdl'); },
        });
    } catch { /* command is optional */ }

    return () => {
        try { if (commandHandle) commandHandle.unregister(); } catch { /* ignore */ }
        try { if (tabHandle) tabHandle.unregister(); } catch { /* ignore */ }
        cleanupPanel();
        stopPoll();
        if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
        for (const handle of sourceHandles.splice(0)) {
            try { handle.unregister(); } catch { /* ignore */ }
        }
    };
}
