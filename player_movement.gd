extends CharacterBody3D

@onready var camera_pivot: Node3D = $CameraPivot
@onready var model: Node3D = $Model
# @onready var animation_player: AnimationPlayer = $Model/AnimationPlayer

@export_group("Base Movement")
@export var walk_speed: float = 6.0
@export var sprint_speed: float = 10.0
@export var acceleration: float = 15.0
@export var deceleration: float = 20.0
@export var air_acceleration: float = 8.0
@export var air_deceleration: float = 4.0
@export var rotation_speed: float = 12.0

@export_group("Gravity & Jump")
@export var gravity: float = 30.0
@export var jump_force: float = 12.0
@export var double_jump_force: float = 10.5
@export var triple_jump_force: float = 14.0
@export var long_jump_force_up: float = 6.0
@export var long_jump_force_forward: float = 16.0
@export var fall_gravity_multiplier: float = 1.6
@export var jump_cut_gravity_multiplier: float = 2.4
@export var max_fall_speed: float = 40.0

@export_group("Backflip")
@export var backflip_height_multiplier: float = 1.3
@export var backflip_backward_speed_ratio: float = 0.5

@export_group("Chain Jump")
@export var second_jump_height_multiplier: float = 1.1
@export var triple_jump_speed_threshold: float = 0.7
@export var second_jump_speed_threshold: float = 0.5

@export_group("Wall Jump / Wall Slide")
@export var wall_slide_speed: float = 2.5
@export var wall_slide_gravity_ratio: float = 0.5
@export var wall_jump_force_up: float = 11.0
@export var wall_jump_force_away: float = 8.0
@export var wall_stick_time: float = 0.15
@export var wall_normal_threshold: float = 0.3

@export_group("Air Dash")
@export var air_dash_speed: float = 18.0
@export var air_dash_duration: float = 0.2
@export var air_dash_cooldown: float = 0.6

@export_group("Ground Pound")
@export var ground_pound_speed: float = 35.0
@export var ground_pound_hang_time: float = 0.15
@export var ground_pound_jump_force: float = 15.0

@export_group("Dive")
@export var dive_force_up: float = 4.0
@export var dive_force_forward: float = 14.0
@export var dive_gravity_multiplier: float = 1.2
@export var dive_horizontal_drag_ratio: float = 0.5

@export_group("Slide / Crouch")
@export var slide_speed: float = 12.0
@export var slide_friction: float = 8.0
@export var slide_stop_threshold: float = 0.5
@export var crouch_speed: float = 3.0

@export_group("Tolerances")
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.15
@export var input_dead_zone: float = 0.1
@export var rotation_dead_zone: float = 0.5

@export_group("Camera")
@export var mouse_sensitivity: float = 0.002
@export var camera_min_pitch: float = -80.0
@export var camera_max_pitch: float = 70.0

@export_group("Wall Jump Air Control")
@export var wall_jump_air_control_ratio: float = 0.4

@export_group("Long Jump Air Control")
@export var long_jump_air_control_ratio: float = 0.3

enum State {
	IDLE,
	RUN,
	SPRINT,
	JUMP,
	DOUBLE_JUMP,
	TRIPLE_JUMP,
	LONG_JUMP,
	FALL,
	WALL_SLIDE,
	WALL_JUMP,
	AIR_DASH,
	GROUND_POUND,
	GROUND_POUND_LAND,
	DIVE,
	SLIDE,
	CROUCH,
}

var current_state: State = State.IDLE
var previous_state: State = State.IDLE

var move_direction: Vector3 = Vector3.ZERO
var input_direction: Vector2 = Vector2.ZERO
var current_speed: float = 0.0
var is_sprinting: bool = false

var jump_count: int = 0
var jump_chain_timer: float = 0.0
var jump_chain_timeout: float = 0.4

var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var was_on_floor: bool = false

var wall_normal: Vector3 = Vector3.ZERO
var wall_stick_timer: float = 0.0
var is_on_wall: bool = false

var air_dash_timer: float = 0.0
var air_dash_cooldown_timer: float = 0.0
var has_air_dashed: bool = false
var dash_direction: Vector3 = Vector3.ZERO

