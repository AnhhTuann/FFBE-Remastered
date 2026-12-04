# Asset Reference Contracts (V2.08 input — metadata only)

## Model

```
AssetReference {id, kind, region, form, container, member_path,
  resolution, provenance, status: resolved|unresolved|missing}
  └─ SpriteSheet {frame_w,h,cols,rows,pivot}
     └─ SpriteFrame {index, rect, duration_ms}
        └─ AnimationSequence {frames[], loop, kind,
             hit_timing_ref, source_format}
```

Plus illustration, icon, battlebackground, audioreference,
containermemberreference entities (see entities.json).

## Rules

- **Visual vs sim timing separated:** AnimationSequence carries
  visual frames; `hit_timing_ref` → hittiming entity carries
  gameplay hit/cast frames. They never share constants.
- **Unresolved preserved:** CGG-sourced sequences keep
  `source_format: "cgg"` + status unresolved until V2.08 decode;
  the 154 unresolved frame_bounds CSVs and 21
  unresolved_asset_only identities remain listed, not dropped.
- **Container deps without decode:** containermemberreference
  records CPK/ACB/USM membership + format + decoded flag; no bulk
  extraction in V2.06.
- **Selective loading:** refs carry region+form so Godot loads
  only needed variants; pixel-perfect = integer-scale nearest
  neighbor (UI_UX/V2.08 spec).
- **Rights:** asset records carry provenance + rights state;
  runtime_usage gate applies (CONTENT_PACK_FORMAT).

## Godot mapping (V2.09+)

SpriteSheet→AtlasTexture/ sprites; AnimationSequence→
AnimationPlayer or custom frame player; hit_timing→sim clock.
AudioReference→AudioStream; battlebackground→TextureRect.
Contracts stable; implementation deferred.
