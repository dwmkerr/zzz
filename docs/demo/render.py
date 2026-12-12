"""Render docs/demo.svg: an animated mock of the Zzz menu bar item and menu.

The SVG is a sequence of frames, each a <g> shown for its slot by a step-end
opacity keyframe, so it animates on GitHub without JavaScript.

    python3 docs/demo/render.py
"""

from pathlib import Path

W, H = 720, 436
BAR_H = 28
ICON_X = 392  # left edge of the zzz item in the menu bar
MENU_X, MENU_Y, MENU_W = 372, 34, 300
ROW = 24
INSET = 30  # menu item titles start here, as on macOS

ORANGE, RED, BLUE, GREY = "#ff9f0a", "#ff453a", "#0a84ff", "#98989d"
# Single quotes inside: the value goes into double-quoted XML attributes.
FONT = "-apple-system,BlinkMacSystemFont,'SF Pro Text','Helvetica Neue',Arial,sans-serif"


def zzz(x, y, color="#fff", opacity=1.0):
    # Big Z top-left, smaller z's trailing down, like the SF Symbol.
    return (
        f'<g fill="{color}" opacity="{opacity}" font-family="{FONT}" font-weight="600">'
        f'<text x="{x}" y="{y + 11}" font-size="13">Z</text>'
        f'<text x="{x + 9}" y="{y + 15}" font-size="10">z</text>'
        f'<text x="{x + 3}" y="{y + 19}" font-size="7">z</text></g>'
    )


def triangle(cx, cy, size, color):
    h = size * 0.9
    pts = f"{cx},{cy - h / 2} {cx + size / 2},{cy + h / 2} {cx - size / 2},{cy + h / 2}"
    return (
        f'<polygon points="{pts}" fill="{color}" stroke="{color}" stroke-width="{size / 8}" stroke-linejoin="round"/>'
        f'<text x="{cx}" y="{cy + h * 0.38}" font-size="{size * 0.72}" font-weight="800" fill="#fff" '
        f'text-anchor="middle" font-family="{FONT}">!</text>'
    )


def octagon(cx, cy, size, color):
    r, k = size / 2, size / 2 * 0.414
    pts = " ".join(
        f"{cx + dx},{cy + dy}"
        for dx, dy in [(-k, -r), (k, -r), (r, -k), (r, k), (k, r), (-k, r), (-r, k), (-r, -k)]
    )
    return (
        f'<polygon points="{pts}" fill="{color}"/>'
        f'<text x="{cx}" y="{cy + size * 0.27}" font-size="{size * 0.72}" font-weight="800" fill="#fff" '
        f'text-anchor="middle" font-family="{FONT}">!</text>'
    )


def eye(cx, cy, size, color):
    # The closed eye flipped open: lashes stand up from the upper lid.
    w, mid = size / 2, cy + size * 0.14
    lashes = "".join(
        f"M{cx + size * dx},{mid - size * (0.34 if dx == 0 else 0.26)} l{size * dx * 0.3},{-size * (0.26 if dx == 0 else 0.22)}"
        for dx in (-0.3, 0, 0.3)
    )
    return (
        f'<path d="M{cx - w * 0.9},{mid} C{cx - w * 0.4},{mid - size * 0.45} {cx + w * 0.4},{mid - size * 0.45} {cx + w * 0.9},{mid} '
        f'C{cx + w * 0.4},{mid + size * 0.4} {cx - w * 0.4},{mid + size * 0.4} {cx - w * 0.9},{mid} Z {lashes}" '
        f'fill="none" stroke="{color}" stroke-width="{size / 8}" stroke-linecap="round" stroke-linejoin="round"/>'
        f'<circle cx="{cx}" cy="{mid - size * 0.02}" r="{size * 0.15}" fill="{color}"/>'
    )


