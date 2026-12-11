extends Control

signal close_requested

const Evidence = preload("res://scripts/case_evidence.gd")
const Dialogue = preload("res://scripts/case_dialogue.gd")
const Verifications = preload("res://scripts/case_verifications.gd")

var rule_id := ""
var session: Dialogue
var revision := -1
var selected_sources: Array[String] = []
var choice := ""

@onready var title: Label = %VerificationTitle
@onready var question: Label = %VerificationQuestion
@onready var status: Label = %VerificationStatus
@onready var work_area: HBoxContainer = %WorkArea
@onready var slots: VBoxContainer = %Slots
@onready var choices: VBoxContainer = %Choices
@onready var records: ItemList = %SourceList
@onready var source_preview: Label = %SourcePreview
@onready var add_button: Button = %AddSource
@onready var submit_button: Button = %SubmitVerification
@onready var close_button: Button = %CloseVerification


func _ready() -> void:
	records.item_selected.connect(_preview_source)
	add_button.pressed.connect(_add_source)
	submit_button.pressed.connect(_submit)
	close_button.pressed.connect(func(): close_requested.emit())


func open_panel(id: String, current_session: Dialogue) -> void:
	rule_id = id
	session = current_session
	revision = session.presentation_revision if session != null else -1
	selected_sources.clear()
	choice = ""
	var rule: Dictionary = Verifications.RULES[id]
	title.text = rule["title"]
	show()
	close_button.grab_focus()

	if CaseState.has_verification(id):
		_show_result()
		return

	var problem := CaseState.verification_problem(id, session, revision)
	work_area.visible = problem.is_empty()
	submit_button.visible = work_area.visible
	if not work_area.visible:
		question.text = rule["direction"]
		status.text = problem
		return

	question.text = rule["question"]
	status.text = "从案卷选择 %d 份依据，再选择一种解释。" % rule["sources"].size()
	records.clear()
	for evidence_id in Evidence.EVIDENCE:
		if CaseState.has_evidence(evidence_id):
			var index := records.add_item(Evidence.EVIDENCE[evidence_id]["title"])
			records.set_item_metadata(index, evidence_id)
	for testimony_id in Dialogue.TESTIMONIES:
		if CaseState.has_testimony(testimony_id):
			var index := records.add_item(Dialogue.TESTIMONIES[testimony_id]["npc"] + "的证词")
			records.set_item_metadata(index, testimony_id)
	source_preview.text = "选择一份材料查看原文。"
	add_button.disabled = true
	_render_slots()
	_render_choices(rule["choices"])
	records.grab_focus()


func close_panel() -> void:
	hide()
	session = null


func _render_slots() -> void:
	for slot in slots.get_children():
		slots.remove_child(slot)
		slot.queue_free()
	for index in Verifications.RULES[rule_id]["sources"].size():
		if index >= selected_sources.size():
			var empty := Label.new()
			empty.text = "%d. 尚未选择" % (index + 1)
			slots.add_child(empty)
			continue
		var filled := Button.new()
		filled.alignment = HORIZONTAL_ALIGNMENT_LEFT
		filled.text = "%d. %s　×" % [index + 1, _source_title(selected_sources[index])]
		filled.pressed.connect(_remove_source.bind(index))
		slots.add_child(filled)


func _render_choices(options: Dictionary) -> void:
	for row in choices.get_children():
		choices.remove_child(row)
		row.queue_free()
	var group := ButtonGroup.new()
	for id in options:
		var row := HBoxContainer.new()
		var select := CheckBox.new()
		select.button_group = group
		select.pressed.connect(_select_choice.bind(id))
		row.add_child(select)
		var label := Label.new()
		label.text = options[id]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.gui_input.connect(_click_choice.bind(select, id))
		row.add_child(label)
		choices.add_child(row)


func _click_choice(event: InputEvent, button: CheckBox, id: String) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		button.button_pressed = true
		button.grab_focus()
		_select_choice(id)


func _select_choice(id: String) -> void:
	choice = id


func _source_title(id: String) -> String:
	if Evidence.EVIDENCE.has(id):
		return Evidence.EVIDENCE[id]["title"]
	return Dialogue.TESTIMONIES[id]["npc"] + "的证词"


func _preview_source(index: int) -> void:
	var id: String = records.get_item_metadata(index)
	var entry: Dictionary = Evidence.EVIDENCE.get(id, Dialogue.TESTIMONIES.get(id, {}))
	source_preview.text = _source_title(id) + "\n\n" + entry["body"]
	add_button.disabled = selected_sources.has(id) or selected_sources.size() == Verifications.RULES[rule_id]["sources"].size()
	%SourceScroll.set_deferred("scroll_vertical", 0)


func _add_source() -> void:
	var marked := records.get_selected_items()
	if marked.is_empty() or add_button.disabled:
		return
	var id: String = records.get_item_metadata(marked[0])
	selected_sources.append(id)
	_render_slots()
	_preview_source(marked[0])
	records.grab_focus()


func _remove_source(index: int) -> void:
	selected_sources.remove_at(index)
	_render_slots()
	var marked := records.get_selected_items()
	if not marked.is_empty():
		_preview_source(marked[0])
	records.grab_focus()


func _submit() -> void:
	var problem := CaseState.verification_problem(rule_id, session, revision)
	if not problem.is_empty():
		status.text = problem
		return
	var rule: Dictionary = Verifications.RULES[rule_id]
	if selected_sources.size() < rule["sources"].size() or choice.is_empty():
		status.text = "请选满依据，再选择一种解释。"
		return
	match CaseState.record_verification(rule_id, session, revision, selected_sources, choice):
		CaseState.Result.SAVED, CaseState.Result.UNCHANGED:
			_show_result()
		CaseState.Result.SAVE_FAILED:
			status.text = "保存失败，核验尚未记入案卷。可重新提交。"
		_:
			status.text = "这组材料还不能同时支持这个解释。\n" + rule["hint"]


func _show_result() -> void:
	question.text = Verifications.RULES[rule_id]["finding"]
	status.text = "已核验 · 可从案卷复读结论和依据。"
	work_area.hide()
	submit_button.hide()
	close_button.grab_focus()
