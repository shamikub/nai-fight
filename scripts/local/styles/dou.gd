# 奶豆：手短血薄打不贏對拼，邊退邊打。遠處叫豆芽、三連豆，被貼近就彈走，擋到再反擊。
const STYLE := {
	"keep": [260, 460],
	"jump": 0.08,
	"tune": {"easy": {"ult": 0.5}, "hard": {"wary": 0.85, "block": 0.92}},
	"react": {},
	"rules": [
		{"plan": "j_kick punch punch2 shot", "gap": [190, 330], "easy": 0.05, "hard": 0.1},
		{"plan": "sk1", "gap": [0, 200], "when": ["cornered"], "easy": 0.2, "hard": 0.6},
		{"plan": "ult", "gap": [150, 430], "when": ["stock"], "easy": 0.15, "hard": 0.3},
		{"plan": "sk2", "gap": [250, 1200], "easy": 0.15, "hard": 0.65},
		{"plan": "shot", "gap": [200, 420], "easy": 0.25, "hard": 0.35},
	],
}
