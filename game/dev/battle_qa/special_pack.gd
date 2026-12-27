extends RefCounted
## Original synthetic-test fixtures. All bindings reference the authorized Spark atlas.
const ROWS := [
	["900001","absorb","limit","single",[24],""],
	["900008","buff","limit","single",[30,36,42,48,54],""],
	["900018","barrier","magic","all",[32],"fire"],
	["900010","absorb","magic","all",[28],"ice"],
	["900011","buff","magic","single",[34],"lightning"],
	["healing","healing","magic","all",[26],""],
	["barrier","barrier","magic","all",[23],""],
	["900016","debuff","limit","all",[38],"dark"],
	["buff","absorb","magic","all",[22],""],
	["cleanse","healing","magic","all",[25],""]
]


static func key(n: int) -> String:
	return "ability:GL:%d@base" % (910000+n)


static func build(qa, n: int) -> V2BattleScenario:
	var loadouts: Array = [[],[1],[1],[2],[3,4],[6,7,9],[5],[1,2,3,4,5,7],[1]][n]
	var foes: Array = [920003,920002] if n in [2,4,7] else [920004 if n == 6 else 920003]
	var sc: V2BattleScenario = qa.scenario(loadouts.size(),foes,[0,1850,900,1650,3100,1600,4200,5200,1050][n])
	sc.data.id = "synthetic_limit_%02d" % n
	var profiles := {}
	for i in ROWS.size():
		var r: Array = ROWS[i]
		var special := {"cost":100,"launch":16,"spark":r[0],"charge":r[1],"pose":r[2],"area":r[3]}
		special.side = "ally" if i+1 in [6,7,9,10] else "enemy"
		if r[5] != "":
			special.element = r[5]
		profiles[key(i+1)] = {"special":special,"commit":4,"hits":r[4],"recovery":12,"finish":6}
	sc.data.schedule = {"choose_actor":true,"mode":"overlap" if n == 7 else "serial","gap":4,"profiles":profiles,"interrupt":true}
	if n in [5,6]:
		sc.data.schedule.priority = {str(loadouts.size()+1):10}
	for i in loadouts.size():
		var ally: Dictionary = sc.allies()[i]
		ally.abilities = [key(loadouts[i])]
		if n == 5 and i == 0:
			ally.abilities.append(key(10))
		ally.stats.hp = 3800 if n == 6 else (20 if n == 8 else 1500)
		ally.stats.mag = 85
		ally.gauge = {"start":0 if n == 1 else 100,"gain":50}
	for foe in sc.enemies():
		foe.stats.atk = 55 if n == 5 else 32
		foe.ai = "attack"
		if n == 6:
			foe.stats.mag = 43
			foe.abilities = [key(8)]
			foe.ai = {"profile":"BOSS_PHASED","opening":key(8)}
			foe.gauge = {"start":100,"gain":50}
	return sc
