#!/usr/bin/env python3
"""Draws a page dumped by tools/dump.lua as a picture: python3 tools/preview.py dump.json out.png "caption".
The window's frame, tabs and boxes are drawn here; icons are the game's own art in tools/art, which is not
kept in the repository: the PNG files come from github.com/Gethe/wow-ui-textures (class circles, status and
rank icons, coins, item icons by the names in tools/items.lua), the font is Belleza, and portrait.png is
LeatherGearSolid/Art/Portrait.tga."""
import json, sys, os, html, re, subprocess, hashlib

ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "art")
W, H, OX, OY, FW, FH = 1084, 704, 62, 55, 960, 594
LAYER = {"BACKGROUND": 0, "BORDER": 1, "ARTWORK": 2, "OVERLAY": 3}
FONT = {
    "GameFontNormal": (12, "#ffd100"), "GameFontNormalSmall": (10.5, "#ffd100"), "GameFontNormalLarge": (16, "#ffd100"),
    "GameFontNormalHuge": (20, "#ffd100"), "GameFontHighlight": (12, "#ffffff"), "GameFontHighlightSmall": (10.5, "#ffffff"),
    "GameFontHighlightLarge": (16, "#ffffff"), "GameFontDisable": (12, "#808080"), "GameFontDisableSmall": (10.5, "#808080"),
    "GameFontHighlightMedium": (14, "#ffffff"), "GameFontNormalMed3": (14, "#ffd100"), "GameFontNormalMed2": (13, "#ffd100"),
}

def rgba(c, a=None):
    r, g, b = [round(max(0, min(1, v)) * 255) for v in c[:3]]
    alpha = c[3] if len(c) > 3 and c[3] is not None else 1
    if a is not None: alpha *= a
    return f"rgba({r},{g},{b},{alpha:.3f})"

def markup(text):
    """The game's colour codes and inline textures, as spans."""
    out, i, open_ = [], 0, 0
    for m in re.finditer(r"\|c([0-9a-fA-F]{8})|\|r|\|T([^|]*)\|t|\|n", text):
        out.append(html.escape(text[i:m.start()]))
        i = m.end()
        if m.group(1):
            out.append(f'<span style="color:#{m.group(1)[2:]}">'); open_ += 1
        elif m.group(0) == "|r":
            if open_: out.append("</span>"); open_ -= 1
        elif m.group(0) == "|n":
            out.append("<br>")
        else:
            path = m.group(2).split(":")[0].replace("\\", "/").split("/")[-1].lower()
            f = os.path.join(ART, path + ".png")
            if os.path.exists(f): out.append(f'<img src="{f}" style="height:1em;vertical-align:-0.12em">')
    out.append(html.escape(text[i:]))
    out.append("</span>" * open_)
    return "".join(out).replace("\n", "<br>")

def tex_div(o, x, y, w, h, z, alpha):
    st = f"left:{x:.1f}px;top:{y:.1f}px;width:{w:.1f}px;height:{h:.1f}px;z-index:{z};"
    a = alpha * (o.get("c_SetAlpha", [1])[0] if o.get("c_SetAlpha") else 1)
    if o.get("c_SetColorTexture"):
        c = o["c_SetColorTexture"]
        if len(c) < 4: c = c + [1]
        if c[3] * a <= 0: return ""
        return f'<div class="o" style="{st}background:{rgba(c, a)}"></div>'
    t = o.get("c_SetTexture")
    if not t or t[0] is None: return ""
    name = str(t[0]).replace("\\", "/").split("/")[-1].lower()
    f = os.path.join(ART, name + ".png")
    if name == "ui-questtitlehighlight":
        v = o.get("c_SetVertexColor", [1, 1, 1, 1])
        return f'<div class="o" style="{st}background:linear-gradient(90deg,{rgba(v[:3]+[0.05])},{rgba(v[:3]+[0.26*(v[3] if len(v)>3 else 1)])} 30%,{rgba(v[:3]+[0.26*(v[3] if len(v)>3 else 1)])} 70%,{rgba(v[:3]+[0.05])});border-top:1px solid {rgba(v[:3]+[0.55])};border-bottom:1px solid {rgba(v[:3]+[0.55])};box-sizing:border-box;opacity:{a}"></div>'
    if not os.path.exists(f):
        if isinstance(t[0], (int, float)) or "icons" in str(t[0]).lower():
            hue = int(hashlib.md5(str(t[0]).encode()).hexdigest()[:4], 16) % 360
            return f'<div class="o" style="{st}background:linear-gradient(135deg,hsl({hue},45%,42%),hsl({(hue+40)%360},50%,18%));border:1px solid #000;box-sizing:border-box;opacity:{a}"></div>'
        return ""
    tc = o.get("c_SetTexCoord") or [0, 1, 0, 1]
    l, r, tp, b = tc[:4]
    bw, bh = w / max(r - l, 1e-6), h / max(b - tp, 1e-6)
    v = o.get("c_SetVertexColor")
    filt = ""
    if o.get("c_SetDesaturated", [False])[0]: filt = "filter:grayscale(1);"
    return f'<div class="o" style="{st}background:url({f}) no-repeat;background-size:{bw:.1f}px {bh:.1f}px;background-position:{-l*bw:.1f}px {-tp*bh:.1f}px;opacity:{a};{filt}"></div>'