def closed_eye(cx, cy, size, color):
    # Matches the app's hand-drawn lid: SF Symbols has no closed eye.
    w, lid = size / 2, cy - size * 0.12
    lashes = "".join(
        f"M{cx + size * dx},{cy + size * 0.2} l{size * dx * 0.3},{size * 0.24}" for dx in (-0.3, 0, 0.3)
    )
    return (
        f'<path d="M{cx - w * 0.9},{lid} C{cx - w * 0.4},{lid + size * 0.45} {cx + w * 0.4},{lid + size * 0.45} {cx + w * 0.9},{lid} {lashes}" '
        f'fill="none" stroke="{color}" stroke-width="{size / 8}" stroke-linecap="round"/>'
    )


def hourglass(cx, cy, size, color):
    s = size / 2
    return (
        f'<path d="M{cx - s * 0.7},{cy - s} h{s * 1.4} M{cx - s * 0.7},{cy + s} h{s * 1.4} '
        f'M{cx - s * 0.55},{cy - s} C{cx - s * 0.55},{cy - s * 0.2} {cx + s * 0.55},{cy + s * 0.2} {cx + s * 0.55},{cy + s} '
        f'M{cx + s * 0.55},{cy - s} C{cx + s * 0.55},{cy - s * 0.2} {cx - s * 0.55},{cy + s * 0.2} {cx - s * 0.55},{cy + s}" '
        f'fill="none" stroke="{color}" stroke-width="{size / 9}" stroke-linecap="round"/>'
    )


def moon(cx, cy, size, color):
    r = size / 2
    return (
        f'<path d="M{cx + r * 0.3},{cy - r} A{r},{r} 0 1 0 {cx + r},{cy + r * 0.35} '
        f'A{r * 0.8},{r * 0.8} 0 0 1 {cx + r * 0.3},{cy - r} Z" fill="{color}"/>'
    )


def text(x, y, s, size=13, color="#fff", weight=400, anchor="start"):
    s = s.replace("&", "&amp;").replace("<", "&lt;")
    return (
        f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}" font-weight="{weight}" '
        f'text-anchor="{anchor}" font-family="{FONT}">{s}</text>'
    )


def menu_bar(severity="none", countdown=None, pressed=False):
    out = []
    if pressed:
        out.append(f'<rect x="{ICON_X - 6}" y="3" width="{36 + (30 if countdown else 0)}" height="22" rx="5" fill="#ffffff" opacity="0.18"/>')
    out.append(zzz(ICON_X, 5, *((RED, 1) if severity == "alert" else ("#fff", 0.5))))
    if severity == "none":
        out.append(f'<g opacity="0.5">{closed_eye(ICON_X + 22, 20, 10, "#fff")}</g>')
    if severity == "timed":
        out.append(eye(ICON_X + 22, 20, 10, "#fff"))
    if severity == "warn":
        out.append(triangle(ICON_X + 22, 20, 9, ORANGE))
    if severity == "alert":
        out.append(octagon(ICON_X + 22, 20, 10, RED))
    if countdown:
        out.append(text(ICON_X + 30, 19, countdown, 12, "#fff", 500))
    return "".join(out)