var ground_pound_timer: float = 0.0
var is_ground_pound_landing: bool = false

var is_diving: bool = false
var dive_direction: Vector3 = Vector3.ZERO

var slide_velocity: Vector3 = Vector3.ZERO

var has_double_jumped: bool = false


func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		camera_pivot.rotate_y(-event.relative.x * mouse_sensitivity)
		camera_pivot.rotation.x = clamp(
			camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
			deg_to_rad(camera_min_pitch),
			deg_to_rad(camera_max_pitch)
		)

	if event.is_action_pressed("ui_cancel"):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _physics_process(delta: float) -> void:
	_update_input()
	_update_timers(delta)
	_detect_wall()
	_state_machine(delta)
	_apply_movement(delta)
	_update_model_rotation(delta)
	# _update_animations()
	move_and_slide()


func _update_input() -> void:
	input_direction = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	is_sprinting = Input.is_action_pressed("sprint")

	var cam_basis = camera_pivot.global_transform.basis
	var forward = -cam_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right = cam_basis.x
	right.y = 0.0
	right = right.normalized()

	move_direction = (forward * -input_direction.y + right * input_direction.x).normalized()

	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = jump_buffer_time


func _update_timers(delta: float) -> void:
	if is_on_floor():
		coyote_timer = coyote_time
		was_on_floor = true
	else:
		if was_on_floor:
			was_on_floor = false
		coyote_timer -= delta

	if jump_buffer_timer > 0.0:
		jump_buffer_timer -= delta

	if jump_chain_timer > 0.0:
		jump_chain_timer -= delta
	else:
		jump_count = 0

	if air_dash_cooldown_timer > 0.0:
		air_dash_cooldown_timer -= delta

	if wall_stick_timer > 0.0:
		wall_stick_timer -= delta


func _detect_wall() -> void:
	is_on_wall = false
	wall_normal = Vector3.ZERO

	if is_on_floor():
		return

	for i in get_slide_collision_count():
		var collision = get_slide_collision(i)
		var normal = collision.get_normal()
		if abs(normal.y) < wall_normal_threshold:
			is_on_wall = true
			wall_normal = normal
			break


func _state_machine(delta: float) -> void:
	previous_state = current_state

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.RUN:
			_state_run(delta)
		State.SPRINT:
			_state_sprint(delta)
		State.JUMP, State.DOUBLE_JUMP, State.TRIPLE_JUMP:
			_state_airborne(delta)
		State.LONG_JUMP:
			_state_long_jump(delta)
		State.FALL:
			_state_fall(delta)
		State.WALL_SLIDE:
			_state_wall_slide(delta)
		State.WALL_JUMP:
			_state_wall_jump(delta)
		State.AIR_DASH:
			_state_air_dash(delta)
		State.GROUND_POUND:
			_state_ground_pound(delta)
		State.GROUND_POUND_LAND:
			_state_ground_pound_land(delta)
		State.DIVE:
			_state_dive(delta)
		State.SLIDE:
			_state_slide(delta)
		State.CROUCH:
			_state_crouch(delta)


func _state_idle(_delta: float) -> void:
	_apply_gravity(_delta)

	if not is_on_floor():
		_change_state(State.FALL)
		return

	if _try_jump():
		return

	if Input.is_action_just_pressed("crouch"):
		_change_state(State.CROUCH)
		return

	if move_direction.length() > input_dead_zone:
		if is_sprinting:
			_change_state(State.SPRINT)
		else:
			_change_state(State.RUN)


func _state_run(_delta: float) -> void:
	_apply_gravity(_delta)
	current_speed = walk_speed

	if not is_on_floor():
		_change_state(State.FALL)
		return

	if _try_jump():
		return

	if Input.is_action_just_pressed("crouch"):
		if current_speed > walk_speed * slide_stop_threshold:
			_start_slide()
		else:
			_change_state(State.CROUCH)
		return

	if is_sprinting:
		_change_state(State.SPRINT)
		return

	if move_direction.length() < input_dead_zone:
		_change_state(State.IDLE)
		return

	var target_velocity = move_direction * current_speed
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * _delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * _delta)


