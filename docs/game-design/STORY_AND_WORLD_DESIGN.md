# Story & World Design

## Evidence

Confirmed: F_STORY_MST 41 · F_STORY_SUB_MST · F_PICTURE_STORY_MST ·
F_STORY_EVENT_MST · F_QUEST_MST 269 · F_QUEST_SUB_MST ·
F_PANEL_QUEST_* · F_WORLD_MST 7 · F_MAP_ROUTE_MST 1,006 ·
F_AREA_MST 3,896 · F_TOWN_MST 80 · F_DUNGEON_MST 9,752 ·
F_NPC_MST · F_TELEPO_MST · F_ARCHIVE_MST · extensive F_TEXT_*
story/quest/area/town names. Absent: scenario/episode/world-map
MSTs → dialogue/cutscene structure needs V2.07 or REMASTERED.

## Design

- **Seasons/chapters:** story tree from story/sub + quest
  prerequisites; chapter select with completion badges.
- **World maps:** F_WORLD_MST + F_MAP_ROUTE_MST nodes;
  locations unlock progressively.
- **Towns:** F_TOWN_MST + F_TOWN_STORE_* — town facilities, NPC
  interactions, store comments.
- **Dungeons/quests:** F_DUNGEON_MST + F_QUEST_MST objectives;
  first-clear vs repeat rewards.
- **Dialogue/cutscenes:** text tables exist (F_TEXT_STORY_*,
  F_TEXT_QUEST*, F_TEXT_SCENARIO_BATTLE); movie/video packs are
  separate content (V2.03) — mark MISSING where absent.
- **Story archive:** completed scenes replayable from archive.
- **Graceful gaps:** any missing dialogue/asset/stage shows
  "content unavailable" marker with provenance — never fabricated
  as original.

## Unlock rules (PROPOSED)

Story node unlocks on predecessor completion + quest prerequisites;
towns/dungeons gated by story progress; replay always allowed.
