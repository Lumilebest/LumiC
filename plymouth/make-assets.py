#!/usr/bin/env python3
"""Dessine les images du thème « lumikill » (python-pillow, police DejaVu).
Le texte est rendu tout petit sans lissage, puis agrandi : d'où les gros pixels.
Modifier les textes ici, puis : ./make-assets.py && ./install.sh"""
import os
from PIL import Image, ImageDraw, ImageFont

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lumikill")
FONTS = "/usr/share/fonts/TTF/"   # paquet ttf-dejavu
MONO, BOLD = FONTS + "DejaVuSansMono-Bold.ttf", FONTS + "DejaVuSans-Bold.ttf"
WHITE, RED, DARK, GREY = (240, 236, 232), (230, 20, 28), (92, 6, 12), (128, 120, 118)

TITLE = "ULTRADESK"
LINES = [("MACHINE ID:         ", "DESKTOP"),
         ("LOCATION:           ", "APPROACHING HYPRLAND"),
         ("CURRENT OBJECTIVE:  ", "FIND A WINDOW")]
CREED = "MANKIND IS DEAD.  BLOOD IS FUEL.  HELL IS FULL."

# Tests de calibration, en premier : (libellé, résultat, rouge ?). 12 lignes,
# comme CAL_ROWS dans lumikill.script ; None = ligne vide.
TESTS = [("BOOT UP SEQUENCE READY", "", False),
         None,
         ("FIRMWARE", "ROLLING RELEASE", False),
         ("CALIBRATION", "EXPIRED", True),
         None,
         ("KEYBOARD", "OK", False),
         ("DISPLAY", "OK", False),
         ("AUDIO", "OK", False),
         ("COMMANDS", "OK", False),
         ("WINDOWS", "NOT REQUIRED", True),
         None,
         ("ALL SYSTEMS OPERATIONAL", "", False)]
if len(TESTS) != 12:
    raise SystemExit("TESTS doit garder 12 lignes (ou changer aussi CAL_ROWS dans lumikill.script).")

# Rafale, juste après. « $ » : commande, « ! » : alerte, sinon une ligne d'état.
LOG = """\
$ ./wake --machine desktop --force
POWER CORE ............................ 100%
OPTIC SENSORS ......................... ONLINE
MEMORY BANKS .......................... PURGED
MERCY MODULE .......................... NOT FOUND
$ modprobe violence
violence: module loaded, no license required
violence: 9 layers detected
$ mount -t blood /dev/veins /mnt/fuel
/mnt/fuel: mounted (rw, warm, pressurized)
fuel level: 3%
! WARNING: FUEL LOW
$ fuel --search --radius infinite
scanning layer 1 ...................... LIMBO
scanning layer 2 ...................... LUST
scanning layer 3 ...................... GLUTTONY
scanning layer 4 ...................... GREED
scanning layer 5 ...................... WRATH
scanning layer 6 ...................... HERESY
scanning layer 7 ...................... VIOLENCE
scanning layer 8 ...................... FRAUD
scanning layer 9 ...................... TREACHERY
fuel found: everywhere
$ chmod +x /dev/hands
left arm .............................. READY
right arm ............................. READY
coins ................................. 4/4
$ kill -9 $(pidof mankind)
kill: no such process
! MANKIND: ALREADY DEAD
$ systemctl stop god.service
god.service: unit not found
$ rm -rf /var/lib/fear
removed 6666 files
$ ping heaven
100% packet loss
! NO RESPONSE FROM HEAVEN
$ ping hell
64 bytes from hell: time=0.666 ms
64 bytes from hell: time=0.666 ms
$ insmod dash.ko slide.ko slam.ko parry.ko
dash .................................. OK
slide ................................. OK
slam .................................. OK
parry ................................. +STYLE
$ style --rank
D > C > B > A > S > SS > SSS > ULTRA
$ gravity --set optional
gravity: optional
$ startx --display hell:0
hyprland: compositor descending
! HEAT RISING
! HEAT RISING
! HEAT CRITICAL
$ exec ultradesk""".splitlines()


