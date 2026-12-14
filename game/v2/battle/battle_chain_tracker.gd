class_name V2BattleChainTracker
extends RefCounted
## Chain-state foundation (V2.12B).
##
## FFBE chaining (MEC-CHAIN-01) is only PARTIALLY documented: the real
## game chains actions by element/family within a timing window and
## applies chain damage/bonus effects. This tracker records enough
## state to (a) emit chain events for presentation, (b) support
## hit-sequence reconstruction, and (c) be extended in V2.12C without
## schema changes. It does NOT implement elemental/spark chaining or
## chain damage bonuses — those remain explicitly unsupported.

# Per-side "last action" signature used for chain adjacency.
var _last := {}   # side -> {"family": String, "element": int, "seq": int}
var _seq := 0


func note_action(side: String, family: String, element: int) -> bool:
	_seq += 1
	var prev: Dictionary = _last.get(side, {})
	_last[side] = {"family": family, "element": element, "seq": _seq}
	# A chain candidate exists when the previous action on the same
	# side shared family+element and happened in the immediately
	# preceding action slot. Window rules are provisional.
	if prev.is_empty():
		return false
	return prev.get("family") == family \
		and int(prev.get("element", -2)) == element


func last_action(side: String) -> Dictionary:
	return _last.get(side, {}).duplicate()


func reset() -> void:
	_last.clear()
	_seq = 0


func to_dict() -> Dictionary:
	return {"last": _last.duplicate(true), "seq": _seq}