def render(dump, caption):
    objs = {o["id"]: o for o in dump}
    kids = {}
    for o in dump: kids.setdefault(o.get("parent"), []).append(o)
    def chain_alpha(o):
        a, n = 1.0, 0
        while o is not None and n < 60:
            if o["type"] == "frame" and o.get("c_SetAlpha"): a *= o["c_SetAlpha"][0]
            o = objs.get(o.get("parent")); n += 1
        return a
    def depth(o):
        d = 0
        while o is not None and d < 60:
            o = objs.get(o.get("parent")); d += 1
        return d
    parts = []
    root = min(objs)
    tabs = []
    for o in dump:
        r = o.get("rect")
        tpl = o.get("p_template")
        d = depth(o)
        a = chain_alpha(o)
        if tpl == "TabSystemTopButtonTemplate":
            tabs.append(o); continue
        if not r and o.get("kind") == "EditBox" and o.get("text"):
            # The text of a box that scrolls sits in the box round it
            up = objs.get(o.get("parent"))
            while up is not None and not up.get("rect"): up = objs.get(up.get("parent"))
            r = up and up.get("rect")
        if o["id"] == root or not r: continue
        x, y, w, h = r[0], r[1], r[2] - r[0], r[3] - r[1]
        if o["type"] == "tex":
            if o.get("p_layer") == "HIGHLIGHT": continue
            z = d * 10 + LAYER.get(o.get("p_layer"), 2)
            if w <= 0 or h <= 0: continue
            parts.append(tex_div(o, x, y, w, h, z, a))
        elif o["type"] == "text":
            text = o.get("text") or ""
            if not text: continue
            par = objs.get(o.get("parent")) or {}
            if par.get("p_template") in ("UIPanelButtonTemplate",): continue
            if par.get("p_template") == "SearchBoxTemplate": x += 17
            size, color = FONT.get(o.get("p_font"), (12, "#ffffff"))
            if o.get("c_SetTextColor"): color = rgba(o["c_SetTextColor"])
            z = d * 10 + 5
            pt = o.get("point") or "TOPLEFT"
            just = (o.get("c_SetJustifyH") or [None])[0]
            wrap = not (o.get("c_SetWordWrap") and o["c_SetWordWrap"][0] is False)
            st = f"z-index:{z};font-size:{size}px;color:{color};opacity:{a};"
            if o.get("auto"):
                st += "white-space:nowrap;"
                if "LEFT" in pt: st += f"left:{x:.1f}px;"
                elif "RIGHT" in pt: st += f"right:{FW - r[2]:.1f}px;"
                else: st += f"left:{(x + r[2]) / 2:.1f}px;transform:translateX(-50%);"
            elif w > 0:
                jh = (just or "CENTER").lower()
                st += f"left:{x:.1f}px;width:{w:.1f}px;text-align:{jh};"
                st += "white-space:normal;line-height:1.18;" if wrap else "white-space:nowrap;overflow:hidden;text-overflow:ellipsis;"
            else:
                st += "white-space:nowrap;"
                if "LEFT" in pt: st += f"left:{x:.1f}px;"
                elif "RIGHT" in pt: st += f"right:{FW - x:.1f}px;"
                else: st += f"left:{x:.1f}px;transform:translateX(-50%);"
            if pt.startswith("TOP"): st += f"top:{y - 1:.1f}px;"
            elif pt.startswith("BOTTOM"): st += f"bottom:{FH - r[3] - 1:.1f}px;"
            else: st += f"top:{(y + r[3]) / 2:.1f}px;margin-top:-{size * 0.62:.1f}px;"
            parts.append(f'<div class="o t" style="{st}">{markup(text)}</div>')
        else:
            z = d * 10 + 1
            st = f"left:{x:.1f}px;top:{y:.1f}px;width:{w:.1f}px;height:{h:.1f}px;z-index:{z};opacity:{a};"
            if tpl in ("UIPanelButtonTemplate", "SharedButtonSmallTemplate"):
                label = o.get("text") or ""
                pushed = (o.get("c_SetButtonState") or [""])[0] == "PUSHED"
                cls = "btn" + (" dis" if o.get("disabled") else " down" if pushed else "")
                parts.append(f'<div class="o {cls}" style="{st}"><span>{markup(label)}</span></div>')
            elif tpl == "UIPanelCloseButton":
                parts.append(f'<div class="o close" style="{st}">&#10005;</div>')
            elif tpl == "SearchBoxTemplate":
                parts.append(f'<div class="o input search" style="{st}"><img src="{ART}/ui-searchbox-icon.png"></div>')
            elif tpl == "InputBoxTemplate":
                val = o.get("text") or ""
                parts.append(f'<div class="o input" style="{st}"><span>{html.escape(val)}</span></div>')
            elif tpl == "ListHeaderVisualTemplate":
                label = (o.get("c_SetHeaderText") or [""])[0]
                parts.append(f'<div class="o head" style="{st}"><span>{html.escape(label)}</span><i></i></div>')
            elif tpl == "WowStyle1DropdownTemplate":
                label = (o.get("c_OverrideText") or o.get("c_SetText") or [o.get("text") or ""])[0] or ""
                parts.append(f'<div class="o drop" style="{st}"><span>{html.escape(str(label))}</span><i></i></div>')
            elif tpl == "NineSlicePanelTemplate":
                parts.append(f'<div class="o nine" style="{st}"></div>')
            elif o.get("kind") == "EditBox" and isinstance(o.get("text"), str) and o.get("text"):
                parts.append(f'<div class="o t" style="{st}padding:7px 8px;font-size:12px;color:#fff;line-height:1.2;white-space:normal;z-index:{z + 6}">{html.escape(o["text"])}</div>')
            elif tpl and tpl not in ("PortraitFrameTemplate", "BackdropTemplate"):
                parts.append(f'<div class="o" style="{st}outline:1px dashed #f0f" title="{tpl}"></div>')
    # The name tabs, laid along their strip as the game lays them
    x = 62
    tabhtml = []
    for o in tabs:
        _, name = o["c_Init"]
        on = o.get("c_SetTabSelected", [False])[0]
        if name == "Settings":
            tabhtml.append(f'<div class="tab{" on" if on else ""}" style="right:12px">{name}</div>')
        else:
            wid = max(86, len(name) * 7.4 + 34)
            tabhtml.append(f'<div class="tab{" on" if on else ""}" style="left:{x}px;width:{wid:.0f}px">{name}</div>')
            x += wid + 6
    title = (objs[root].get("c_SetTitle") or ["Leather Gear Solid"])[0]
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>
@font-face{{font-family:G;src:url({ART}/belleza-latin-ext-400-normal.woff2) format("woff2");unicode-range:U+0100-02AF,U+1E00-1EFF}}
@font-face{{font-family:G;src:url({ART}/belleza-latin-400-normal.woff2) format("woff2")}}
*{{box-sizing:border-box}}
body{{font-variant-numeric:lining-nums;margin:0;width:{W}px;height:{H}px;overflow:hidden;font-family:G;background:radial-gradient(ellipse at 50% 45%,#2a2015 0%,#17110b 55%,#0b0806 100%);position:relative}}
.win{{position:absolute;left:{OX}px;top:{OY}px;width:{FW}px;height:{FH}px;background:linear-gradient(#1b1611,#14100c);border:2px solid #8a6d3b;border-radius:4px;box-shadow:0 0 0 1px #000,0 8px 30px rgba(0,0,0,.6),inset 0 0 0 1px #2b2217}}
.bar{{position:absolute;left:0;right:0;top:0;height:22px;background:linear-gradient(#4a3620,#2b1e10);border-bottom:1px solid #8a6d3b;color:#ffd100;font-size:13px;text-align:center;line-height:21px;border-radius:2px 2px 0 0;text-shadow:1px 1px 0 #000}}
.port{{position:absolute;left:-9px;top:-11px;width:66px;height:66px;border-radius:50%;background:url({ART}/portrait.png) center/100% no-repeat #2b1e10;border:3px solid #9a7a44;box-shadow:0 0 0 1px #000,inset 0 0 6px #000;z-index:900}}
.x{{position:absolute;right:-3px;top:-5px;width:26px;height:26px;background:linear-gradient(#b01818,#6a0a0a);border:2px solid #c9a24d;border-radius:4px;color:#ffd100;font:bold 15px/22px Arial;text-align:center;box-shadow:0 0 0 1px #000;z-index:900}}
.tab{{position:absolute;top:43px;height:28px;min-width:86px;padding:0 18px;background:linear-gradient(#2a2118,#1a140e);border:1px solid #6b5533;border-bottom:none;border-radius:6px 6px 0 0;color:#ffd100;font-size:11.5px;line-height:30px;text-align:center;text-shadow:1px 1px 0 #000}}
.tab.on{{top:38px;height:33px;line-height:29px;background:linear-gradient(#5a4526,#2f2415);border-color:#c9a24d;color:#fff}}
.o{{position:absolute}}
.t{{text-shadow:1px 1px 0 rgba(0,0,0,.9);letter-spacing:.1px}}
.btn{{background:url({ART}/ui-panel-button-up.png) no-repeat;background-size:164% 152%;background-position:0 0;border-radius:4px;display:flex;align-items:center;justify-content:center;color:#ffd100;font-size:11.5px;text-shadow:1px 1px 0 #000;
 background:linear-gradient(#9c1414,#6e0c0c 55%,#560808);border:1px solid #c9a24d;box-shadow:inset 0 1px 0 rgba(255,200,150,.25),0 0 0 1px #000}}
.btn.down{{background:linear-gradient(#470606,#5e0a0a);color:#fff;box-shadow:inset 0 2px 3px rgba(0,0,0,.7),0 0 0 1px #000}}
.btn.down span{{transform:translate(1px,1px)}}
.btn.dis{{background:linear-gradient(#3a3532,#2a2623);border-color:#6a6257;color:#8a8378}}
.btn span{{white-space:nowrap}}
.input{{background:#0a0806;border:1px solid #6f6453;border-radius:6px;color:#fff;font-size:12px;display:flex;align-items:center;padding:0 8px;box-shadow:inset 0 0 0 1px #000}}
.search img{{width:13px;height:13px;margin-left:-3px;opacity:.9}}
.head{{background:linear-gradient(#4a3a1c,#2c2110);border:1px solid #a8843f;color:#ffd100;font-size:15px;display:flex;align-items:center;justify-content:space-between;padding:0 8px;text-shadow:1px 1px 0 #000}}
.head i{{width:11px;height:3px;background:#ffd100;box-shadow:0 0 0 1px #000}}
.drop{{background:#0a0806;border:1px solid #6f6453;border-radius:6px;color:#fff;font-size:12px;display:flex;align-items:center;justify-content:space-between;padding:0 3px 0 9px;box-shadow:inset 0 0 0 1px #000}}
.drop span{{white-space:nowrap;overflow:hidden}}
.drop i{{width:17px;height:17px;flex:none;border-radius:4px;background:linear-gradient(#5a4526,#2f2415);border:1px solid #c9a24d;position:relative}}
.drop i:after{{content:"";position:absolute;left:4px;top:6px;border:4px solid transparent;border-top:5px solid #ffd100}}
.nine{{border:1px solid #5b4a30;box-shadow:inset 0 0 0 1px #000}}
.cap{{position:absolute;right:{W - OX - FW}px;bottom:14px;color:#6f6453;font-size:10.5px}}
</style></head><body><div class="win"><div class="bar">{html.escape(title)}</div><div class="port"></div><div class="x">&#10005;</div>{"".join(tabhtml)}{"".join(parts)}</div><div class="cap">{html.escape(caption)}</div></body></html>"""

if __name__ == "__main__":
    src, out = sys.argv[1], sys.argv[2]
    caption = sys.argv[3] if len(sys.argv) > 3 else "Preview drawn from the addon's own pages, with an invented guild"
    page = render(json.load(open(src)), caption)
    h = out[:-4] + ".html"
    open(h, "w").write(page)
    subprocess.run(["google-chrome", "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2",
                    f"--window-size={W},{H}", f"--screenshot={out}", "file://" + os.path.abspath(h)], check=True, capture_output=True)