func _state_sprint(_delta: float) -> void:
	_apply_gravity(_delta)
	current_speed = sprint_speed

	if not is_on_floor():
		_change_state(State.FALL)
		return

	if _try_jump():
		return

	if Input.is_action_just_pressed("crouch"):
		_start_slide()
		return

	if not is_sprinting or move_direction.length() < input_dead_zone:
		_change_state(State.RUN)
		return

	var target_velocity = move_direction * current_speed
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * _delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * _delta)


func _state_airborne(_delta: float) -> void:
	_apply_gravity(_delta)
	_apply_air_control(_delta)

	if is_on_floor():
		_on_land()
		return

	if is_on_wall and velocity.y < 0.0:
		_change_state(State.WALL_SLIDE)
		return

	if Input.is_action_just_pressed("jump") and not has_double_jumped and current_state == State.JUMP:
		_do_double_jump()
		return

	if Input.is_action_just_pressed("dash") and _can_air_dash():
		_start_air_dash()
		return

	if Input.is_action_just_pressed("ground_pound"):
		_start_ground_pound()
		return

	if Input.is_action_just_pressed("dive") and move_direction.length() > input_dead_zone:
		_start_dive()
		return

	if velocity.y < 0.0 and current_state != State.FALL:
		pass


func _state_long_jump(_delta: float) -> void:
	_apply_gravity(_delta)
	var target_velocity = move_direction * long_jump_force_forward * long_jump_air_control_ratio
	velocity.x = move_toward(velocity.x, velocity.x + target_velocity.x, air_acceleration * long_jump_air_control_ratio * _delta)
	velocity.z = move_toward(velocity.z, velocity.z + target_velocity.z, air_acceleration * long_jump_air_control_ratio * _delta)

	if is_on_floor():
		_on_land()
		return

	if Input.is_action_just_pressed("dash") and _can_air_dash():
		_start_air_dash()
		return

	if Input.is_action_just_pressed("ground_pound"):
		_start_ground_pound()
		return


func _state_fall(_delta: float) -> void:
	_apply_gravity(_delta)
	_apply_air_control(_delta)

	if is_on_floor():
		_on_land()
		return

	if _try_coyote_jump():
		return

	if is_on_wall and velocity.y < 0.0:
		_change_state(State.WALL_SLIDE)
		return

	if Input.is_action_just_pressed("jump") and not has_double_jumped:
		_do_double_jump()
		return

	if Input.is_action_just_pressed("dash") and _can_air_dash():
		_start_air_dash()
		return

	if Input.is_action_just_pressed("ground_pound"):
		_start_ground_pound()
		return

	if Input.is_action_just_pressed("dive") and move_direction.length() > input_dead_zone:
		_start_dive()
		return


func _state_wall_slide(_delta: float) -> void:
	velocity.y = move_toward(velocity.y, -wall_slide_speed, gravity * wall_slide_gravity_ratio * _delta)
	_apply_air_control(_delta)

	if is_on_floor():
		_on_land()
		return

	if Input.is_action_just_pressed("jump"):
		_do_wall_jump()
		return

	if not is_on_wall:
		wall_stick_timer -= _delta
		if wall_stick_timer <= 0.0:
			_change_state(State.FALL)
		return
	else:
		wall_stick_timer = wall_stick_time


func _state_wall_jump(_delta: float) -> void:
	_apply_gravity(_delta)
	var target_velocity = move_direction * walk_speed * wall_jump_air_control_ratio
	velocity.x = move_toward(velocity.x, target_velocity.x, air_acceleration * wall_jump_air_control_ratio * _delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, air_acceleration * wall_jump_air_control_ratio * _delta)

	if is_on_floor():
		_on_land()
		return

	if is_on_wall and velocity.y < 0.0:
		_change_state(State.WALL_SLIDE)
		return

	if Input.is_action_just_pressed("jump") and not has_double_jumped:
		_do_double_jump()
		return

	if Input.is_action_just_pressed("dash") and _can_air_dash():
		_start_air_dash()
		return

	if Input.is_action_just_pressed("ground_pound"):
		_start_ground_pound()
		return

	if velocity.y < 0.0:
		_change_state(State.FALL)


