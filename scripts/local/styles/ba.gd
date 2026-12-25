# 奶霸：慢慢逼近的重量級。對手愛出手就擺架式反擊，靠近就抓；遠遠的用吼聲頂住。欄位說明在 bot.gd 的 _style。
const STYLE := {
	"keep": [0, 150],
	"jump": 0.2,
	"tune": {"easy": {"ult": 0.5}},
	"react": {"sk2": {"easy": 0.15, "hard": 0.4}},
	"rules": [
		{"plan": "sk2", "gap": [0, 210], "when": ["swinging"], "easy": 0.2, "hard": 0.25},
		{"plan": "sk1", "gap": [0, 180], "when": ["guarding"], "easy": 0.3, "hard": 0.7},
		{"plan": "sk1", "gap": [0, 180], "easy": 0.1, "hard": 0.12},
		{"plan": "shot", "gap": [190, 310], "easy": 0.2, "hard": 0.3},
		{"plan": "ult", "gap": [300, 1200], "when": ["busy"], "easy": 0.2, "hard": 0.5},
		{"plan": "j_kick punch punch2 shot", "gap": [190, 330], "easy": 0.05, "hard": 0.12},
		{"plan": "j_punch punch punch2 ult", "gap": [190, 330], "when": ["stock"], "easy": 0.0, "hard": 0.12},
	],
}
