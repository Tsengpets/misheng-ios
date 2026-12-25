#!/usr/bin/env python3
# S14 实时核验：网易云 cloudsearch / 外链、QQ xunhuisi / cyapi、playlists.json 核对。
# 仅使用 Python 标准库；结果写入 validation/live-api-report.md。
# 注意：本脚本不硬编码任何密钥；cyapi apikey 在运行时从 LocalBackend.swift 提取。
import json
import os
import re
import sys
import time
import unicodedata
import urllib.request
import urllib.error
from datetime import datetime, timezone, timedelta

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
VAL_DIR = os.path.join(REPO_ROOT, "validation")
PLAYLISTS = "/home/user/misheng-src/playlists.json"
BACKEND = os.path.join(REPO_ROOT, "Misheng/Sources/LocalBackend.swift")
MODELS = os.path.join(REPO_ROOT, "Misheng/Sources/Models.swift")

UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36"
TIMEOUT = 15

# 目标身份（与 TrackMatcher / 契约一致）
TARGET_TITLE = "烂情歌"
TARGET_ARTISTS = ["曾雪雅"]
TARGET_ALBUM = "17"
TARGET_DURATION_MS = 318000
TARGET_QQ_MID = "004DW7B34VM7BC"
EXPECTED_NETEASE_ID = 404465074
REJECTED_NETEASE_ID = 1969565116

results = []  # (section, status, evidence)


def add(section, status, evidence):
    results.append((section, status, evidence))
    print(f"[{status}] {section}: {evidence}")


# ---------- Python 复刻 TrackMatcher 规则 ----------
def normalize(text):
    if text is None:
        return ""
    out = []
    for ch in text.lower():
        cat = unicodedata.category(ch)
        if cat.startswith("P") or cat.startswith("S"):
            continue
        if ch.isspace():
            continue
        out.append(ch)
    return "".join(out)


def split_artists(raw):
    if not raw:
        return []
    text = re.sub(r"(?i)\b(feat|feat\.|ft|ft\.|featuring|with|vs|vs\.|and)\b", "|", raw)
    parts = re.split(r"[/、,&，;；|+×]", text)
    return [p.strip() for p in parts if p.strip()]


def artist_tokens(raw):
    unknown = {"未知艺人", "未知歌手", "未知", "unknown", "佚名", "群星", "variousartists"}
    return {normalize(p) for p in split_artists(raw) if normalize(p) and normalize(p) not in unknown}


def artists_match(target, candidate):
    t_tokens = set()
    for a in target:
        t_tokens |= artist_tokens(a)
    c_tokens = artist_tokens(candidate)
    if not t_tokens or not c_tokens:
        return False
    return not t_tokens.isdisjoint(c_tokens)


def duration_verdict(target_ms, candidate_seconds):
    if target_ms <= 0 or candidate_seconds <= 0:
        return "unknown"
    target_s = target_ms / 1000.0
    diff = abs(target_s - candidate_seconds)
    tol = max(5.0, target_s * 0.03)
    return "ok" if diff <= tol else "mismatch"


def http_get(url, headers=None, timeout=TIMEOUT):
    req = urllib.request.Request(url, headers={"User-Agent": UA, **(headers or {})})
    started = time.time()
    resp = urllib.request.urlopen(req, timeout=timeout)
    body = resp.read()
    elapsed = (time.time() - started) * 1000
    return resp.status, resp.headers.get("Content-Type", ""), body, elapsed, resp.geturl()


