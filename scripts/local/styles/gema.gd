# 奶格瑪：冷靜的中距離。遠遠的蓄氣、放光束，看到破綻瞬步到背後打一套，氣夠就定住對手。
const STYLE := {
	"keep": [0, 330],
	"jump": 0.12,
	"tune": {"easy": {"ult": 0.6}},
	"react": {"sk1 punch punch2 kick2": {"easy": 0.1, "hard": 0.35}},
	"punish": ["sk1 punch punch2 kick2", "sk1 kick kick2"],
	"rules": [
		{"plan": "sk2", "gap": [330, 1200], "when": ["down", "need_meter"], "easy": 0.3, "hard": 0.9},
		{"plan": "sk2", "gap": [560, 1200], "when": ["need_meter"], "easy": 0.25, "hard": 0.4},
		{"plan": "sk1 punch punch2 ult", "gap": [180, 1200], "when": ["busy", "stock"], "easy": 0.1, "hard": 0.5},
		{"plan": "sk1 punch punch2 kick2", "gap": [180, 1200], "when": ["busy"], "easy": 0.2, "hard": 0.5},
		{"plan": "sk1 kick kick2", "gap": [180, 420], "easy": 0.08, "hard": 0.05},
		{"plan": "shot", "gap": [260, 900], "easy": 0.15, "hard": 0.25},
		{"plan": "j_punch punch punch2 shot", "gap": [190, 330], "easy": 0.05, "hard": 0.08},
		{"plan": "j_kick punch punch2 kick2", "gap": [190, 330], "easy": 0.0, "hard": 0.08},
	],
}
