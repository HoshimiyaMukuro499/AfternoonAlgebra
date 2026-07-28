# BlackMoveStrategy.gd
# 黑色移动策略：不能主动移动
extends "res://MoveStrategyBase.gd"

func execute(_marble: Marble2D, _direction: int, _steps: int) -> bool:
	print("当前颜色为黑色，不能主动移动")
	return false

