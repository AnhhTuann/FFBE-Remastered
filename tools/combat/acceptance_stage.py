"""Launch the committed Battle Screen in a fresh synthetic-only project."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageOps
from synthetic_stage import build

ROOT = Path(__file__).resolve().parents[2]
MODES = ["standard", "six", "scale", "triple", "bosses", "render", "audio", "defeat", "matrix", "layers",
         "formation", "skills", "cycle", "hud", "extreme", "lifecycle"] + [f"ai{i:02}" for i in range(1, 13)]


MODES += [f"time{i:02}" for i in range(1, 10)]
MODES += ["lbstress", "lbinspect", "lbcontrols"] + [f"lb{i:02}" for i in range(1, 9)]
MODES += [f"fx{i:02}" for i in range(1, 9)]


def prepare(stage):
    build(stage)
    fixture = stage / "game/v2/tests/fixtures/combat_engine"
    target = stage / "engine"
    shutil.copytree(fixture, target)
    index = json.loads((target / "battle_index.json").read_text())

    def append(entity, number, label, effect=None):
        path = target / (entity + ".jsonl")
        row = json.loads(path.read_text().splitlines()[0])
        key = row["id"].split(":")[0] + ":GL:" + str(number) + "@base"
        row["id"] = key
        row["source_ids"]["native_id"] = str(number)
        row["native_fields"]["name"] = label
        if effect:
            opcode, semantic, params = effect
            row["native_fields"].update(attack_type="None", effects_raw=[
                [*map(int, opcode.split(",")), params]])
            row["decoder"]["effects"]["effects"][0].update(
                opcode_key=opcode, semantics=[semantic], params=params, status="SYNTHETIC")
            row["combat"]["damage"] = dict(attack_type="None", family="none")
        elif entity == "CombatAbility" and number == 900008:
            row["combat"]["hit_sequence"] = dict(
                hit_count=5, attack_damage_raw=[[10, 15, 20, 25, 30]],
                attack_frames_raw=[], confidence="SYNTHETIC")
        elif entity == "CombatAbility":
            row["native_fields"]["attack_type"] = "Magic"
            row["native_fields"]["effects_raw"] = [[1, 1, 15, [0, 200]]]
            row["decoder"]["effects"]["effects"][0].update(
                opcode_key="1,1,15", semantics=["skill int%"], status="SYNTHETIC")
            row["combat"]["damage"] = dict(attack_type="Magic", family="magic")
        else:
            row["combat"].update(name=label, monster=label)
        with path.open("ab") as out:
            out.write(b"\n")
            index["records"][key] = dict(f=path.name, o=out.tell(), e=entity)
            out.write(json.dumps(row).encode() + b"\n")

    for number, name in enumerate(["Frost Lance", "Storm Fork", "Riptide", "Gale", "Rupture", "Daybreak", "Eclipse", "Hammerfall", "Ember Bolt"], 900010):
        append("CombatAbility", number, name)
    append("CombatAbility", 900004, "Pulse")
    append("CombatAbility", 900005, "Shelter", ("1,2,3", "def buff%", [0, 35, 3]))
    append("CombatAbility", 900006, "Stillness", ("1,1,88", "stop chance%", [0, 100]))
    append("CombatAbility", 900007, "Cleanse", ("1,2,5", "cure ailments", [0, 100]))
    append("CombatAbility", 900008, "Fivefold")
    append("CombatAbility", 900009, "Ward", ("1,2,127", "barrier hp", [0, 70, 3]))
    # Independent limit skills reuse verified synthetic operation shapes.
    path = target / "CombatAbility.jsonl"
    originals = {int(r["source_ids"]["native_id"]): r for r in
                 map(json.loads, filter(str.strip, path.read_text().splitlines()))}
    catalog = [(1, "Crescent Breaker"), (8, "Starfall Barrage"), (18, "Ember Dominion"),
               (10, "Frost Nova"), (11, "Storm Lance"), (2, "Radiant Renewal"),
               (9, "Aegis Ascension"), (16, "Last Horizon"), (5, "Iron Chorus"),
               (7, "Pure Dawn")]
    with path.open("ab") as out:
        for number, (base, label) in enumerate(catalog, 910001):
            row = originals[900000 + base]
            key = f"ability:GL:{number}@base"
            row["id"] = key
            row["source_ids"]["native_id"] = str(number)
            row["native_fields"].update(name=label, cost={"MP": 0})
            index["records"][key] = dict(f=path.name, o=out.tell(), e="CombatAbility")
            out.write(json.dumps(row).encode() + b"\n")
    (stage / "cache/viewer/manifest.json").write_text(json.dumps(dict(
        rights=dict(mode="local_research_only", runtime_usage="BLOCKED"), subjects=[])))
    baked = stage / "cache/viewer/baked"
    src = Image.open(baked / "enemy__900101/main/idle.png")
    for number, label, ratio in [(101001000, "Scout", 0.5), (920002, "Guard", 1),
                                 (920003, "Giant", 2), (920004, "Titan", 5),
                                 (920005, "Colossus", 10), (920006, "Wide", 2),
                                 (920007, "Hover", 1)]:
        append("CombatEnemy", number, label)
        folder = baked / f"enemy__{1010010 if number == 101001000 else number}/main"
        folder.mkdir(parents=True)
        w, h = int(48 * ratio), int(52 * ratio)
        if number == 920006:
            w *= 3
        if number == 920007:
            h *= 3  # transparent margins should not affect visual ranking
        sheet = Image.new("RGBA", (2*w, h))
        for i in range(2):
            cell = src.crop((48*i, 0, 48*i+48, 52))
            if number in (920002, 920004):
                cell = ImageOps.mirror(cell)
            if number == 920007:
                sheet.paste(cell, (i*w, 52 - 6*i))
            else:
                sheet.paste(cell.resize((w, h), Image.Resampling.NEAREST), (i*w, 0))
        sheet.save(folder / "idle.png")
        pivot = w//2 + {920006: 18, 920007: -6}.get(number, 0)
        frames = [dict(x=i*w, y=0, w=w, h=h, pivot_x=pivot-i*w, pivot_y=h, delay=20)
                  for i in range(2)]
        for name in ["idle", "dying"]:
            (folder / (name+".json")).write_text(json.dumps(dict(
                frames=frames, union_bounds=dict(w=w, h=h), page_files=["idle.png"])))
    (target / "battle_index.json").write_text(json.dumps(index))
    for i in range(6):
        canvas = Image.new("RGBA", (48+24*i, 52))
        canvas.paste(src.crop((0, 0, 48, 52)), (12*i, 0))
        canvas.save(stage / f"cache/pose{i}.png")


def special_poses(stage):
    """Original 48x52 pose strips. Keep the idle canvas and foot pivot."""
    actor = stage / "cache/viewer/baked/unitform__900001/main"
    with Image.open(actor / "idle.png") as atlas:
        idle = atlas.crop((0, 0, 48, 52))
    for clip in ("limit_atk", "magic_atk"):
        strip = Image.new("RGBA", (48 * 8, 52))
        frames = []
        for i, (lean, arm) in enumerate([(1, 20), (2, 14), (1, 10), (-1, 12),
                                         (-2, 19), (-2, 24), (-1, 27), (0, 29)]):
            cell = idle.copy()
            cell.paste((0, 0, 0, 0), (0, 0, 48, 29))
            cell.alpha_composite(idle.crop((0, 0, 48, 31)), (lean, 0))
            draw = ImageDraw.Draw(cell)
            hand = 15 + lean - min(i, 5)
            draw.line((22, 32, hand, arm), "#251632", 7)
            draw.line((22, 32, hand, arm), "#63ccd4", 4)
            if clip == "limit_atk":
                tip = [(37, 6), (27, 1), (17, 0), (6, 0),
                       (0, 9), (0, 23), (1, 36), (5, 40)][i]
                draw.line((hand, arm, *tip), "#fd9354", 5)
                draw.line((hand, arm, *tip), "#fff5cb", 2)
            else:
                r = [2, 4, 6, 8, 6, 4, 3, 1][i]
                x, y = hand, arm - 2
                draw.ellipse((x-r, y-r, x+r, y+r), "#7658ba", "#ffdfa6", 2)
                draw.line((x-r, y, x+r, y), "white")
                draw.line((x, y-r, x, y+r), "white")
            draw.rectangle((hand-2, arm-2, hand+2, arm+2), "#ffdfa6", "white")
            strip.paste(cell, (i * 48, 0))
            frames.append(dict(x=i*48, y=0, w=48, h=52, pivot_x=24-i*48, pivot_y=52, delay=4))
        strip.save(actor / f"{clip}.png")
        (actor / f"{clip}.json").write_text(json.dumps(dict(
            frames=frames, union_bounds=dict(w=48, h=52), page_files=[f"{clip}.png"])))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=MODES)
    parser.add_argument("--movie", type=Path)
    parser.add_argument("--fps", type=int, choices=[15, 30, 60], default=30)
    parser.add_argument("--evidence", type=Path, help="new directory for QA screenshots")
    parser.add_argument("--timeline", action="store_true", help="Open the scheduled QA inspector")
    parser.add_argument("--manual", action="store_true")
    parser.add_argument("--benchmark", action="store_true", help="Skip impact readbacks and lengthen lb06")
    parser.add_argument("--width", type=int, choices=[1280, 1600, 1920], default=1920)
    args = parser.parse_args()
    if args.manual and args.mode in ("lbinspect", "lbstress"):
        parser.error("Use lb01 through lb08 for manual play")
    if args.mode == "render" and args.width != 1920:
        parser.error("The pixel probes use a 1920-wide reference")
    with tempfile.TemporaryDirectory(prefix="battle-qa-") as tmp:
        stage = Path(tmp)
        with subprocess.Popen(["git", "archive", "HEAD", "game",
                               "tools/combat/effect_registry.json"],
                              cwd=ROOT, stdout=subprocess.PIPE) as archive:
            subprocess.run(["tar", "xf", "-", "-C", tmp], stdin=archive.stdout, check=True)
            if archive.wait():
                raise SystemExit("Could not export the committed project")
        prepare(stage)
        if args.mode.startswith("lb"):
            special_poses(stage)
        env = dict(os.environ, FFBE_CACHE_ROOT=str(stage / "cache"),
                   XDG_DATA_HOME=tmp+"/data", XDG_CACHE_HOME=tmp+"/tmp",
                   XDG_CONFIG_HOME=tmp+"/config")
        base = ["godot", "--path", str(stage / "game")]
        subprocess.run(base + ["--headless", "--import"], env=env, check=True)
        cmd = base + ["--rendering-method", "gl_compatibility", "--resolution",
                      f"{args.width}x{args.width*9//16}"]
        if args.movie:
            if args.movie.exists():
                raise FileExistsError(args.movie)
            cmd += ["--fixed-fps", str(args.fps), "--write-movie", str(args.movie.resolve())]
        cmd += ["-s", "res://dev/battle_qa/acceptance.gd", "--", args.mode,
                str(args.width)]
        if args.movie:
            cmd.append(f"movie_fps={args.fps}")
        if args.benchmark:
            cmd.append("benchmark")
        if args.timeline:
            cmd.append("timeline")
        if args.manual:
            cmd.append("manual")
        result = subprocess.run(cmd, env=env, check=False)
        if args.evidence:
            args.evidence.mkdir(parents=True, exist_ok=False)
            for pattern in ("matrix-*.png", "viewer-*.png", "blend-*.png", "overlay-*.png", "panel-*.png", "owner-*.png"):
                for image in (stage / "cache").glob(pattern):
                    shutil.copy2(image, args.evidence / image.name)
        result.check_returncode()
        if not (stage / "cache" / ("complete-" + args.mode)).exists() and not args.manual:
            raise SystemExit("Session ended before the final QA record")


if __name__ == "__main__":
    main()
