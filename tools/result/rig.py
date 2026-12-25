"""勝負動畫的骨架：和對戰動作共用 ../sprites/rig.py，這裡只寫不一樣的關節。"""
import importlib.util
import os

_at = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sprites", "rig.py")
_spec = importlib.util.spec_from_file_location("sprites_rig", _at)
_rig = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_rig)

RIGS = _rig.RIGS
Rig, outside, smooth = _rig.Rig, _rig.outside, _rig.smooth
# 奶蛋的勝負動畫是用這組關節算的，重算才會和現有的圖一致
RIGS["dan"] = dict(px=151, neck=(0.55, 1.12), hip=0.0, waist=(0.0, 0.8))
