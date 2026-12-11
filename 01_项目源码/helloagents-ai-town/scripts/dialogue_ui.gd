extends CanvasLayer

const Evidence = preload("res://scripts/case_evidence.gd")
const Dialogue = preload("res://scripts/case_dialogue.gd")
const Verifications = preload("res://scripts/case_verifications.gd")
const TESTIMONY_HINT := "选择证词话题，读完后点击「记入案卷」。"
const RESPONSE_FIELDS := [
	"case_id", "case_instance_id", "npc_id", "dialogue_id", "request_id",
	"context_revision", "content_version", "status", "intent_ids", "reason_code"
]
const FALLBACK_HINT := "自由问答暂不可用。可重试，或选择上方固定话题。"

var session: Dialogue
var pending_request: Dictionary = {}
var deadline_msec := 0

@onready var npc_name_label: Label = %NPCName
@onready var npc_title_label: Label = %NPCTitle
@onready var transcript: RichTextLabel = %DialogueText
@onready var topics: HBoxContainer = %Topics
@onready var collect_button: Button = %Collect
@onready var collect_note: Label = %CollectNote
@onready var shown_label: Label = %ShownRecord
@onready var present_button: Button = %Present
@onready var withdraw_button: Button = %Withdraw
@onready var verify_button: Button = %Verify
@onready var free_question: HBoxContainer = %FreeQuestion
@onready var question_input: LineEdit = %Question
@onready var send_button: Button = %SendQuestion
@onready var cancel_button: Button = %CancelQuestion
@onready var slow_reply: Timer = %SlowReply
@onready var reply_deadline: Timer = %ReplyDeadline


func _ready() -> void:
	add_to_group("dialogue_system")
	APIClient.case_chat_completed.connect(_receive_case_reply)
	CaseState.progress_changed.connect(func():
		if not CaseState.is_investigating():
			_cancel_free_question()
	)
	send_button.pressed.connect(_send_free_question)
	question_input.text_submitted.connect(func(_text: String): _send_free_question())
	question_input.text_changed.connect(func(_text: String): _refresh_question_controls())
	cancel_button.pressed.connect(func():
		_cancel_free_question()
		collect_note.text = "已取消等待。可重试，或选择上方固定话题。"
		question_input.grab_focus()
	)
	slow_reply.timeout.connect(func():
		collect_note.text = "还在等待回复。也可以直接选择上方固定话题。"
	)
	reply_deadline.timeout.connect(_reply_timed_out)
	%CloseDialogue.pressed.connect(hide_dialogue)
	collect_button.pressed.connect(_collect_testimony)
	present_button.pressed.connect(func():
		get_tree().call_group("investigation", "open_evidence_picker")
	)
	withdraw_button.pressed.connect(present_evidence.bind(""))
	verify_button.pressed.connect(func():
		get_tree().call_group("investigation", "open_verification", Verifications.PREVIEW, session)
	)


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	var investigation = get_tree().get_first_node_in_group("investigation")
	if (investigation and investigation.has_case_modal()) or is_composing_text():
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		hide_dialogue()
	elif event.keycode == KEY_TAB and event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed and question_input.has_focus():
		var first_topic := topics.get_child(0) as Control
		if first_topic != null:
			get_viewport().set_input_as_handled()
			first_topic.grab_focus()


func set_modal_covered(covered: bool) -> void:
	%Panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if covered else Control.FOCUS_BEHAVIOR_INHERITED
	%Panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if covered else Control.MOUSE_BEHAVIOR_INHERITED


func focus_question() -> void:
	if free_question.is_visible_in_tree():
		question_input.grab_focus()
	elif visible:
		%CloseDialogue.grab_focus()


func is_composing_text() -> bool:
	if not visible:
		return false
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit and focus.has_ime_text()


