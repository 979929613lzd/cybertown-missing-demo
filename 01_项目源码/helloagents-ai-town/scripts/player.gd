# 玩家控制脚本
extends CharacterBody2D

# 移动速度
@export var speed: float = 200.0

var nearby_targets: Array[Node2D] = []
var interaction_target: Node2D

# 交互状态 (交互时禁用移动)
var is_interacting: bool = false

# 节点引用
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var camera: Camera2D = $Camera2D
@onready var interaction_prompt: Label = $InteractionPrompt

# 音效引用 ⭐ 
@onready var interact_sound: AudioStreamPlayer = null  # 交互音效
@onready var running_sound: AudioStreamPlayer = null  # 走路音效

# 走路音效状态 ⭐ 
var is_playing_running_sound: bool = false

func _ready():
	# 添加到player组 (重要!NPC需要通过这个组来识别玩家)
	add_to_group("player")

	if DisplayServer.get_name() != "headless":
		interact_sound = get_node_or_null("InteractSound")
		running_sound = get_node_or_null("RunningSound")

	Config.log_info("玩家初始化完成")
	# 启用相机
	camera.enabled = true
	# 播放默认动画
	if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation("idle"):
		animated_sprite.play("idle")

func _physics_process(_delta: float):
	# 如果正在交互,禁用移动
	if is_interacting:
		velocity = Vector2.ZERO
		# 播放idle动画
		if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation("idle"):
			animated_sprite.play("idle")
		# 停止走路音效 ⭐ 
		stop_running_sound()
		return

	# 获取输入方向
	var input_direction = Input.get_vector("move_left", "move_right", "move_up", "move_down")

	# 设置速度
	velocity = input_direction * speed

	# 移动
	move_and_slide()

	# 更新动画和朝向
	update_animation(input_direction)

	# 更新走路音效 ⭐ 
	update_running_sound(input_direction)
	_refresh_interaction_target()

func update_animation(direction: Vector2):
	"""更新角色动画 (支持4方向)"""
	if animated_sprite.sprite_frames == null:
		return

	# 根据移动方向播放动画
	if direction.length() > 0:
		# 移动中 - 判断主要方向
		if abs(direction.x) > abs(direction.y):
			# 左右移动
			if direction.x > 0:
				# 向右
				if animated_sprite.sprite_frames.has_animation("walk_right"):
					animated_sprite.play("walk_right")
					animated_sprite.flip_h = false
				elif animated_sprite.sprite_frames.has_animation("walk"):
					animated_sprite.play("walk")
					animated_sprite.flip_h = false
			else:
				# 向左
				if animated_sprite.sprite_frames.has_animation("walk_left"):
					animated_sprite.play("walk_left")
					animated_sprite.flip_h = false
				elif animated_sprite.sprite_frames.has_animation("walk"):
					animated_sprite.play("walk")
					animated_sprite.flip_h = true
		else:
			# 上下移动
			if direction.y > 0:
				# 向下
				if animated_sprite.sprite_frames.has_animation("walk_down"):
					animated_sprite.play("walk_down")
				elif animated_sprite.sprite_frames.has_animation("walk"):
					animated_sprite.play("walk")
			else:
				# 向上
				if animated_sprite.sprite_frames.has_animation("walk_up"):
					animated_sprite.play("walk_up")
				elif animated_sprite.sprite_frames.has_animation("walk"):
					animated_sprite.play("walk")
	else:
		# 静止
		if animated_sprite.sprite_frames.has_animation("idle"):
			animated_sprite.play("idle")

func _unhandled_key_input(event: InputEvent) -> void:
	if is_interacting or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode != KEY_E and event.keycode != KEY_E:
		return

	_refresh_interaction_target()
	if not is_instance_valid(interaction_target):
		return

	get_viewport().set_input_as_handled()
	if interact_sound:
		interact_sound.play()
	interaction_target.call("interact")

func add_interaction_target(target: Node2D) -> void:
	if not nearby_targets.has(target):
		nearby_targets.append(target)

func remove_interaction_target(target: Node2D) -> void:
	nearby_targets.erase(target)

func _refresh_interaction_target() -> void:
	var closest: Node2D
	var closest_distance: float = INF
	if not is_interacting:
		for target in nearby_targets:
			if not is_instance_valid(target) or not target.is_inside_tree():
				continue
			var distance := global_position.distance_squared_to(target.global_position)
			if closest == null or distance < closest_distance or (
				distance == closest_distance and String(target.name) < String(closest.name)
			):
				closest = target
				closest_distance = distance

	if interaction_target != closest:
		if is_instance_valid(interaction_target):
			interaction_target.call("set_interaction_highlight", false)
		interaction_target = closest
		if closest != null:
			closest.call("set_interaction_highlight", true)
			interaction_prompt.text = "E  " + String(closest.call("get_interaction_hint"))

	interaction_prompt.visible = closest != null
	if closest != null:
		interaction_prompt.global_position = closest.global_position - Vector2(interaction_prompt.size.x / 2.0, 94.0)

func set_interacting(interacting: bool):
	"""设置交互状态"""
	is_interacting = interacting
	if interacting:
		print("[INFO] 🔒 玩家进入交互状态,移动已禁用")
		# 停止走路音效 ⭐ 
		stop_running_sound()
	else:
		print("[INFO] 🔓 玩家退出交互状态,移动已启用")
	_refresh_interaction_target()

# ⭐ 更新走路音效
func update_running_sound(direction: Vector2):
	"""更新走路音效"""
	if running_sound == null:
		return

	# 如果正在移动
	if direction.length() > 0:
		# 如果音效还没播放,开始播放
		if not is_playing_running_sound:
			running_sound.play()
			is_playing_running_sound = true
			print("[INFO] 🎵 开始播放走路音效")
	else:
		# 如果停止移动,停止音效
		stop_running_sound()

# ⭐ 停止走路音效
func stop_running_sound():
	"""停止走路音效"""
	if running_sound and is_playing_running_sound:
		running_sound.stop()
		is_playing_running_sound = false
		print("[INFO] 🔇 停止走路音效")