def menu(status, detail, icon, ticks, hover=None, title_color="#fff"):
    """ticks: set of item names with a checkmark; hover: item name highlighted."""
    rows = [
        ("header", None),
        ("sep", None),
        ("section", "Sleep After"),
        ("item", "Reset"),
        ("item", "1 Hour"),
        ("item", "2 Hours"),
        ("item", "4 Hours"),
        ("item", "Never"),
        ("sep", None),
        ("section", "Settings"),
        ("item", "Stay Awake When Lid Closed"),
        ("item", "Launch at Login"),
        ("item", "Sleep at 10% Battery"),
        ("sep", None),
        ("item", "Show Log…"),
        ("item", "Quit Zzz"),
    ]
    heights = {"header": 46, "sep": 11, "section": 22, "item": ROW}
    total = sum(heights[k] for k, _ in rows) + 10
    out = [
        f'<rect x="{MENU_X}" y="{MENU_Y}" width="{MENU_W}" height="{total}" rx="11" fill="#2c2c2e" '
        f'fill-opacity="0.96" stroke="#ffffff" stroke-opacity="0.12"/>'
    ]
    y = MENU_Y + 5
    for kind, label in rows:
        h = heights[kind]
        if kind == "header":
            out.append(icon(MENU_X + 17, y + h / 2, 18))
            out.append(text(MENU_X + INSET, y + 20, status, 13, title_color, 700))
            out.append(text(MENU_X + INSET, y + 37, detail, 11, GREY))
        elif kind == "sep":
            out.append(f'<line x1="{MENU_X + INSET}" x2="{MENU_X + MENU_W - 14}" y1="{y + h / 2}" y2="{y + h / 2}" stroke="#fff" stroke-opacity="0.12"/>')
        elif kind == "section":
            out.append(text(MENU_X + INSET, y + 15, label, 11, GREY, 600))
        else:
            if label == hover:
                out.append(f'<rect x="{MENU_X + 5}" y="{y}" width="{MENU_W - 10}" height="{h}" rx="5" fill="{BLUE}"/>')
            if label in ticks:
                out.append(text(MENU_X + 13, y + 16.5, "✓", 13, "#fff", 600))
            out.append(text(MENU_X + INSET, y + 16.5, label, 13))
            if label == "Show Log…":
                out.append(text(MENU_X + MENU_W - 14, y + 16.5, "⌘L", 13, GREY, anchor="end"))
            if label == "Quit Zzz":
                out.append(text(MENU_X + MENU_W - 14, y + 16.5, "⌘Q", 13, GREY, anchor="end"))
        y += h
    return "".join(out)


def cursor(x, y):
    return (
        f'<path transform="translate({x},{y})" d="M0,0 L0,16 L4.5,12 L7.5,18.5 L10,17.5 L7,11 L12.5,11 Z" '
        f'fill="#000" stroke="#fff" stroke-width="1.2" stroke-linejoin="round"/>'
    )


def row_y(label):
    order = ["Reset", "1 Hour", "2 Hours", "4 Hours", "Never"]
    sleep_after = MENU_Y + 5 + 46 + 11 + 22
    if label == "Stay Awake When Lid Closed":
        # Below the Sleep After rows, a separator and the Settings header.
        return sleep_after + len(order) * ROW + 11 + 22 + 12
    return sleep_after + order.index(label) * ROW + 12


DETAIL = "Chip 41°C · Battery 82%"
DEFAULTS = {"Launch at Login", "Sleep at 10% Battery"}
normal_icon = lambda cx, cy, s: moon(cx, cy, s, GREY)
timed_icon = lambda cx, cy, s: hourglass(cx, cy, s, BLUE)
warn_icon = lambda cx, cy, s: triangle(cx, cy, s, ORANGE)
alert_icon = lambda cx, cy, s: octagon(cx, cy, s, RED)
at_icon = (ICON_X + 10, 14)