func start_dialogue(npc_name: String) -> void:
	if visible:
		return
	if CaseState.has_case() and not CaseState.is_investigating():
		_show_recap(npc_name)
		return
	session = CaseState.open_dialogue(npc_name)
	if session == null:
		return

	get_tree().call_group("player", "set_interacting", true)
	var npc := _current_npc()
	if npc != null:
		npc.call("set_interacting", true)

	npc_name_label.text = npc_name
	npc_title_label.text = Config.NPC_TITLES.get(npc_name, "")
	transcript.clear()
	transcript.add_text("可以直接向%s提问，也可以选择固定话题。" % npc_name)
	collect_button.hide()
	collect_note.text = "离线模式。可选择上方固定话题完成调查。" if Config.api_offline else TESTIMONY_HINT
	visible = true
	topics.show()
	free_question.show()
	question_input.clear()
	_refresh_question_controls()
	present_button.show()
	_update_presentation()
	question_input.grab_focus()


func hide_dialogue() -> void:
	if not visible:
		return
	_cancel_free_question()
	if session != null:
		var npc := _current_npc()
		if npc != null:
			npc.call("set_interacting", false)
		CaseState.close_dialogue(session)
		session = null
	visible = false
	get_tree().call_group("player", "set_interacting", false)


func _show_recap(npc_name: String) -> void:
	get_tree().call_group("player", "set_interacting", true)
	npc_name_label.text = npc_name
	npc_title_label.text = Config.NPC_TITLES.get(npc_name, "")
	transcript.clear()
	transcript.add_text(CaseState.npc_recap(npc_name))
	collect_button.hide()
	collect_note.text = ""
	topics.hide()
	free_question.hide()
	present_button.hide()
	withdraw_button.hide()
	verify_button.hide()
	shown_label.text = ""
	show()
	%CloseDialogue.grab_focus()


func present_evidence(id: String) -> void:
	if CaseState.present_evidence(session, id):
		if not pending_request.is_empty() and session.presentation_revision != pending_request["context_revision"]:
			_cancel_free_question()
			collect_note.text = "出示内容已更改，可以重新提问。"
		_update_presentation()
		question_input.grab_focus()


func _update_presentation() -> void:
	var shown := session.shown_evidence
	present_button.text = "出示物证" if shown.is_empty() else "更换物证"
	withdraw_button.visible = not shown.is_empty()
	verify_button.visible = session.npc_name == "张三" and shown == "E03"
	if shown.is_empty():
		shown_label.text = ""
	else:
		shown_label.text = "%s：我看到「%s」了。" % [session.npc_name, Evidence.EVIDENCE[shown]["title"]]

	for child in topics.get_children():
		topics.remove_child(child)
		child.queue_free()
	for id in Dialogue.TOPICS[session.npc_name]:
		_add_topic(id, Dialogue.TOPICS[session.npc_name][id]["label"])
	var follow_up := session.shown_record_topic()
	if not follow_up.is_empty():
		_add_topic("ASK_SHOWN_RECORD", follow_up["label"])


func _add_topic(id: String, label: String) -> void:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size.y = 35
	button.pressed.connect(_ask_topic.bind(id, label))
	topics.add_child(button)


func _ask_topic(id: String, label: String) -> void:
	if not CaseState.is_current_dialogue(session):
		return
	_cancel_free_question()
	collect_button.hide()
	collect_note.text = TESTIMONY_HINT
	_display_answer(session.ask(id), label)
	question_input.grab_focus()


func _send_free_question() -> void:
	if not CaseState.is_current_dialogue(session) or not pending_request.is_empty() or is_composing_text():
		return
	var question := question_input.text.strip_edges()
	if question.is_empty():
		return
	question_input.grab_focus()
	session.discard_pending_testimony()
	collect_button.hide()
	pending_request = session.make_request(question)
	deadline_msec = Time.get_ticks_msec() + 8000
	if not APIClient.send_case_chat(pending_request):
		_cancel_free_question()
		collect_note.text = FALLBACK_HINT
		return
	collect_note.text = "正在等待回复…"
	slow_reply.start()
	reply_deadline.start()
	_refresh_question_controls()


