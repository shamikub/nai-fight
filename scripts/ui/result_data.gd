# 勝負動畫每張拼圖的格子大小、腳底位置、比例、播放速度和眼睛座標（像素）。由 tools/result/from_spec.py 產生，不要手改。
const SHEETS := {
	"xiao_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(382, 422), "foot": Vector2(190, 412), "unit": 1.5, "eyes": []},
	"xiao_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(436, 370), "foot": Vector2(218, 362), "unit": 1.5, "eyes": [[Vector2(144, 129), Vector2(268, 129)], [Vector2(104, 316), Vector2(212, 264)]]},
	"wa_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(386, 550), "foot": Vector2(192, 542), "unit": 1.5, "eyes": []},
	"wa_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(516, 420), "foot": Vector2(258, 411), "unit": 1.5, "eyes": [[Vector2(234, 96), Vector2(294, 96)], [Vector2(232, 56), Vector2(286, 56)]]},
	"dan_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(399, 468), "foot": Vector2(200, 459), "unit": 1.5, "eyes": []},
	"dan_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(468, 436), "foot": Vector2(234, 428), "unit": 1.5, "eyes": [[Vector2(138, 150), Vector2(248, 100)], [Vector2(330, 142), Vector2(386, 255)]]},
	"shu_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(400, 498), "foot": Vector2(200, 489), "unit": 1.5, "eyes": []},
	"shu_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(440, 352), "foot": Vector2(219, 344), "unit": 1.5, "eyes": [[Vector2(202, 100), Vector2(273, 100)], [Vector2(258, 146), Vector2(318, 190)]]},
	"ba_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(442, 582), "foot": Vector2(220, 573), "unit": 1.5, "eyes": []},
	"ba_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(597, 420), "foot": Vector2(298, 411), "unit": 1.5, "eyes": [[Vector2(292, 108), Vector2(360, 90)], [Vector2(278, 291), Vector2(320, 238)]]},
	"shi_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(309, 408), "foot": Vector2(154, 399), "unit": 1.5, "eyes": []},
	"shi_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(492, 441), "foot": Vector2(246, 432), "unit": 1.5, "eyes": [[Vector2(273, 94), Vector2(342, 124)], [Vector2(210, 210), Vector2(285, 196)]]},
	"gema_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(453, 537), "foot": Vector2(226, 528), "unit": 1.5, "eyes": []},
	"gema_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(428, 378), "foot": Vector2(213, 369), "unit": 1.5, "eyes": [[Vector2(189, 72), Vector2(237, 72)], [Vector2(200, 72), Vector2(234, 72)]]},
	"dou_win": {"n": 2, "cols": 2, "fps": 2.5, "loop": true, "cell": Vector2(426, 375), "foot": Vector2(213, 366), "unit": 1.5, "eyes": []},
	"dou_lose": {"n": 2, "cols": 2, "fps": 0.55, "loop": false, "cell": Vector2(363, 334), "foot": Vector2(182, 326), "unit": 1.5, "eyes": [[Vector2(82, 142), Vector2(262, 148)], [Vector2(38, 213), Vector2(158, 93)]]},
}