# ---------- 1. 网易云 cloudsearch ----------
def check_netease_cloudsearch():
    from urllib.parse import quote
    url = "https://music.163.com/api/cloudsearch/pc?s=" + quote(f"{TARGET_TITLE} {TARGET_ARTISTS[0]}") + "&type=1&limit=30"
    try:
        status, ctype, body, elapsed, _ = http_get(url)
        data = json.loads(body.decode("utf-8"))
        songs = data.get("result", {}).get("songs", [])
        matches = []
        other_same_title = []
        for s in songs:
            ar = "/".join(a.get("name", "") for a in s.get("ar", []))
            al = s.get("al", {}).get("name", "")
            dt_ms = int(s.get("dt", 0))
            if normalize(s.get("name", "")) != normalize(TARGET_TITLE):
                continue
            title_ok = True
            artist_ok = artists_match(TARGET_ARTISTS, ar)
            verdict = duration_verdict(TARGET_DURATION_MS, dt_ms // 1000)
            if title_ok and artist_ok and verdict == "ok":
                matches.append((s["id"], ar, dt_ms, al))
            else:
                other_same_title.append((s["id"], ar, dt_ms, al, "artist=%s,verdict=%s" % (artist_ok, verdict)))
        if len(matches) == 1 and matches[0][0] == EXPECTED_NETEASE_ID:
            add("网易云 cloudsearch 严格匹配", "PASS",
                f"唯一匹配 id={matches[0][0]} 艺人={matches[0][1]} 时长={matches[0][2]}ms 专辑={matches[0][3]}；"
                f"共 {len(other_same_title)} 首同名被拒；HTTP {status}，耗时 {elapsed:.0f}ms")
            return True
        else:
            add("网易云 cloudsearch 严格匹配", "FAIL",
                f"匹配结果 {matches}（期望仅 id={EXPECTED_NETEASE_ID}）；同名被拒 {other_same_title}；HTTP {status}")
            return False
    except Exception as e:
        add("网易云 cloudsearch 严格匹配", "FAIL", f"异常：{type(e).__name__}: {e}")
        return False


# ---------- 2. 网易云外链 ----------
def check_netease_outer():
    ok = True
    for song_id, expect_audio in [(EXPECTED_NETEASE_ID, True), (REJECTED_NETEASE_ID, False)]:
        url = f"https://music.163.com/song/media/outer/url?id={song_id}.mp3"
        try:
            status, ctype, body, elapsed, final = http_get(url)
            is_audio = ctype.startswith("audio/")
            if expect_audio:
                if is_audio:
                    add(f"网易云外链 {song_id}", "PASS", f"HTTP {status} type={ctype} bytes={len(body)} 跟随重定向可读；耗时 {elapsed:.0f}ms")
                else:
                    add(f"网易云外链 {song_id}", "FAIL", f"期望音频，实际 HTTP {status} type={ctype} bytes={len(body)}")
                    ok = False
            else:
                if not is_audio:
                    add(f"网易云外链 {song_id}", "PASS", f"非音频（HTTP {status} type={ctype} bytes={len(body)}），符合预期不可播；耗时 {elapsed:.0f}ms")
                else:
                    add(f"网易云外链 {song_id}", "FAIL", f"期望非音频/404，实际 type={ctype} bytes={len(body)}")
                    ok = False
        except urllib.error.HTTPError as e:
            if not expect_audio:
                add(f"网易云外链 {song_id}", "PASS", f"HTTPError {e.code}（符合非音频预期）")
            else:
                add(f"网易云外链 {song_id}", "FAIL", f"HTTPError {e.code}")
                ok = False
        except Exception as e:
            add(f"网易云外链 {song_id}", "FAIL", f"异常：{type(e).__name__}: {e}")
            ok = False
    return ok


# ---------- 3. QQ xunhuisi ----------
def check_xunhuisi():
    url = f"https://api.xunhuisi.store/API/QQMusic/Song.php?mid={TARGET_QQ_MID}&type=json"
    try:
        status, ctype, body, elapsed, _ = http_get(url)
        data = json.loads(body.decode("utf-8"))
        title = data.get("title", "")
        singer = data.get("singer", "")
        music_url = data.get("music_url", "")
        audio_ok = False
        audio_evidence = "music_url 为空"
        if music_url:
            try:
                s2, c2, b2, e2, _ = http_get(music_url, headers={"Range": "bytes=0-1023"})
                audio_ok = c2.startswith("audio/") and s2 in (200, 206)
                audio_evidence = f"Range GET HTTP {s2} type={c2} bytes={len(b2)}，耗时 {e2:.0f}ms"
            except Exception as e:
                audio_evidence = f"Range 读取异常：{type(e).__name__}: {e}"
        title_ok = normalize(title) == normalize(TARGET_TITLE)
        singer_ok = artists_match(TARGET_ARTISTS, singer)
        if title_ok and singer_ok and audio_ok:
            add("QQ xunhuisi 直连", "PASS", f"title={title} singer={singer}；{audio_evidence}；主接口耗时 {elapsed:.0f}ms")
            return True
        add("QQ xunhuisi 直连", "FAIL", f"title_ok={title_ok} singer_ok={singer_ok} audio_ok={audio_ok}；{audio_evidence}；raw={data}")
        return False
    except Exception as e:
        add("QQ xunhuisi 直连", "FAIL", f"异常：{type(e).__name__}: {e}")
        return False


# ---------- 4. QQ cyapi ----------
def load_cyapi_key():
    if not os.path.exists(BACKEND):
        return None
    text = open(BACKEND, encoding="utf-8").read()
    m = re.search(r'qqCyAPIKey\s*=\s*"([0-9a-f]+)"', text)
    return m.group(1) if m else None


def check_cyapi():
    key = load_cyapi_key()
    if not key:
        add("QQ cyapi 直连", "SKIP", "LocalBackend.swift 中未提取到 qqCyAPIKey，跳过（密钥不入测试仓库）")
        return False
    url = f"https://cyapi.top/API/qq_music.php?apikey={key}&type=json&mid={TARGET_QQ_MID}&quality=lossless"
    try:
        status, ctype, body, elapsed, _ = http_get(url)
        data = json.loads(body.decode("utf-8"))
        if data.get("error"):
            add("QQ cyapi 直连", "FAIL", f"接口返回 error={data['error']}；HTTP {status}")
            return False
        name = data.get("name", "")
        artists = "/".join(a.get("name", "") for a in data.get("artists", []))
        duration = data.get("duration")
        album = (data.get("album") or {}).get("name", "")
        audio_url = data.get("url", "")
        audio_ok = False
        audio_evidence = "url 为空"
        if audio_url:
            try:
                s2, c2, b2, e2, _ = http_get(audio_url, headers={"Range": "bytes=0-1023"})
                audio_ok = c2.startswith("audio/") and s2 in (200, 206)
                audio_evidence = f"Range GET HTTP {s2} type={c2} bytes={len(b2)}，耗时 {e2:.0f}ms"
            except Exception as e:
                audio_evidence = f"Range 读取异常：{type(e).__name__}: {e}"
        ok = normalize(name) == normalize(TARGET_TITLE) and artists_match(TARGET_ARTISTS, artists) and audio_ok
        if ok:
            add("QQ cyapi 直连", "PASS", f"name={name} artists={artists} duration={duration}s album={album}；{audio_evidence}；主接口耗时 {elapsed:.0f}ms")
            return True
        add("QQ cyapi 直连", "FAIL", f"name={name} artists={artists} duration={duration} audio_ok={audio_ok}；{audio_evidence}")
        return False
    except Exception as e:
        add("QQ cyapi 直连", "FAIL", f"异常：{type(e).__name__}: {e}")
        return False


# ---------- 5. playlists.json 核对 ----------
def check_playlists():
    if not os.path.exists(PLAYLISTS):
        add("playlists.json 核对", "FAIL", f"文件不存在：{PLAYLISTS}")
        return False
    d = json.load(open(PLAYLISTS, encoding="utf-8"))
    playlists = d.get("playlists", [])
    total = 0
    with_mid = 0
    migu = 0
    qq = 0
    zeng_entries = []
    for p in playlists:
        for t in p.get("tracks", []):
            total += 1
            pd = t.get("providerData") or {}
            mid = pd.get("songmid") or t.get("qqMid") or ""
            if mid:
                with_mid += 1
            prov = t.get("provider", "")
            if "migu" in prov:
                migu += 1
            if "qq" in prov:
                qq += 1
            if normalize(t.get("name", "")) == normalize(TARGET_TITLE) and artists_match(TARGET_ARTISTS, t.get("artists", "")):
                zeng_entries.append({
                    "playlist": p.get("name"),
                    "artists": t.get("artists"),
                    "durationMs": t.get("durationMs"),
                    "provider": prov,
                    "localId": pd.get("localId", ""),
                    "qqMid": mid,
                })
    matched = [e for e in zeng_entries if e["qqMid"] == TARGET_QQ_MID]
    all_local_id_qq = all(e["localId"] == "qq" for e in matched)
    ok = len(matched) == len(zeng_entries) and len(matched) > 0 and all_local_id_qq
    evidence = (f"歌单数={len(playlists)} 曲目总数={total} 带 qqMid={with_mid}（覆盖率 {with_mid / total * 100:.1f}%）"
                f" migu={migu} qq={qq}；《烂情歌-曾雪雅》条目 {len(zeng_entries)} 条，"
                f"其中 qqMid={TARGET_QQ_MID} 的 {len(matched)} 条，localId 全部为 qq={all_local_id_qq}")
    for e in zeng_entries:
        evidence += f"\n  - {e}"
    add("playlists.json 核对", "PASS" if ok else "FAIL", evidence)
    return ok


# ---------- 6. Models.swift 映射核对 ----------
def check_models_mapping():
    if not os.path.exists(MODELS):
        add("Models.swift 字段映射", "FAIL", f"文件不存在：{MODELS}")
        return False
    text = open(MODELS, encoding="utf-8").read()
    has_qqmid = "qqMid = playlistItem.qqMid" in text
    has_provider = re.search(r'providerId\s*=\s*playlistItem\.qqMid\.isEmpty', text) is not None
    has_duration = "durationMs = playlistItem.durationMs" in text
    ok = has_qqmid and has_provider and has_duration
    add("Models.swift 字段映射", "PASS" if ok else "FAIL",
        f"qqMid 赋值={has_qqmid} providerId 按 qqMid 派生={has_provider} durationMs 赋值={has_duration}")
    return ok


def main():
    os.makedirs(VAL_DIR, exist_ok=True)
    t0 = time.time()
    check_netease_cloudsearch()
    check_netease_outer()
    check_xunhuisi()
    check_cyapi()
    check_playlists()
    check_models_mapping()

    now = datetime.now(timezone(timedelta(hours=8))).strftime("%Y-%m-%d %H:%M:%S %Z")
    n_pass = sum(1 for _, s, _ in results if s == "PASS")
    n_fail = sum(1 for _, s, _ in results if s == "FAIL")
    n_skip = sum(1 for _, s, _ in results if s == "SKIP")

    lines = [
        "# S14 实时 API 核验报告",
        "",
        f"- 生成时间：{now}",
        f"- 环境：env_id=vm（Linux, Python {sys.version.split()[0]}）",
        f"- 目标：《{TARGET_TITLE}》- {TARGET_ARTISTS[0]}，album={TARGET_ALBUM}，durationMs={TARGET_DURATION_MS}，qqMid={TARGET_QQ_MID}",
        f"- 汇总：**PASS={n_pass} FAIL={n_fail} SKIP={n_skip}**，总耗时 {time.time() - t0:.1f}s",
        "",
        "| # | 核验项 | 结果 | 证据摘要 |",
        "|---|---|---|---|",
    ]
    for i, (section, status, evidence) in enumerate(results, 1):
        evidence_md = evidence.replace("\n", "<br>")
        lines.append(f"| {i} | {section} | {status} | {evidence_md} |")
    lines += [
        "",
        "## 说明",
        "- 网易云 cloudsearch 严格匹配规则与 TrackMatcher 对齐：标题标准化相等、艺人至少一个共同 token、时长差 ≤ max(5s, 3%)。",
        "- cyapi apikey 不在本仓库硬编码，脚本运行时从 LocalBackend.swift 源码提取；提取失败则该项 SKIP。",
        "- 网络接口实测于 vm 云主机；QQ 外链 vkey 有时效，重跑时 music_url 为当次返回值。",
    ]
    with open(os.path.join(VAL_DIR, "live-api-report.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    print(f"\nSUMMARY: PASS={n_pass} FAIL={n_fail} SKIP={n_skip}")
    sys.exit(1 if n_fail else 0)


if __name__ == "__main__":
    main()
