# Missing Asset Registry (persistent)

Living record of verified source limitations. Entries are evidence-based;
nothing here is synthesized or substituted. Updated each milestone.

## CG cinematics — referenced but absent from acquired sources

| Resource id | Asset ref | Unit(s) | Evidence |
|---|---|---|---|
| `lb_lbj_lapis4_re.usm` | Scarlet Nova event LB | unitforms 900000523, 900000524 | `F_LIMITBURST_MST` USM field; no `LBMovie90000052*` CPK in 7,544 archives; `LB_LBJ_lapis4.usm` is a different payload |
| `lb_lbq_lapis4new.usm` | Revelta Omega | unitform 100044407 | Only `SLB_LBQ.usm` (different unitform 100023005) exists |
| `lb_lbr_lapis4new.usm` | 画龍点睛 | unitform 207003407 | Only `SLB_LBR.usm` exists |
| `slb_ldb.usm` | FFBEザ・ミュージカル！ | unitforms 100029105–107 | No CPK/USM locally |
| `slb_riko.usm` | リコドキパーティ！ (collab) | unitforms 256000101–106 | No CPK/USM locally |

Recovery requirement: event/collaboration content packs not present in
elvlin rev-39 snapshot. Would need owner-approved acquisition from a
permitted archival source. 13 `cinematic_limitburst` bindings remain
`MISSING` in the audio catalog.

## Animation reconstruction — blocked slots

| Case | Count | Status |
|---|---|---|
| `invalid_frame_bounds` | 6 | unitform:339000127 `limit_atk`; enemies 2052410, 3045310, 5051112, 9990664, 9998305 `idle` — CGS frame rects exceed CGG sheet; provider-GIF fallback returned `no_gif`; SOURCE_MALFORMED, needs CGG sheet-layout repair or new source |
| `missing_cgg` | 15 | single subject `enemy:9990250`, all slots — source absence |
| `missing_cgs` | 73,776 | `no_timing_data` catalog slots — expected, not defects |

## Audio — absent or unverified

| Item | Count | Status |
|---|---|---|
| Character/story voice banks | 0 found | `common_lang` snapshot has no voice ACBs; only 14 voice-ish enemy/meow SFX (`mhxr_*_vo_*`) |
| Animation frame-level sound timing | 0 verified | MST/CGS/CGG/.bmb carry no per-frame audio events; battle-script `.acb,<param>` pairs preserved raw (`script_param`, units unverified); Sync SE is action-level only |
| Provisional audio bindings | 4 | 1 unique SE name with no stream match: `se_limitburst_bash_6_R` (LB ids 212000906/7, 900000364; effect group 8004342). Only non-`_R` variant `se_limitburst_bash_6` exists in Ver36_SE.acb — equivalence unverifiable, kept PROVISIONAL. `SE_MAGIC_DEATH_HIT` resolved V2.12B via ACB cue alias `se_magic_death_1; se_magic_death_hit` (Ver36_SE.acb:s724) → VERIFIED_SOURCE |
| Missing audio bindings | 13 | all cinematic_limitburst (§above) |

## Not blockers

None of these block V2.12B unless a selected battle scenario depends on
the specific missing asset. Combat canonical catalog and engine-ready
profile are complete without them.
