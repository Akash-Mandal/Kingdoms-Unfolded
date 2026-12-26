extends RefCounted
## UiHitTest — asks whether a visible, input-blocking control covers a screen
## point. Unlike gui_get_hovered_control() this is correct for any finger.

static func blocks(viewport: Viewport, pos: Vector2) -> bool:
	return viewport != null and _covers(viewport, pos)

static func _covers(node: Node, pos: Vector2) -> bool:
	if node is CanvasLayer and not (node as CanvasLayer).visible:
		return false
	if node is CanvasItem and not (node as CanvasItem).visible:
		return false
	if node is Control:
		var c := node as Control
		var local := c.get_global_transform_with_canvas().affine_inverse() * pos
		var inside := Rect2(Vector2.ZERO, c.size).has_point(local)
		if inside and c.mouse_filter == Control.MOUSE_FILTER_STOP:
			return true
		if not inside and c.clip_contents:
			return false
	for child in node.get_children():
		if _covers(child, pos):
			return true
	return false