func _state_air_dash(_delta: float) -> void:
	air_dash_timer -= _delta

	if air_dash_timer <= 0.0:
		velocity.y = 0.0
		_change_state(State.FALL)
		return

	velocity = dash_direction * air_dash_speed
	velocity.y = 0.0

	if is_on_floor():
		_on_land()
		return

	if is_on_wall:
		_change_state(State.WALL_SLIDE)
		return


func _state_ground_pound(_delta: float) -> void:
	if ground_pound_timer > 0.0:
		ground_pound_timer -= _delta
		velocity = Vector3.ZERO
		return

	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = -ground_pound_speed

	if is_on_floor():
		is_ground_pound_landing = true
		_change_state(State.GROUND_POUND_LAND)
		# ANIMATION: ground pound impact animation + camera shake?


func _state_ground_pound_land(_delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	_apply_gravity(_delta)

	if Input.is_action_just_pressed("jump"):
		velocity.y = ground_pound_jump_force
		is_ground_pound_landing = false
		_change_state(State.JUMP)
		# ANIMATION: Play high bounce jump animation (ground pound jump)
		return

	if move_direction.length() > input_dead_zone:
		is_ground_pound_landing = false
		_change_state(State.RUN)
		return

	if Input.is_action_just_pressed("crouch"):
		is_ground_pound_landing = false
		_change_state(State.CROUCH)


func _state_dive(_delta: float) -> void:
	velocity.y -= gravity * dive_gravity_multiplier * _delta
	velocity.y = max(velocity.y, -max_fall_speed)

	velocity.x = move_toward(velocity.x, 0.0, air_deceleration * dive_horizontal_drag_ratio * _delta)
	velocity.z = move_toward(velocity.z, 0.0, air_deceleration * dive_horizontal_drag_ratio * _delta)

	if is_on_floor():
		_start_slide()
		return

	if is_on_wall:
		_change_state(State.WALL_SLIDE)
		return


func _state_slide(_delta: float) -> void:
	_apply_gravity(_delta)

	if not is_on_floor():
		_change_state(State.FALL)
		return

	var h_speed = Vector2(velocity.x, velocity.z).length()
	if h_speed > slide_stop_threshold:
		velocity.x = move_toward(velocity.x, 0.0, slide_friction * _delta)
		velocity.z = move_toward(velocity.z, 0.0, slide_friction * _delta)
	else:
		_change_state(State.CROUCH)
		return

	if Input.is_action_just_pressed("jump"):
		_do_long_jump()
		return

	if not Input.is_action_pressed("crouch"):
		_change_state(State.RUN)


func _state_crouch(_delta: float) -> void:
	_apply_gravity(_delta)
	current_speed = crouch_speed

	if not is_on_floor():
		_change_state(State.FALL)
		return

	if Input.is_action_just_pressed("jump"):
		if move_direction.length() < input_dead_zone:
			_do_backflip()
			return
		else:
			_do_long_jump()
			return

	if not Input.is_action_pressed("crouch"):
		_change_state(State.IDLE)
		return

	if move_direction.length() > input_dead_zone:
		var target_velocity = move_direction * current_speed
		velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * _delta)
		velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * _delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, deceleration * _delta)
		velocity.z = move_toward(velocity.z, 0.0, deceleration * _delta)


func _try_jump() -> bool:
	if jump_buffer_timer > 0.0 and is_on_floor():
		jump_buffer_timer = 0.0
		_do_jump()
		return true
	return false


func _try_coyote_jump() -> bool:
	if jump_buffer_timer > 0.0 and coyote_timer > 0.0 and not is_on_floor():
		jump_buffer_timer = 0.0
		coyote_timer = 0.0
		_do_jump()
		return true
	return false


