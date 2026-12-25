# 奶屎：黏人又滑溜。先丟陷阱卡位，被壓著打或對手丟道具就潛到背後，貼身放臭氣罩。
const STYLE := {
	"keep": [0, 190],
	"jump": 0.15,
	"tune": {"easy": {"ult": 0.5}},
	"react": {"sk2": {"easy": 0.15, "hard": 0.25}},
	"rules": [
		{"plan": "sk2", "gap": [0, 260], "when": ["cornered"], "easy": 0.2, "hard": 0.4},
		{"plan": "sk2", "gap": [260, 1200], "when": ["busy"], "easy": 0.2, "hard": 0.4},
		{"plan": "shot", "gap": [230, 480], "easy": 0.25, "hard": 0.35},
		{"plan": "shot", "gap": [150, 400], "when": ["down"], "easy": 0.2, "hard": 0.6},
		{"plan": "sk1", "gap": [0, 180], "easy": 0.15, "hard": 0.1},
		{"plan": "sk2", "gap": [0, 230], "when": ["swinging"], "easy": 0.1, "hard": 0.15},
		{"plan": "punch punch2 shot", "gap": [0, 180], "easy": 0.0, "hard": 0.12},
		{"plan": "j_kick punch punch2 kick2", "gap": [190, 330], "easy": 0.05, "hard": 0.12},
	],
}
