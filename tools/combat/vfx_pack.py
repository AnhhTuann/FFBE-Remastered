"""Bake the original Spark atlas and canonical runtime subset. No input images."""
import base64
import hashlib
import io
import json
from math import cos, sin, tau
from pathlib import Path

from PIL import Image, ImageDraw

from tools.combat.presentation import CATALOG, Registry, require

OUT = Path("game/v2/battle/vfx")
NAMES = "impact slash heavy flurry fire ice lightning water wind earth light dark healing barrier absorb buff debuff cleanse poison stop projectile field".split()
COLORS = "ffaa43 79eaff ff7134 ff5081 ff4917 55caff b59cff 268aff 49eabc c88549 ffd455 a448ff 35ffa9 4fcaff ffa858 ffe54a e44f71 aafffc d676ff ffaf52 48dcff ffc86a".split()


def frame(name, k):
    image = Image.new("RGBA", (96, 96))
    d = ImageDraw.Draw(image)
    t = k / 11
    p = min(1, (k + 1) / 5)
    c = bytes.fromhex(COLORS[NAMES.index(name)])
    hot = (255, 250, 219)
    color = tuple(c)
    for r in range(int(31*p), 0, -2):
        d.ellipse((48-r, 48-r, 48+r, 48+r), (*c, int(105*(1-r/32))))

    def ray(x, y, angle, length, w, ink):
        a, b = cos(angle), sin(angle)
        d.polygon([(x, y), (x+a*length*.3-b*w, y+b*length*.3+a*w),
                   (x+a*length, y+b*length), (x+a*length*.3+b*w, y+b*length*.3-a*w)], ink)

    def ring(x, y, r, h, ink, w=2):
        d.ellipse((x-r, y-h, x+r, y+h), outline=ink, width=w)

    if name in ("impact", "heavy", "flurry", "light", "dark", "absorb"):
        if name == "heavy":
            ring(48, 62, 45*p, 13*p, hot, 3)
        if name == "absorb":
            for i in range(3):
                ring(48, 48, 10+i*9+t*12, 10+i*9+t*12, color)
        for i in range(12):
            a = i*tau/12 + (k*.16 if name == "dark" else .22)
            r = (1-t)*32 if name == "dark" else t*19
            x, y = 48+cos(a)*r, 48+sin(a)*r
            if name == "flurry":
                x, y = 35+25*(k//3 % 2), 29+12*(k//3)
            length = (42 if name == "light" and i % 3 == 0 else 30-i%3*7)*p*(1-.6*t)
            ray(x, y, a, length, 5 if name == "heavy" else 3, color)
            ray(x, y, a, length*.73, 1.5, hot)
        if name == "dark":
            d.ellipse((37, 37, 59, 59), (42, 9, 65))
    elif name in ("slash", "wind"):
        for j in range(3):
            y = 10+j*16 if name == "wind" else 7+j*3
            a = 65 + int(t*330) + j*110 if name == "wind" else 112+int(145*p)-j*12
            box = (6, y, 91, y+(25 if name == "wind" else 73))
            d.arc(box, a-95, a, color, 3)
            d.arc(box, a-50, a, hot, 2)
        if name == "slash":
            ray(12+70*p, 79-67*p, 2.4, 53, 3, hot)
    elif name in ("fire", "ice", "earth", "water"):
        for i in range(7):
            x = 15+i*11
            h = (66-abs(i-3)*10)*p
            y = 76
            if name == "fire":
                h *= .82+.18*sin(k*2+i)
                d.polygon([(x-10,y),(x-9,y-h*.56),(x,y-h*.4),(x+5*sin(i+k),y-h),
                           (x+11,y-h*.4),(x+8,y)],color)
                ray(x,y,-1.57,h*.76,7,(255,185,34))
                ray(x,y,-1.57,h*.45,4,hot)
            elif name == "ice":
                y -= max(0,k-6)*4
                ray(x,y,-1.57+(i-3)*.08,h if k<7 else h*.36,9,color)
                ray(x,y,-1.58,h*.8 if k<7 else 12,3,hot)
            elif name == "earth":
                y -= h*.52
                d.polygon([(x-6,78),(x-5,y),(x+3,y-6),(x+7,78)],color)
                d.line((x-5,y,x+3,y-6),hot,3)
            else:
                ray(48,72,-1.57+(i-3)*.38,h*p,6,color)
                ring(48,72,42*p,10*p,hot)
    elif name == "lightning":
        for j in (-1, 1, 0):
            path = [(48,55)]
            for i in range(1,8):
                path.append((48+j*i*5+9*sin(7*i+k*2+j),55-i*7))
            d.line(path,color,6 if not j else 3)
            d.line(path,hot,2)
    elif name in ("barrier","stop"):
        for i in range(6):
            a = tau*i/6
            ring(48,48,40*p,40*p,color,3)
            ray(48+36*p*cos(a),48+36*p*sin(a),a+t,9,3,hot)
        if name == "stop":
            d.line((48,21,48,48,48+23*cos(t*4),48+23*sin(t*4)),hot,4)
        else:
            d.line([(48+32*p*cos(i*tau/6+t),48+32*p*sin(i*tau/6+t)) for i in range(7)],hot,2)
    elif name in ("buff","debuff"):
        sign = 1 if name == "buff" else -1
        for i in range(3):
            y = 48+sign*(31-32*t-i*15)
            d.line((24,y,48,y-sign*14,72,y),color,7)
            d.line((24,y,48,y-sign*14,72,y),hot,2)
    elif name == "projectile":
        for i in range(5):
            ray(52,48+i-2,3.14+.13*sin(k+i),42-i*4,4,color)
        d.ellipse((39,39,57,57),hot)
        ring(48,48,12+k%4,12+k%4,color)
    elif name == "field":
        for i in range(9):
            ray(3+i*11, (13*i+k*6)%94, -1.22,22,1,color)
    else:
        ring(48,75-40*t,36*p,9*p,color)
        for i in range(8):
            x,y = 18+i*19%62, 82-(i*13+k*4)%69
            if name == "poison":
                ring(x,y,4+i%4,4+i%4,color)
                d.point((x-2,y-2),hot)
            elif name == "healing":
                d.line((x-5,y,x+5,y),hot,3)
                d.line((x,y-5,x,y+5),color,3)
            else:
                for j in range(4):
                    ray(x,y,j*tau/4,8,2,hot)
    for i in range(12):
        a = i*2.4
        r = 6+(29+i%8)*t
        x,y = 48+r*cos(a),48+r*sin(a)
        if name in ("fire","healing","poison"):
            y = 80-(i*9+k*5)%76
        ray(x,y,a,8-i%5,2,hot if i%2 else color)
    image.putalpha(image.getchannel("A").point(lambda v: int(v*min(1,(12-k)/5))))
    return image


def export():
    data = json.loads(CATALOG.read_text())
    registry = Registry(data)
    atlas = Image.new("RGBA", (1200, 100*len(NAMES)))
    effects = {}
    for item in registry.inspect():
        if item.asset_type != "atlas":
            continue
        n = item.asset_reference
        require(not item.gap() and item.effect_id == "spark_"+n and n in NAMES)
        frames = []
        for k in range(12):
            im = frame(n,k)
            if item.blend_mode == "premultiplied":
                im = Image.frombytes("RGBA", im.size, im.convert("RGBa").tobytes())
            x,y = 100*k+2,100*NAMES.index(n)+2
            atlas.paste(im,(x,y))
            frames.append([x,y,96,96,item.duration_ticks//12])
        require(sum(f[4] for f in frames) == item.duration_ticks)
        effects[item.effect_id] = dict(vars(item), frames=frames, page="spark1", scale=1.45,
            arc=0.14 if n=="projectile" else 0, encoding="premultiplied" if item.blend_mode=="premultiplied" else "straight")
    bindings = {}
    for b in data["bindings"]:
        if b["ability_id"].startswith("spark/"):
            require(all(r["effect_id"] in effects for r in b["effects"]))
            bindings[b["ability_id"]] = b["effects"]
    stream = io.BytesIO()
    atlas.save(stream,"PNG")
    return json.dumps(dict(effects=effects, bindings=bindings, page="spark1",
        png=base64.b64encode(stream.getvalue()).decode()),sort_keys=True, separators=(",",":"))


if __name__ == "__main__":
    pack = export()
    (OUT/"spark.json").write_text(pack)
    (OUT/"digest.gd").write_text('extends RefCounted\nconst SHA := "'+hashlib.sha256(pack.encode()).hexdigest()+'"\n')
