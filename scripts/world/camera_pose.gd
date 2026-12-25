extends RefCounted
## CameraPose — projection math for the orbit camera, independent of the scene.

## Vector from the pivot to the eye.
static func offset(yaw: float, pitch: float, dist: float) -> Vector3:
	return Vector3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw)) * dist

static func transform_for(eye: Vector3, target: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)

## World direction through a screen point, matching a KEEP_HEIGHT Camera3D.
static func ray_dir(xf: Transform3D, screen: Vector2, view_size: Vector2, fov_deg: float) -> Vector3:
	var half := tan(deg_to_rad(fov_deg) * 0.5)
	var ndc := Vector2(screen.x / view_size.x * 2.0 - 1.0, 1.0 - screen.y / view_size.y * 2.0)
	var local := Vector3(ndc.x * half * view_size.x / view_size.y, ndc.y * half, -1.0)
	return (xf.basis * local).normalized()

## Where a screen point meets the horizontal plane at plane_y. Rays at or above
## the horizon, or beyond max_range, are pulled in to max_range so the result is
## always finite and changes smoothly.
static func plane_point(xf: Transform3D, screen: Vector2, view_size: Vector2, fov_deg: float, plane_y: float, max_range: float) -> Vector3:
	var dir := ray_dir(xf, screen, view_size, fov_deg)
	var t := max_range
	if dir.y < -0.0001:
		t = minf((xf.origin.y - plane_y) / -dir.y, max_range)
	var p := xf.origin + dir * maxf(t, 0.0)
	p.y = plane_y
	return p
