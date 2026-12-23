"""Hipper PC tool. Run in the ESP-IDF terminal with 'idf.py monitor' closed.

    python tools\\snapshot.py COM6          one picture
    python tools\\snapshot.py COM6 5        5 pictures in a row
    python tools\\snapshot.py COM6 temp     only watch the chip temperature
    python tools\\snapshot.py COM6 live     live view in the web browser
    python tools\\snapshot.py COM6 record   save a picture + info every time boxes appear / are gone
    python tools\\snapshot.py COM6 watch    same as record, and also show the camera in the web browser
    python tools\\snapshot.py COM6 tune     save one picture per camera preset

If the board does not react to the PC, use the BOOT button (small 'B' button):
each press steps the picture mode OFF -> EVENT -> WATCH -> STREAM -> OFF.
"""
import base64
import csv
import html
import json
import os
import re
import sys
import time

import serial  # pyserial, already installed with ESP-IDF

NAMES = {0: "person", 1: "pole", 2: "obstacle"}
LOG_RE = re.compile(
    r"#(\d+) (?:t (\d+) )?([\d.]+) fps \| pre (\d+) model (\d+) post (\d+) ms \| chip (-?\d+) C \| "
    r"rgb (\d+) (\d+) (\d+) \| best p ([\d.]+) pole ([\d.]+) obs ([\d.]+) \| (\d+) box(?: \| st ([01]{3}))?")

LIVE_HTML = """<!doctype html><meta charset="utf-8"><title>Hipper live</title>
<style>body{background:#111;color:#eee;font:16px/1.5 sans-serif;margin:16px}
img{width:864px;max-width:100%;image-rendering:pixelated;border:1px solid #444;display:block}
#s{white-space:pre-wrap;margin-top:10px;font-family:monospace}
.k span{display:inline-block;margin-right:16px}</style>
<div class="k"><span style="color:#f33">&#9632; person</span><span style="color:#3f3">&#9632; pole</span>
<span style="color:#39f">&#9632; obstacle</span></div>
<img id="i" src="live.jpg"><div id="s">waiting...</div>
<p id="r" style="display:none"><a href="report.html" target="_blank" style="color:#8cf">report.html (saved events)</a></p>
<script>if(location.href.indexOf('records')>=0)document.getElementById('r').style.display='block'</script>
<script>
function showStatus(t){document.getElementById('s').textContent=t}
setInterval(function(){
  var im=new Image();im.onload=function(){document.getElementById('i').src=im.src};
  im.src='live.jpg?'+Date.now();
  var o=document.getElementById('st');if(o)o.remove();
  var sc=document.createElement('script');sc.id='st';sc.src='live_status.js?'+Date.now();document.body.appendChild(sc);
},200);
</script>"""


def parse_log(line):
    """'#12 6.7 fps | ...' -> dict, or None."""
    m = LOG_RE.match(line)
    if not m:
        return None
    g = m.groups()
    return dict(frame=int(g[0]), t=None if g[1] is None else int(g[1]) / 1000.0, fps=float(g[2]), pre=int(g[3]),
                model=int(g[4]), post=int(g[5]), chip=int(g[6]), rgb=(int(g[7]), int(g[8]), int(g[9])),
                best_p=float(g[10]), best_pole=float(g[11]), best_obs=float(g[12]), boxes=int(g[13]),
                st=g[14])  # st: stabilized state, e.g. "100" = person ON


def stable_text(st):
    if not st:
        return "-"
    on = [n for n, bit in zip(("person", "pole", "obstacle"), st) if bit == "1"]
    return ", ".join(on) if on else "none"


def temp_text(log_line):
    """Pulls 'chip 42 C' out of a board log line and judges it."""
    try:
        c = int(log_line.split("chip", 1)[1].split()[0])
    except Exception:
        return "chip temperature: unknown"
    if c >= 80:
        return "chip temperature: %d C  <-- TOO HOT, unplug the board now" % c
    if c >= 70:
        return "chip temperature: %d C  <-- HOT, take a break" % c
    return "chip temperature: %d C (OK)" % c