# (seconds, frame contents)
FRAMES = [
    (1.4, menu_bar("none") + cursor(560, 150)),
    (0.5, menu_bar("none") + cursor(*at_icon)),
    (1.3, menu_bar("none", pressed=True) + menu("Status: Sleep when idle 10m", DETAIL, normal_icon, DEFAULTS) + cursor(*at_icon)),
    (0.9, menu_bar("none", pressed=True) + menu("Status: Sleep when idle 10m", DETAIL, normal_icon, DEFAULTS, hover="2 Hours") + cursor(MENU_X + 120, row_y("2 Hours"))),
    (1.6, menu_bar("timed", "2h") + cursor(MENU_X + 120, row_y("2 Hours"))),
    (1.0, menu_bar("timed", "1h59") + cursor(*at_icon)),
    (1.3, menu_bar("timed", "1h59", pressed=True) + menu("Status: Sleep after 1h59m", DETAIL, timed_icon, DEFAULTS | {"2 Hours"}) + cursor(*at_icon)),
    (0.9, menu_bar("timed", "1h59", pressed=True) + menu("Status: Sleep after 1h59m", DETAIL, timed_icon, DEFAULTS | {"2 Hours"}, hover="Never") + cursor(MENU_X + 120, row_y("Never"))),
    (1.6, menu_bar("warn") + cursor(MENU_X + 120, row_y("Never"))),
    (1.2, menu_bar("warn", pressed=True) + menu("Status: Never Sleep", DETAIL, warn_icon, DEFAULTS | {"Never"}) + cursor(*at_icon)),
    (0.9, menu_bar("warn", pressed=True) + menu("Status: Never Sleep", DETAIL, warn_icon, DEFAULTS | {"Never"}, hover="Stay Awake When Lid Closed") + cursor(MENU_X + 150, row_y("Stay Awake When Lid Closed"))),
    (1.6, menu_bar("alert", pressed=True) + menu("Status: Never Sleep", DETAIL, alert_icon, DEFAULTS | {"Never", "Stay Awake When Lid Closed"}, title_color=RED) + cursor(MENU_X + 150, row_y("Stay Awake When Lid Closed"))),
    (2.4, menu_bar("alert") + cursor(560, 150)),
]


def render():
    total = sum(d for d, _ in FRAMES)
    css, groups, t = [], [], 0.0
    for i, (d, body) in enumerate(FRAMES):
        start, end = t / total * 100, (t + d) / total * 100
        steps = f"0%{{opacity:{1 if i == 0 else 0}}}"
        if i:
            steps += f"{start:.3f}%{{opacity:1}}"
        steps += f"{end:.3f}%{{opacity:0}}100%{{opacity:0}}"
        css.append(f"@keyframes f{i}{{{steps}}}.f{i}{{animation:f{i} {total:.2f}s step-end infinite}}")
        groups.append(f'<g class="f{i}">{body}</g>')
        t += d

    clock = text(W - 14, 19, "Thu 10 Dec  09:41", 13, "#fff", 500, "end")
    wifi = (
        f'<path d="M{W - 152},16 a9,9 0 0 1 14,0 M{W - 149},19 a5,5 0 0 1 8,0" fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round"/>'
        f'<circle cx="{W - 145}" cy="21.5" r="1.4" fill="#fff"/>'
    )
    battery = (
        f'<rect x="{W - 190}" y="9" width="22" height="11" rx="3" fill="none" stroke="#fff" stroke-opacity="0.6"/>'
        f'<rect x="{W - 188}" y="11" width="15" height="7" rx="1.5" fill="#fff"/>'
        f'<rect x="{W - 167}" y="12.5" width="1.6" height="4" rx="0.8" fill="#fff" fill-opacity="0.6"/>'
    )
    apps = text(18, 19, "Finder", 13, "#fff", 700) + text(76, 19, "File   Edit   View   Go   Window   Help", 13, "#fff", 400)
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" role="img" aria-label="Zzz demo: set Sleep After 2 Hours and see the countdown, switch to Never Sleep for a warning, then stay awake with the lid closed for a red alert">
<style>text{{white-space:pre}}g[class^=f]{{opacity:0}}{"".join(css)}</style>
<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1d2b4f"/><stop offset="1" stop-color="#4a2148"/></linearGradient></defs>
<rect width="{W}" height="{H}" rx="12" fill="url(#bg)"/>
<path d="M0,12 a12,12 0 0 1 12,-12 h{W - 24} a12,12 0 0 1 12,12 v{BAR_H - 12} h-{W} Z" fill="#000" fill-opacity="0.35"/>
{apps}{battery}{wifi}{clock}
{"".join(groups)}
</svg>
'''
    out = Path(__file__).resolve().parent.parent / "demo.svg"
    out.write_text(svg)
    print(f"wrote {out} ({len(svg)} bytes, {total:.1f}s loop)")


if __name__ == "__main__":
    render()
