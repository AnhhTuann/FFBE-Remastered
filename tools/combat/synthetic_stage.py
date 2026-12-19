"""Create a disposable stage beside an isolated copy of game/. Never use live roots."""
import json
import math
import re
import struct
import sys
import wave
from pathlib import Path

from PIL import Image, ImageDraw


def build(root):
    root = root.resolve()
    if (root / ".git").exists() or (root / "cache_config.json").exists():
        raise ValueError("Use a fresh temporary project copy")
    cache = root / "cache"
    cache.mkdir()
    (cache / "synthetic.flag").touch()
    bg = cache / "archives/daddyraegen/f82d603/battle_bg"
    bg.mkdir(parents=True)
    sky = Image.new("RGB", (1280, 720))
    brush = ImageDraw.Draw(sky)
    for y in range(720):
        brush.line((0, y, 1280, y), (28 + y // 16, 15 + y // 28, 25 + y // 24))
    for y in range(145, 720, 54):
        brush.line((0, y, 1280, y), (85, 48, 57))
    sky.save(bg / "battle_bg_0003_01.jpg")
    for key, color in [("unitform__900001", "#63ccd4"), ("enemy__900101", "#ee8658")]:
        folder = cache / "viewer/baked" / key / "main"
        folder.mkdir(parents=True)
        sheet = Image.new("RGBA", (96, 52))
        draw = ImageDraw.Draw(sheet)
        frames = []
        for x in (0, 48):
            y = 2 if x else 0
            draw.ellipse((x + 4, 45, x + 44, 51), (0, 0, 0, 100))
            draw.polygon([(x+7, 38), (x+13, 14+y), (x+38, 14+y),
                          (x+43, 43), (x+28, 49)], fill=color, outline="white")
            draw.rounded_rectangle((x+5, 5+y, x+37, 30+y), 8, color, "white")
            draw.rounded_rectangle((x+3, 12+y, x+26, 24+y), 4, "#251632")
            draw.rectangle((x+7, 15+y, x+10, 20+y), "white")
            draw.polygon([(x+29, 9+y), (x+42, y), (x+37, 15+y)], color)
            frames.append(dict(x=x, y=0, w=48, h=52, pivot_x=24-x, pivot_y=52, delay=16))
        sheet.save(folder / "idle.png")
        meta = dict(frames=frames, union_bounds=dict(w=48, h=52), page_files=["idle.png"])
        (folder / "idle.json").write_text(json.dumps(meta))
        invalid = dict(meta, frames=[dict(frames[0], x=95)])
        (folder / "outside.json").write_text(json.dumps(invalid))
        if key.startswith("enemy"):
            (folder / "dying.json").write_text(json.dumps(meta))
    audio = cache / "audio"
    audio.mkdir()
    director = root / "game/v2/battle/presentation/battle_audio_director.gd"
    names = sorted(set(re.findall(r'"(se_\w+)"', director.read_text())))
    names += ["se_limitburst_gaburasu", "bgm_rsaga_Battle1"]
    assets = []
    for i, name in enumerate(names):
        filename = f"tone{i}.wav"
        with wave.open(str(audio / filename), "wb") as out:
            out.setparams((1, 2, 24000, 0, "NONE", ""))
            freq = 180 + 35 * (i % 16)
            out.writeframes(b"".join(struct.pack("<h", int(10000 * (1-n/6000)**2 *
                math.sin(math.tau * freq * n / 24000))) for n in range(6000)))
        assets.append(dict(asset_id=str(i), cue_name=name,
                           category="bgm" if name.startswith("bgm") else "sfx",
                           playback=dict(status="decoded", files=dict(full=filename))))
    (audio / "audio_catalog.json").write_text(json.dumps(dict(
        assets=assets, cues=[dict(name=name) for name in names])))
    with (root / "cache_config.json").open("x") as out:
        json.dump(dict(data_root=str(cache), cache_root=str(cache)), out)


if __name__ == "__main__":
    build(Path(sys.argv[1]))