def box_lines(boxes):
    return ["%-8s %.2f  (%d,%d)-(%d,%d)" % (NAMES.get(c, "?"), s, x1, y1, x2, y2) for c, s, x1, y1, x2, y2 in boxes]


class Board:
    """Reads the board output and turns it into events."""

    def __init__(self, ser, command):
        self.ser = ser
        self.command = command  # letter sent once per second: s, e, v or None
        self.last_cmd = 0
        self.warned = False
        self.log_lines = 0
        self.got_bytes = 0
        self.last_log = ""
        self.head = None
        self.boxes = []
        self.chunks = []
        self.pictures = 0
        self.damaged = 0
        self.buf = b""

    def readline(self):
        """One line from the board, or b'' after the read timeout. Reads in big chunks (fast)."""
        while b"\n" not in self.buf:
            data = self.ser.read(max(1, self.ser.in_waiting))
            if not data:
                return b""
            self.buf += data
        line, _, self.buf = self.buf.partition(b"\n")
        return line + b"\n"

    def send(self, letter):
        try:
            self.ser.write(letter)
            return True
        except Exception:
            return False

    def poll(self):
        """Reads one line. Returns None, ('log', line), ('note', line) or ('img', jpg, boxes, tag, log_line)."""
        if self.command and self.head is None and time.time() - self.last_cmd > 1.0:
            self.last_cmd = time.time()
            if not self.send(self.command):
                # Do not keep trying: every failed try blocks reading for a moment and can damage pictures.
                self.command = None
                print("  (the board does not take requests from the PC - use the BOOT button instead)")
        data = self.readline()
        self.got_bytes += len(data)
        line = data.decode("ascii", "ignore").strip()
        if not line:
            return None
        if line.startswith("IMG_BEGIN"):
            self.head = line.split()[1:]
            self.boxes, self.chunks = [], []
        elif self.head is not None and line.startswith("IMG_BOX"):
            p = line.split()
            self.boxes.append((int(p[1]), float(p[2]), int(p[3]), int(p[4]), int(p[5]), int(p[6])))
        elif self.head is not None and line == "IMG_END":
            head, self.head = self.head, None
            try:
                jpg = base64.b64decode("".join(self.chunks))
            except Exception:
                jpg = b""
            if len(head) >= 5 and len(jpg) == int(head[4]) and jpg[:2] == b"\xff\xd8":
                self.pictures += 1
                return ("img", jpg, self.boxes, head[5] if len(head) > 5 else "request", self.last_log)
            self.damaged += 1
            return ("note", "a picture was damaged on the way and was skipped")
        elif self.head is not None:
            self.chunks.append(line)
        elif line.startswith("#"):
            self.last_log = line
            self.log_lines += 1
            return ("log", line)
        elif line.startswith(("TEMP_", "IMG_ERROR", "MODE", "TUNE ")):
            return ("note", line)
        return None

    def why_nothing(self):
        if self.got_bytes == 0:
            return "Nothing comes from the board. Right COM port? Board plugged in? 'idf.py monitor' closed?"
        if self.log_lines == 0:
            return "The board sends something, but not the hipper log. Is the newest hipper_fw3 flashed?"
        return "The board is running (%d log lines) but sends no picture." % self.log_lines


def write_replace(path, data):
    tmp = path + ".tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    for _ in range(20):
        try:
            os.replace(tmp, path)
            return
        except OSError:  # the browser is reading the file right now
            time.sleep(0.02)


