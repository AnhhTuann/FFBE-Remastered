# Event Center Design — EV01–EV10

**EV01:** historical event list w/ original start/end dates,
region, reruns, versions — distinguish rerun vs original.
**EV02:** collab units/forms/skills/equipment/Vision Cards/banners/
events/rewards — per-collab rights state.
**EV03:** exploration (raid) events, raid summons, rewards,
exchange — offline progression + reward integrity.
**EV04:** King Mog / farming events & event currency — valid drops,
exchange storage, no double-claim.
**EV05:** story events, wave battles, challenge events, missions —
replayable when restored.
**EV06:** seasonal events (Halloween, winter/Noël, Tết, festivals)
— per-region evidence, exclusivity, rewards.
**EV07:** anniversary, login campaigns, special missions, limited
summons — historical metadata + offline adaptation.
**EV08:** Event Center manual unlock/replay — browse/search by
region/date/type/series; no online server dependency.
**EV09:** full collab event inventory — every evidenced collab,
not just popular examples.
**EV10:** original/custom units & events — separate CUSTOM namespace;
validated import packs.

## Discovery UI (PROPOSED)

Tabs: All / Timeline / By Region / By Category / Collab Series /
Seasonal / Anniversary / Favorites / Completed. Search + sort +
reward preview + completion badge. All filters local.

## Event record schema

```
Event {
  id, region, category: story|raid|king_mog|farming|challenge|
    exploration|collab|seasonal|anniversary|login|custom,
  collab_series (nullable),
  original_dates {start,end,rerun_dates[]} | null,
  availability: event_center|manual_unlock|always,
  state: discovered|locked|available|unlocked|in_progress|
         completed|replayable,
  stages[], bosses[], currencies[], exchange_shop_ref,
  linked_banners[], bonus_units[], first_clear_rewards[],
  repeat_rewards[], reward_ledger_keys[], provenance,
  content_version, rights_state
}
```

Original dates stored as historical metadata only; offline
availability independent (EV01/EV08).

## Lifecycle

Discovered → Locked → Available → Unlocked → In progress →
Completed → Replayable. Manual unlock from Event Center (no
server). Replay rules per event config; first-clear vs repeat
reward policies explicit per event (PROPOSED default: first-clear
unique rewards once; repeatable currency/drops).

## Categories → data mapping

- Story events: F_STORY_EVENT_MST + story/sub tables.
- Seasonal: F_SEASON_EVENT_* family (group/ability/reward/glory).
- Challenge: F_CHALLENGE_MST 128,622 + F_SP_CHALLENGE_MST.
- Missions: F_MISSION_MST 53,203 + F_FIXED_PARTY_MISSION_MST.
- Login: F_LOGIN_BONUS_* (sparse — coverage gap noted).
- Raid/farming/KingMog/exploration: server-side tables absent →
  REMASTERED_ADAPTATION content packs required (V2.07+).

## Collaborations (EV02/EV09)

Per-collab pack: units, forms, skills, equipment, Vision Cards,
banners, events, rewards + rights metadata. Inventory seeded from
evidenced collab banners/text; completeness tracked as coverage
metric, not claimed.

## Custom content (EV10)

CUSTOM namespace: `custom_*` IDs, separate content packs, validated
import (schema + rights metadata), cannot overwrite GL/JP
identities — enforced by ID prefix + validation (CONTENT_REQUIREMENTS).