func _receive_case_reply(request_id: String, response: Dictionary) -> void:
	if pending_request.is_empty() or request_id != pending_request["request_id"]:
		return
	if not visible or not CaseState.is_current_dialogue(session) or session.presentation_revision != pending_request["context_revision"]:
		_cancel_free_question()
		return
	if Time.get_ticks_msec() >= deadline_msec:
		_reply_timed_out()
		return
	var request := pending_request
	_cancel_free_question()
	if not _valid_response(response, request):
		collect_note.text = FALLBACK_HINT
		return
	if response["status"] == "fallback":
		collect_note.text = "等待超时。可重试，或选择上方固定话题。" if response["reason_code"] == "MODEL_TIMEOUT" else FALLBACK_HINT
		return
	if question_input.text.strip_edges() == request["message"]:
		question_input.clear()
		_refresh_question_controls()
	collect_note.text = TESTIMONY_HINT
	if response["status"] == "clarify":
		_display_answer({"body": "你想问哪件事？可以说得具体一点。"}, request["message"])
		return
	var ids: Array = response["intent_ids"]
	_display_answer(session.ask_topics(ids), request["message"])


func _valid_response(response: Dictionary, request: Dictionary) -> bool:
	if response.size() != RESPONSE_FIELDS.size():
		return false
	for field in RESPONSE_FIELDS:
		if not response.has(field) or (request.has(field) and response[field] != request[field]):
			return false
	var ids: Variant = response["intent_ids"]
	if not ids is Array or not response["reason_code"] is String:
		return false
	if response["status"] in ["clarify", "fallback"]:
		return ids.is_empty()
	if response["status"] != "ok" or ids.is_empty() or ids.size() > 2:
		return false
	for id in ids:
		if not id is String or not session.allows_intent(id) or ids.count(id) > 1:
			return false
	return "BOUNDARY" not in ids or ids.size() == 1


func _reply_timed_out() -> void:
	if pending_request.is_empty():
		return
	_cancel_free_question()
	collect_note.text = "等待超时。可重试，或选择上方固定话题。"


func _cancel_free_question() -> void:
	if not pending_request.is_empty():
		pending_request = {}
		APIClient.cancel_case_chat()
	slow_reply.stop()
	reply_deadline.stop()
	_refresh_question_controls()


func _refresh_question_controls() -> void:
	cancel_button.visible = not pending_request.is_empty()
	send_button.disabled = cancel_button.visible or question_input.text.strip_edges().is_empty()


func _display_answer(reply: Dictionary, label: String) -> void:
	if reply.is_empty():
		return
	transcript.add_text("\n\n你：%s\n%s：%s" % [label, session.npc_name, reply["body"]])
	transcript.scroll_to_line(transcript.get_line_count() - 1)
	if reply.has("turn"):
		session.mark_reply_displayed(reply["turn"])
	if not session.pending_testimony.is_empty():
		if CaseState.has_testimony(session.pending_testimony):
			collect_note.text = "这份证词已记入案卷。"
		else:
			collect_button.text = "记入案卷"
			collect_note.text = "点击「记入案卷」，将这份证词计入调查进度。"
			collect_button.show()


func _collect_testimony() -> void:
	if not CaseState.is_current_dialogue(session) or not collect_button.visible:
		return
	var id := session.pending_testimony
	var result := CaseState.record_testimony(session, session.turn)
	match result:
		CaseState.Result.SAVED:
			collect_note.text = "已记入案卷 · " + Dialogue.TESTIMONIES[id]["recorded"]
			collect_button.hide()
		CaseState.Result.UNCHANGED:
			collect_note.text = "这份证词已记入案卷。"
			collect_button.hide()
		CaseState.Result.SAVE_FAILED:
			collect_note.text = "保存失败，证词尚未记入案卷。"
			collect_button.text = "重试收录"
		_:
			collect_note.text = "这条回答已过期，可以重新问询。"
			collect_button.hide()
	if not collect_button.visible:
		question_input.grab_focus()


func _current_npc() -> Node:
	for npc in get_tree().get_nodes_in_group("npcs"):
		if npc.npc_name == session.npc_name:
			return npc
	return null