def take_pictures(ser, count):
    board = Board(ser, b"s")
    print("waiting for the board... (no picture after 10 s? press the BOOT button twice)")
    saved, t0 = 0, time.time()
    while saved < count:
        ev = board.poll()
        if ev and ev[0] == "note":
            print("  !!", ev[1])
        if ev and ev[0] == "img":
            _, jpg, boxes, tag, log = ev
            i = 1
            while os.path.exists("snapshot_%03d.jpg" % i):
                i += 1
            path = "snapshot_%03d.jpg" % i
            with open(path, "wb") as f:
                f.write(jpg)
            print("saved", os.path.abspath(path))
            print("  " + temp_text(log))
            for t in box_lines(boxes) or ["no box in this picture"]:
                print("  " + t)
            if saved == 0 and hasattr(os, "startfile"):
                os.startfile(path)
            saved += 1
            t0 = time.time()
        elif time.time() - t0 > 20:
            print(board.why_nothing())
            print("-> Press the BOOT button until the terminal shows 'MODE STREAM'.")
            t0 = time.time()
    board.send(b"o")


def capture_tune(ser):
    folder = os.path.abspath(os.path.join("records", time.strftime("%Y%m%d_%H%M%S") + "_tune"))
    os.makedirs(folder)
    board = Board(ser, b"t")
    preset = None
    saved = set()
    print("Saving TUNE pictures to", folder)
    print("Keep the scene fixed. If the camera is idle, enable protection in the app.")
    try:
        while True:
            ev = board.poll()
            if not ev:
                continue
            if ev[0] == "note" and ev[1].startswith("TUNE "):
                _, index, total, _, name = ev[1].split(maxsplit=4)
                board.command = None
                preset = int(index), int(total), name
                print("Measuring", index, name)
            elif ev[0] == "img" and ev[3] == "tune" and preset:
                index, total, name = preset
                if index in saved:
                    continue
                slug = re.sub(r"[^a-zA-Z0-9_+-]+", "_", name)
                path = os.path.join(folder, "%02d_%s.jpg" % (index, slug))
                with open(path, "wb") as f:
                    f.write(ev[1])
                saved.add(index)
                print("Saved", path)
                if len(saved) == total:
                    break
    finally:
        board.send(b"o")
        print("Saved %d presets in %s" % (len(saved), folder))


def watch_temp(ser):
    board = Board(ser, None)
    print("watching temperature, press Ctrl+C to stop")
    last = 0
    while True:
        ev = board.poll()
        if ev and ev[0] == "note":
            print("!!", ev[1])
        elif ev and ev[0] == "log" and time.time() - last >= 1.0:
            last = time.time()
            print(time.strftime("%H:%M:%S"), temp_text(ev[1]))


def live(ser):
    import webbrowser
    folder = os.path.abspath("live_view")
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "live.html"), "w", encoding="utf-8") as f:
        f.write(LIVE_HTML)
    board = Board(ser, b"v")
    print("live view: waiting for the first picture. Press Ctrl+C to stop.")
    print("Nothing after 10 s? Press the BOOT button until this window shows 'MODE STREAM'.")
    opened, n, t_start = False, 0, time.time()
    try:
        while True:
            ev = board.poll()
            if ev and ev[0] == "note":
                print("  !!", ev[1])
            if not ev or ev[0] != "img":
                continue
            _, jpg, boxes, tag, log = ev
            write_replace(os.path.join(folder, "live.jpg"), jpg)
            n += 1
            d = parse_log(log)
            best = "best score: person %.2f  pole %.2f  obstacle %.2f" % (d["best_p"], d["best_pole"], d["best_obs"]) if d else ""
            status = "%s   picture #%d (%.1f per second)\n%s\n%s\n%s" % (
                time.strftime("%H:%M:%S"), n, n / (time.time() - t_start), temp_text(log), best,
                "\n".join(box_lines(boxes)) or "no box")
            write_replace(os.path.join(folder, "live_status.js"),
                          ("showStatus(%s);" % json.dumps(status)).encode("utf-8"))
            if not opened:
                page = os.path.join(folder, "live.html")
                print("first picture received. Opening", page)
                webbrowser.open("file:///" + page.replace("\\", "/"))
                opened = True
    finally:
        board.send(b"o")