func _do_jump() -> void:
	jump_count += 1
	jump_chain_timer = jump_chain_timeout

	if jump_count >= 3 and _get_horizontal_speed() > sprint_speed * triple_jump_speed_threshold:
		velocity.y = triple_jump_force
		_change_state(State.TRIPLE_JUMP)
		has_double_jumped = true
		# ANIMATION: Play triple jump animation (front flip)
	elif jump_count == 2 and _get_horizontal_speed() > walk_speed * second_jump_speed_threshold:
		velocity.y = jump_force * second_jump_height_multiplier
		_change_state(State.JUMP)
		# ANIMATION: Play chain jump spin animation
	else:
		jump_count = 1
		velocity.y = jump_force
		_change_state(State.JUMP)
		# ANIMATION: Play basic jump animation

	has_double_jumped = false
	has_air_dashed = false


func _do_double_jump() -> void:
	has_double_jumped = true
	velocity.y = double_jump_force

	if move_direction.length() > input_dead_zone:
		var h_speed = _get_horizontal_speed()
		var new_speed = max(h_speed, walk_speed)
		velocity.x = move_direction.x * new_speed
		velocity.z = move_direction.z * new_speed

	_change_state(State.DOUBLE_JUMP)
	# ANIMATION: Play double jump animation (air flip)


func _do_wall_jump() -> void:
	var jump_dir = wall_normal * wall_jump_force_away
	velocity.x = jump_dir.x
	velocity.z = jump_dir.z
	velocity.y = wall_jump_force_up

	has_double_jumped = false
	has_air_dashed = false

	_change_state(State.WALL_JUMP)
	# ANIMATION: Play wall jump animation (push off wall)


func _do_long_jump() -> void:
	var forward_dir = model.global_transform.basis.z.normalized()
	if move_direction.length() > input_dead_zone:
		forward_dir = move_direction

	velocity.y = long_jump_force_up
	velocity.x = forward_dir.x * long_jump_force_forward
	velocity.z = forward_dir.z * long_jump_force_forward

	_change_state(State.LONG_JUMP)
	# ANIMATION: Play long jump animation (stretched body forward)


func _do_backflip() -> void:
	var back_dir = -model.global_transform.basis.z.normalized()
	velocity.y = jump_force * backflip_height_multiplier
	velocity.x = back_dir.x * walk_speed * backflip_backward_speed_ratio
	velocity.z = back_dir.z * walk_speed * backflip_backward_speed_ratio

	has_double_jumped = true
	_change_state(State.JUMP)
	# ANIMATION: Play backflip animation (backward somersault)


func _start_air_dash() -> void:
	has_air_dashed = true
	air_dash_timer = air_dash_duration
	air_dash_cooldown_timer = air_dash_cooldown

	if move_direction.length() > input_dead_zone:
		dash_direction = move_direction
	else:
		dash_direction = -model.global_transform.basis.z.normalized()

	velocity = dash_direction * air_dash_speed
	velocity.y = 0.0

	_change_state(State.AIR_DASH)
	# ANIMATION: Play air dash animation (speed trail)


func _start_ground_pound() -> void:
	ground_pound_timer = ground_pound_hang_time
	velocity = Vector3.ZERO
	_change_state(State.GROUND_POUND)
	# ANIMATION: Play ground pound start animation (flip upside down?)


func _start_dive() -> void:
	dive_direction = move_direction.normalized()
	velocity.y = dive_force_up
	velocity.x = dive_direction.x * dive_force_forward
	velocity.z = dive_direction.z * dive_force_forward

	is_diving = true
	_change_state(State.DIVE)
	# ANIMATION: Play dive animation (forward lunge)


func _start_slide() -> void:
	var forward_dir: Vector3
	if move_direction.length() > input_dead_zone:
		forward_dir = move_direction
	else:
		forward_dir = -model.global_transform.basis.z.normalized()

	var h_speed = _get_horizontal_speed()
	var slide_spd = max(h_speed, slide_speed)

	velocity.x = forward_dir.x * slide_spd
	velocity.z = forward_dir.z * slide_spd

	_change_state(State.SLIDE)
	# ANIMATION: Play slide animation (ground slide)


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = 0.0
		return

	var grav_mult = 1.0
	if velocity.y < 0.0:
		grav_mult = fall_gravity_multiplier
	elif velocity.y > 0.0 and not Input.is_action_pressed("jump"):
		grav_mult = jump_cut_gravity_multiplier

	velocity.y -= gravity * grav_mult * delta
	velocity.y = max(velocity.y, -max_fall_speed)