def mask(text, path, size):
    font = ImageFont.truetype(path, size)
    box = font.getbbox(text)
    asc, desc = font.getmetrics()
    m = Image.new("1", (box[2] + 1, asc + desc))
    d = ImageDraw.Draw(m)
    d.fontmode = "1"
    d.text((0, 0), text, 1, font=font)
    return m.convert("L").point(lambda v: 255 if v else 0)


def paint(m, color):
    im = Image.new("RGBA", m.size, color + (0,))
    im.putalpha(m)
    return im


def save(im, name, zoom):
    im.resize((im.width * zoom, im.height * zoom), Image.NEAREST).save(
        os.path.join(OUT, name + ".png"), optimize=True)


def text(name, parts, zoom=2, size=12):
    ims = [paint(mask(t, MONO, size), c) for t, c in parts]
    out = Image.new("RGBA", (sum(i.width for i in ims), ims[0].height))
    x = 0
    for i in ims:
        out.alpha_composite(i, (x, 0))
        x += i.width
    save(out, name, zoom)


def title(name, text, shifts, zoom=8):
    """shifts : {ligne de pixels: décalage}, pour les images « glitch »."""
    m = mask(text, BOLD, 26)
    m = m.crop(m.getbbox())
    w, h = m.size
    out = Image.new("RGBA", (w + 16, h + 3))
    for dx, dy, c in ((3, 2, DARK), (2, 1, RED), (0, 0, WHITE)):
        layer = Image.new("RGBA", out.size)
        layer.alpha_composite(paint(m, c), (6 + dx, dy))
        out.alpha_composite(layer)
    if shifts:
        src, out = out, Image.new("RGBA", out.size)
        for y in range(src.height):
            row = src.crop((0, y, src.width, y + 1))
            out.paste(row, (shifts.get(y, 0), y))
    save(out, name, zoom)


def log():
    """Toute la rafale dans une seule image, une ligne tous les 13 pixels."""
    rows = [mask(l.lstrip("! ") if l.startswith("!") else l or " ", MONO, 10) for l in LOG]
    out = Image.new("RGBA", (max(r.width for r in rows), 13 * len(rows)))
    for i, (l, r) in enumerate(zip(LOG, rows)):
        out.alpha_composite(paint(r, WHITE if l.startswith("$") else RED if l.startswith("!") else GREY), (0, 13 * i))
    save(out, "log", 2)


for path in (MONO, BOLD):
    if not os.path.isfile(path):
        raise SystemExit("Police introuvable : %s (paquet ttf-dejavu)" % path)
os.makedirs(OUT, exist_ok=True)
log()
for i, row in enumerate(TESTS):
    label, value, red = row or (" ", "", False)
    text("test%d" % i, [(label, WHITE)])
    text("result%d" % i, [(value or " ", RED if red else WHITE)])
title("title0", TITLE, {}, 5)
title("title1", TITLE, {3: 4, 4: 4, 5: 4, 12: -3, 13: -3}, 5)
title("title2", TITLE, {8: -5, 9: -5, 15: 3, 16: 3, 17: 3, 1: 2}, 5)
title("off0", "OFFLINE", {})
title("off1", "OFFLINE", {5: 4, 6: 4, 13: -4, 14: -4})
title("reboot0", "RESPAWN", {})
title("reboot1", "RESPAWN", {5: 4, 6: 4, 13: -4, 14: -4})
for i, (k, v) in enumerate(LINES):
    text("line%d" % i, [(k, GREY), (v, WHITE)])
text("creed", [(CREED, RED)])
text("loading", [("LOADING", WHITE)])
text("password", [("PASSWORD REQUIRED", RED)])
for name, color in (("seg_on", RED), ("seg_off", (40, 8, 10)), ("bullet", WHITE)):
    Image.new("RGBA", (18, 22), color + (255,)).save(os.path.join(OUT, name + ".png"))
Image.new("RGBA", (12, 22), WHITE + (255,)).save(os.path.join(OUT, "cursor.png"))
# lignes de balayage d'un vieil écran, répétées sur toute la surface
Image.new("RGBA", (64, 64), RED + (255,)).save(os.path.join(OUT, "flash.png"))
s = Image.new("RGBA", (64, 4))
for x in range(64):
    s.putpixel((x, 0), (0, 0, 0, 110))
    s.putpixel((x, 1), (0, 0, 0, 40))
s.save(os.path.join(OUT, "scan.png"))