REPORT_CSS = """body{font:15px/1.5 'Malgun Gothic',sans-serif;margin:20px;background:#f6f6f6;color:#111}
h1{font-size:20px} .sum{background:#fff;border:1px solid #ddd;padding:12px 16px;margin-bottom:16px}
.ev{background:#fff;border:1px solid #ddd;margin-bottom:12px;padding:10px;display:flex;gap:14px;flex-wrap:wrap}
.ev img{width:432px;image-rendering:pixelated;border:1px solid #999}
.tag{display:inline-block;padding:1px 8px;color:#fff;font-weight:bold}
.appear{background:#c62828}.gone{background:#555} table{border-collapse:collapse}
td{padding:1px 10px 1px 0;vertical-align:top} .mono{font-family:monospace}"""


class Stats:
    """Per-frame statistics from the log lines: raw boxes vs stabilized state."""

    def __init__(self):
        self.frames = self.raw_on = self.raw_flips = self.st_on = self.st_flips = 0
        self.has_st = False
        self.prev_raw = self.prev_st = None

    def add(self, d):
        self.frames += 1
        raw = d["boxes"] > 0
        self.raw_on += raw
        if self.prev_raw is not None and raw != self.prev_raw:
            self.raw_flips += 1
        self.prev_raw = raw
        if d["st"] is not None:
            self.has_st = True
            st = "1" in d["st"]
            self.st_on += st
            if self.prev_st is not None and st != self.prev_st:
                self.st_flips += 1
            self.prev_st = st

    def html(self):
        if not self.frames:
            return ""
        f = self.frames
        text = "<b>원본(프레임별)</b> %d프레임 중 %d프레임에서 박스 (%.0f%%), 켜짐/꺼짐 %d번" % (
            f, self.raw_on, 100.0 * self.raw_on / f, self.raw_flips)
        if self.has_st:
            text += "<br><b>안정화 후</b> %d프레임에서 '있음' (%.0f%%), 켜짐/꺼짐 %d번" % (
                self.st_on, 100.0 * self.st_on / f, self.st_flips)
        return text


def write_report(folder, events, started, frames, fps_sum, stats=None):
    """Rewrites report.html from the list of events (called after every event)."""
    appear = [e for e in events if e["event"] == "appear"]
    spans = [e["lasted"] for e in events if e["event"] == "gone" and e["lasted"] is not None]
    rows = []
    for e in events:
        label = "나타남 (0 box → box)" if e["event"] == "appear" else "사라짐 (box → 0 box)"
        info = [("시각", e["time"]), ("시작 후", "%.1f초" % e["t"]), ("프레임", "#%s" % e["frame"])]
        if e["event"] == "appear":
            info.append(("잡힌 객체", "<br>".join(html.escape(t) for t in e["box_text"]) or "-"))
        elif e["lasted"] is not None:
            info.append(("잡혀 있던 시간", "%.1f초%s" % (e["lasted"], (" (%d프레임)" % e["lasted_frames"])
                                                   if e.get("lasted_frames") is not None else "")))
        if e.get("stable"):
            info.append(("안정화 상태", html.escape(e["stable"])))
        info += [("최고 점수", "person %s / pole %s / obstacle %s" % (e["best_p"], e["best_pole"], e["best_obs"])),
                 ("속도 / 칩 온도", "%s fps / %s C" % (e["fps"], e["chip"])), ("파일", e["file"])]
        rows.append('<div class="ev"><a href="%s"><img src="%s"></a><div><span class="tag %s">%d. %s</span>'
                    '<table class="mono">%s</table></div></div>' % (
                        e["file"], e["file"], e["event"], e["no"], label,
                        "".join("<tr><td>%s</td><td>%s</td></tr>" % kv for kv in info)))
    dur = time.time() - started
    summary = ("<b>실험 시작</b> %s &nbsp; <b>길이</b> %.0f초 &nbsp; <b>받은 프레임</b> %d &nbsp; <b>평균 속도</b> %s fps<br>"
               "<b>객체가 나타난 횟수</b> %d &nbsp; <b>한 번 잡혔을 때 유지된 시간</b> %s" % (
                   time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(started)), dur, frames,
                   ("%.1f" % (fps_sum / frames)) if frames else "-", len(appear),
                   ("평균 %.1f초 (최소 %.1f, 최대 %.1f)" % (sum(spans) / len(spans), min(spans), max(spans))) if spans else "-"))
    if stats is not None and stats.frames:
        summary += "<br>" + stats.html()
    page = ('<!doctype html><meta charset="utf-8"><title>Hipper record</title><style>%s</style>'
            '<h1>히퍼 검출 기록</h1><div class="sum">%s<br><span style="color:#666">빨강 = person, 초록 = pole, '
            '파랑 = obstacle. 전체 프레임 로그는 log.txt, 표는 events.csv</span></div>%s' % (
                REPORT_CSS, summary, "".join(rows) or "<p>아직 기록된 이벤트가 없습니다.</p>"))
    write_replace(os.path.join(folder, "report.html"), page.encode("utf-8"))


