"""Offline presentation catalog and pure scheduler-event projection."""
import json
from dataclasses import dataclass
from pathlib import Path

CATALOG = Path(__file__).with_name("presentation.json")
CATEGORIES = """strike slash impact projectile fire ice lightning water wind earth light dark
non_elemental healing regeneration buff protection barrier status_removal poison sleep stop
paralysis debuff blind silence confusion disease petrify actor_local target_local ground
traveling_projectile battlefield special cinematic magic""".split()
CONFIDENCE = "VERIFIED_METADATA VERIFIED_AUTHORIZED_ASSET PARTIAL PROVISIONAL UNKNOWN MISSING".split()
TRIGGERS = """ACTION_START ON_FIRST_HIT ON_EACH_HIT ON_FINAL_HIT ON_ACTION_COMPLETE
STATUS_APPLIED STATUS_EXPIRED""".split()
ANCHORS = "CASTER TARGET GROUND PATH FIELD".split()
# Closed set of original line drawings. No file, script or URL resolution.
STROKES = {
    "impact": "32,4 38,24 60,17 44,34 56,53 34,43 17,60 21,38 3,28 25,26 32,4",
    "slash": "5,55 24,39 57,6 47,28 29,44 5,55",
    "fire": "32,58 16,51 10,32 22,40 20,23 34,4 33,22 44,33 50,20 54,43 43,56 32,58 29,44 36,34 39,49",
    "ice": "32,4 46,30 32,60 18,30 32,4 32,60 4,22 60,42 4,42 60,22",
    "lightning": "37,4 12,37 29,35 22,60 52,23 34,26 37,4",
    "healing": "25,9 39,9 39,25 55,25 55,39 39,39 39,55 25,55 25,39 9,39 9,25 25,25 25,9",
    "barrier": "32,5 55,15 51,43 32,59 13,43 9,15 32,5 32,59",
    "poison": "32,6 52,35 50,47 40,56 24,56 14,47 12,35 32,6 22,36 26,43",
    "projectile": "4,25 42,25 37,14 60,32 37,50 42,39 11,39",
    "battlefield": "3,44 12,22 21,44 32,8 43,44 52,22 61,44 3,44 32,54 61,44",
}


def require(ok):
    if not ok:
        raise ValueError("Invalid presentation metadata")


def natural(value):
    return type(value) is int and value >= 0


@dataclass(frozen=True)
class Event:
    action_id: int
    actor_uid: int
    target_uid: int
    tick: int
    trigger: str
    hit_index: int | None = None
    source_frame: int | None = None

    def __post_init__(self):
        require(all(map(natural, (self.action_id, self.actor_uid, self.target_uid, self.tick))))
        require(self.trigger in TRIGGERS)
        require(self.source_frame is None or natural(self.source_frame))
        if self.trigger.endswith("_HIT"):
            require(natural(self.hit_index))
            require(self.trigger != "ON_FIRST_HIT" or self.hit_index == 0)
        else:
            require(self.hit_index is None)


@dataclass(frozen=True)
class Effect:
    effect_id: str
    display_name: str
    category: str
    source_provider: str
    source_reference: str
    asset_type: str
    asset_reference: str
    authorization_status: str
    confidence: str
    animation_reference: str | None
    anchor_type: str
    pivot: tuple
    duration_ticks: int
    impact_ticks: tuple
    blend_mode: str
    render_layer: str
    target_mode: str
    audio_cue: str | None
    fallback_policy: str

    def __post_init__(self):
        for name, value in vars(self).items():
            if name in ("pivot", "impact_ticks", "duration_ticks"):
                continue
            if name in ("animation_reference", "audio_cue") and value is None:
                continue
            require(isinstance(value, str) and value.strip())
        require(self.category in CATEGORIES and self.confidence in CONFIDENCE)
        require(self.authorization_status in ("AUTHORIZED", "BLOCKED", "UNKNOWN"))
        require(self.anchor_type in ANCHORS and self.target_mode in ("single", "all", "self"))
        require(self.blend_mode in ("alpha", "add", "premultiplied"))
        require(self.render_layer in ("ground", "behind", "front", "field"))
        require(self.fallback_policy == "skip")
        require(natural(self.duration_ticks) and self.duration_ticks > 0)
        require(len(self.pivot) == 2 and all(type(x) in (float, int) and 0 <= x <= 1 for x in self.pivot))
        require(all(natural(x) and x < self.duration_ticks for x in self.impact_ticks))
        require(tuple(sorted(set(self.impact_ticks))) == self.impact_ticks)

    def gap(self):
        if self.authorization_status != "AUTHORIZED" or self.source_provider != "original":
            return "blocked"
        if self.asset_type == "atlas" and not self.audio_cue and not self.animation_reference:
            if self.source_reference == "spark/v1/" + self.asset_reference and self.confidence == "VERIFIED_AUTHORIZED_ASSET":
                return None
            return "unsupported dependency"
        if self.asset_type != "stroke" or self.audio_cue or self.animation_reference:
            return "unsupported dependency"
        if self.asset_reference not in STROKES:
            return "missing asset"
        return None


@dataclass(frozen=True)
class Cue:
    event: Event
    ordinal: int
    anchor: str
    effect_id: str
    stroke: str | None
    gap: str | None


class Registry:
    def __init__(self, catalog):
        self._effects = {}
        self._bindings = {}
        for row in catalog["effects"]:
            for key in ("pivot", "impact_ticks"):
                require(isinstance(row[key], list))
            item = Effect(**{**row, "pivot": tuple(row["pivot"]),
                             "impact_ticks": tuple(row["impact_ticks"])})
            require(item.effect_id not in self._effects)
            self._effects[item.effect_id] = item
        for binding in catalog["bindings"]:
            key = binding["ability_id"]
            require(isinstance(key, str) and key.strip() and key not in self._bindings)
            entries = []
            for row in binding["effects"]:
                ref, trigger, anchor = row["effect_id"], row["trigger"], row["anchor"]
                require(isinstance(ref, str) and ref.strip())
                require(trigger in TRIGGERS and anchor in ANCHORS)
                entry = (ref, trigger, anchor)
                require(entry not in entries)
                entries.append(entry)
            require(entries)
            self._bindings[key] = tuple(entries)

    @classmethod
    def load(cls, path=CATALOG):
        return cls(json.loads(Path(path).read_text(encoding="utf-8")))

    def inspect(self, query="", category=None, authorization=None):
        for item in self._effects.values():
            if category and item.category != category:
                continue
            if authorization and item.authorization_status != authorization:
                continue
            if query.casefold() in (item.effect_id + " " + item.display_name).casefold():
                yield item

    def bindings(self, ability):
        return self._bindings.get(ability, ())

    def resolve(self, ability, event):
        require(type(event) is Event)
        cues = []
        for ordinal, (ref, trigger, anchor) in enumerate(self.bindings(ability)):
            if trigger == event.trigger:
                item = self._effects.get(ref)
                gap = item.gap() if item else "missing effect"
                cues.append(Cue(event, ordinal, anchor, ref,
                                None if gap else STROKES.get(item.asset_reference), gap))
        return tuple(cues)