func _apply_air_control(delta: float) -> void:
	var target_speed = walk_speed
	if is_sprinting:
		target_speed = sprint_speed

	if move_direction.length() > input_dead_zone:
		var target_velocity = move_direction * target_speed
		velocity.x = move_toward(velocity.x, target_velocity.x, air_acceleration * delta)
		velocity.z = move_toward(velocity.z, target_velocity.z, air_acceleration * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, air_deceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, air_deceleration * delta)


func _apply_movement(_delta: float) -> void:
	if is_on_floor() and current_state in [State.IDLE]:
		if move_direction.length() > input_dead_zone:
			var target_velocity = move_direction * current_speed
			velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * _delta)
			velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * _delta)
		else:
			velocity.x = move_toward(velocity.x, 0.0, deceleration * _delta)
			velocity.z = move_toward(velocity.z, 0.0, deceleration * _delta)


func _on_land() -> void:
	is_diving = false
	is_ground_pound_landing = false

	if Input.is_action_pressed("crouch"):
		if _get_horizontal_speed() > walk_speed * slide_stop_threshold:
			_start_slide()
		else:
			_change_state(State.CROUCH)
		return

	if move_direction.length() > input_dead_zone:
		if is_sprinting:
			_change_state(State.SPRINT)
		else:
			_change_state(State.RUN)
	else:
		jump_count = 0
		_change_state(State.IDLE)


func _update_model_rotation(delta: float) -> void:
	var h_velocity = Vector3(velocity.x, 0.0, velocity.z)
	if h_velocity.length() > rotation_dead_zone:
		var target_rotation = atan2(h_velocity.x, h_velocity.z)
		model.rotation.y = lerp_angle(model.rotation.y, target_rotation, rotation_speed * delta)


func _change_state(new_state: State) -> void:
	if current_state == new_state:
		return

	match current_state:
		State.WALL_SLIDE:
			wall_stick_timer = 0.0
		State.AIR_DASH:
			air_dash_timer = 0.0
		State.GROUND_POUND_LAND:
			is_ground_pound_landing = false
		State.DIVE:
			is_diving = false

	match new_state:
		State.WALL_SLIDE:
			has_double_jumped = false
			has_air_dashed = false
			wall_stick_timer = wall_stick_time

	previous_state = current_state
	current_state = new_state


func _can_air_dash() -> bool:
	return not has_air_dashed and air_dash_cooldown_timer <= 0.0


func _get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


# func _update_animations() -> void:
#     match current_state:
#         State.IDLE:
#             animation_player.play("idle")
#         State.RUN:
#             animation_player.play("run")
#             animation_player.speed_scale = _get_horizontal_speed() / walk_speed
#         State.SPRINT:
#             animation_player.play("sprint")
#             animation_player.speed_scale = _get_horizontal_speed() / sprint_speed
#         State.JUMP:
#             animation_player.play("jump_up")
#         State.DOUBLE_JUMP:
#             animation_player.play("double_jump")
#         State.TRIPLE_JUMP:
#             animation_player.play("triple_jump")
#         State.LONG_JUMP:
#             animation_player.play("long_jump")
#         State.FALL:
#             animation_player.play("fall")
#         State.WALL_SLIDE:
#             animation_player.play("wall_slide")
#         State.WALL_JUMP:
#             animation_player.play("wall_jump")
#         State.AIR_DASH:
#             animation_player.play("air_dash")
#         State.GROUND_POUND:
#             if ground_pound_timer > 0.0:
#                 animation_player.play("ground_pound_hang")
#             else:
#                 animation_player.play("ground_pound_fall")
#         State.GROUND_POUND_LAND:
#             animation_player.play("ground_pound_land")
#         State.DIVE:
#             animation_player.play("dive")
#         State.SLIDE:
#             animation_player.play("slide")
#         State.CROUCH:
#             if move_direction.length() > input_dead_zone:
#                 animation_player.play("crouch_walk")
#             else:
#                 animation_player.play("crouch_idle")