def record(ser, preview=False):
    started = time.time()
    folder = os.path.abspath(os.path.join("records", time.strftime("%Y%m%d_%H%M%S")))
    os.makedirs(folder)
    board = Board(ser, b"w" if preview else b"e")
    want_mode = "MODE WATCH" if preview else "MODE EVENT"
    shown, opened = 0, False
    if preview:
        with open(os.path.join(folder, "live.html"), "w", encoding="utf-8") as f:
            f.write(LIVE_HTML)
    events, frames, fps_sum, appear_t, last_note = [], 0, 0.0, None, time.time()
    stats, appear_frame = Stats(), None
    fields = ["no", "time", "t", "event", "frame", "n_boxes", "boxes", "stable", "lasted", "lasted_frames",
              "best_p", "best_pole", "best_obs", "fps", "chip", "file"]
    print("recording to", folder)
    print("report  :", os.path.join(folder, "report.html"))
    if preview:
        print("live view:", os.path.join(folder, "live.html"), "(open this file again if you closed the browser)")
    print("If this window does not show '%s' within 5 s, press the BOOT button until it does." % want_mode)
    print("Stop with Ctrl+C (or just close this window). Then open report.html in that folder.")
    log_f = open(os.path.join(folder, "log.txt"), "w", encoding="utf-8")
    csv_f = open(os.path.join(folder, "events.csv"), "w", newline="", encoding="utf-8-sig")
    writer = csv.DictWriter(csv_f, fieldnames=fields, extrasaction="ignore")
    writer.writeheader()
    write_report(folder, events, started, frames, fps_sum, stats)
    try:
        while True:
            ev = board.poll()
            if time.time() - last_note > 10:
                last_note = time.time()
                print("  %s  running: %d frames, %d pictures received (%d damaged), %d events" % (
                    time.strftime("%H:%M:%S"), frames, board.pictures, board.damaged, len(events)))
                if frames == 0:
                    print("  " + board.why_nothing())
            if not ev:
                continue
            if ev[0] == "log":
                frames += 1
                d = parse_log(ev[1])
                if d:
                    fps_sum += d["fps"]
                    stats.add(d)
                log_f.write("%s %s\n" % (time.strftime("%H:%M:%S"), ev[1]))
                log_f.flush()
            elif ev[0] == "note":
                print("  !!", ev[1])
                log_f.write("%s %s\n" % (time.strftime("%H:%M:%S"), ev[1]))
            if preview and ev[0] == "img":
                import webbrowser
                shown += 1
                d = parse_log(ev[4]) or {}
                write_replace(os.path.join(folder, "live.jpg"), ev[1])
                status = "%s   picture #%d (%s)   events saved: %d\n%s\nbest score: person %s  pole %s  obstacle %s\n%s" % (
                    time.strftime("%H:%M:%S"), shown, ev[3], len(events) + (ev[3] in ("appear", "gone")),
                    temp_text(ev[4]), d.get("best_p", "?"), d.get("best_pole", "?"), d.get("best_obs", "?"),
                    "\n".join(box_lines(ev[2])) or "no box")
                write_replace(os.path.join(folder, "live_status.js"),
                              ("showStatus(%s);" % json.dumps(status)).encode("utf-8"))
                if not opened:
                    opened = True
                    webbrowser.open("file:///" + os.path.join(folder, "live.html").replace("\\", "/"))
            if ev[0] == "img" and ev[3] in ("appear", "gone"):
                _, jpg, boxes, tag, log = ev
                d = parse_log(log) or {}
                no = len(events) + 1
                kinds = "_".join(sorted(set(NAMES.get(b[0], "x") for b in boxes))) or "none"
                name = "%04d_%s_%s.jpg" % (no, tag, kinds)
                with open(os.path.join(folder, name), "wb") as f:
                    f.write(jpg)
                now = time.time()
                # Use the board clock (field t of the log line) when available: the PC clock can lag.
                clock = d.get("t") if d.get("t") is not None else now
                lasted = lasted_frames = None
                if tag == "appear":
                    if appear_t is None:
                        appear_t, appear_frame = clock, d.get("frame")
                elif appear_t is not None:
                    lasted = clock - appear_t
                    if appear_frame is not None and d.get("frame") is not None:
                        lasted_frames = d["frame"] - appear_frame
                    if not (d.get("st") and "1" in d["st"]):
                        appear_t = appear_frame = None
                e = dict(no=no, time=time.strftime("%H:%M:%S"), t=round(now - started, 1), event=tag,
                         frame=d.get("frame", ""), n_boxes=len(boxes), box_text=box_lines(boxes),
                         boxes="; ".join(box_lines(boxes)), lasted=None if lasted is None else round(lasted, 1),
                         lasted_frames=lasted_frames, stable=stable_text(d.get("st")),
                         best_p=d.get("best_p", ""), best_pole=d.get("best_pole", ""), best_obs=d.get("best_obs", ""),
                         fps=d.get("fps", ""), chip=d.get("chip", ""), file=name)
                events.append(e)
                writer.writerow(e)
                csv_f.flush()
                write_report(folder, events, started, frames, fps_sum, stats)
                print("  %s  #%d %-6s %s" % (e["time"], no, tag, e["boxes"] or ""))
    finally:
        write_report(folder, events, started, frames, fps_sum, stats)
        log_f.close()
        csv_f.close()
        board.send(b"o")
        print("saved %d events. Open:" % len(events), os.path.join(folder, "report.html"))


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return
    port = sys.argv[1]
    mode = sys.argv[2] if len(sys.argv) > 2 else "1"
    ser = serial.Serial()
    ser.port, ser.baudrate, ser.timeout = port, 115200, 1
    ser.write_timeout = 0.3  # never hang on sending
    ser.dtr = False  # do not reset the board when opening the port
    ser.rts = False
    ser.open()
    try:
        ser.set_buffer_size(rx_size=1 << 20)  # Windows: big receive buffer so pictures are not cut
    except Exception:
        pass
    try:
        if mode == "temp":
            watch_temp(ser)
        elif mode == "live":
            live(ser)
        elif mode == "record":
            record(ser)
        elif mode == "watch":
            record(ser, preview=True)
        elif mode == "tune":
            capture_tune(ser)
        else:
            take_pictures(ser, int(mode) if mode.isdigit() else 1)
    except KeyboardInterrupt:
        pass
    finally:
        ser.close()


if __name__ == "__main__":
    main()
