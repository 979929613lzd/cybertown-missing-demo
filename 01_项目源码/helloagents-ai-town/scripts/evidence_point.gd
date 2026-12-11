extends Area2D

@export var evidence_id: String
@export var object_name: String

@onready var marker: PanelContainer = $Marker

func _ready() -> void:
	$Marker/Title.text = object_name
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		body.call("add_interaction_target", self)

func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		body.call("remove_interaction_target", self)

func get_interaction_hint() -> String:
	return "查看 · " + object_name

func set_interaction_highlight(active: bool) -> void:
	marker.modulate = Color("85ffe2") if active else Color.WHITE

func interact() -> void:
	get_tree().call_group("investigation", "inspect", evidence_id)
