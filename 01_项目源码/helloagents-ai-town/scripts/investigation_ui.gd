extends CanvasLayer

const Evidence = preload("res://scripts/case_evidence.gd")
const Dialogue = preload("res://scripts/case_dialogue.gd")
const Verifications = preload("res://scripts/case_verifications.gd")

var current_evidence := ""
var previous_focus: Control
var before_verification_focus: Control

@onready var player = $"../Player"
@onready var dialogue = $"../DialogueUI"
@onready var journal = $Journal
@onready var verification = $VerificationPanel
@onready var hud: Control = %InvestigationHUD
@onready var objective: Label = %Objective
@onready var progress: Label = %EvidenceProgress
@onready var overlay: Control = %InvestigationOverlay
@onready var card: PanelContainer = %Card
@onready var card_scroll: ScrollContainer = %CardScroll
@onready var heading: Label = %CardHeading
@onready var title: Label = %CardTitle
@onready var body_scroll: ScrollContainer = %BodyScroll
@onready var body: Label = %CardBody
@onready var status: Label = %CardStatus
@onready var screen_tabs: HBoxContainer = %ScreenTabs
@onready var review_button: Button = %ReviewButton
@onready var sync_button: Button = %SyncButton
@onready var start_button: Button = %StartButton
@onready var close_button: Button = %CloseButton
@onready var retry_button: Button = %RetryButton
@onready var exit_button: Button = %ExitButton
@onready var review = %ReviewPanel


func _ready() -> void:
	add_to_group("investigation")
	CaseState.progress_changed.connect(_update_hud)
	start_button.pressed.connect(_start_investigation)
	close_button.pressed.connect(_close_record)
	review_button.pressed.connect(_show_screen_review)
	sync_button.pressed.connect(_show_record)
	retry_button.pressed.connect(_show_record)
	exit_button.pressed.connect(func(): get_tree().quit())
	%OpenJournal.pressed.connect(_open_journal)
	journal.close_requested.connect(_close_journal)
	journal.present_requested.connect(_present_from_journal)
	journal.verification_requested.connect(open_verification)
	verification.close_requested.connect(_close_verification)
	review.continue_requested.connect(_close_record)
	review.phase_changed.connect(_show_screen_review)
	review.confirmation_changed.connect(_set_confirmation)
	overlay.resized.connect(_fit_card)
	card.minimum_size_changed.connect(_fit_card)
	_fit_card()

	if CaseState.has_case():
		_show_office()
		if CaseState.is_treatment_pending():
			inspect("E04")
		return

	player.set_interacting(true)
	if CaseState.load_problem.is_empty():
		start_button.grab_focus()
	else:
		heading.text = "调查 / 读取进度"
		title.text = "无法继续上次调查"
		body.text = CaseState.load_problem + "\n\n确认新建会保留原有内容，调查从头开始。也可以返回桌面。"
		status.text = ""
		start_button.text = "确认新建并开始"
		exit_button.show()
		exit_button.grab_focus()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if dialogue.call("is_composing_text"):
		return

	var is_tab: bool = event.keycode == KEY_TAB and not event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed
	if verification.visible:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_close_verification()
	elif journal.visible:
		if is_tab or event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if is_tab or not journal.back_to_record():
				_close_journal()
	elif overlay.visible and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not review.visible or not review.back_to_review():
			_close_record()
	elif not overlay.visible and is_tab:
		get_viewport().set_input_as_handled()
		_open_journal()


func has_case_modal() -> bool:
	return journal.visible or verification.visible or overlay.visible


func open_evidence_picker() -> void:
	if dialogue.visible:
		_open_journal(true)


func _open_journal(selecting := false) -> void:
	if has_case_modal() or not CaseState.has_case():
		return
	previous_focus = get_viewport().gui_get_focus_owner()
	player.set_interacting(true)
	journal.show_journal(dialogue.session.npc_name if dialogue.session != null else "", selecting)
	_apply_modal_input()


func _present_from_journal(id: String) -> void:
	if dialogue.visible:
		_close_journal()
		dialogue.present_evidence(id)


func open_verification(id: String, session: Dialogue = null) -> void:
	if not CaseState.is_investigating() or verification.visible or overlay.visible or not Verifications.RULES.has(id):
		return
	if id == Verifications.HANDOFF and not journal.visible:
		return
	if id == Verifications.PREVIEW and (not dialogue.visible or session != dialogue.session):
		return
	before_verification_focus = get_viewport().gui_get_focus_owner()
	verification.open_panel(id, session)
	_apply_modal_input()


func _close_verification() -> void:
	verification.close_panel()
	_apply_modal_input()
	if journal.visible:
		journal.refresh()
	if is_instance_valid(before_verification_focus) and before_verification_focus.is_visible_in_tree():
		before_verification_focus.grab_focus()
	elif journal.visible:
		journal.records.grab_focus()
	elif dialogue.visible:
		dialogue.focus_question()
	before_verification_focus = null


func _close_journal() -> void:
	journal.hide()
	_apply_modal_input()
	if not dialogue.visible:
		player.set_interacting(false)
	if is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree():
		previous_focus.grab_focus()
	elif dialogue.visible:
		dialogue.focus_question()
	previous_focus = null


func _apply_modal_input() -> void:
	var covered := has_case_modal()
	dialogue.set_modal_covered(covered)
	hud.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if covered else Control.FOCUS_BEHAVIOR_INHERITED
	hud.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if covered else Control.MOUSE_BEHAVIOR_INHERITED
	journal.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if verification.visible else Control.FOCUS_BEHAVIOR_INHERITED
	journal.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if verification.visible else Control.MOUSE_BEHAVIOR_INHERITED


func _start_investigation() -> void:
	var result := CaseState.start_investigation(not CaseState.load_problem.is_empty())
	if result == CaseState.Result.SAVED:
		_show_office()
	else:
		status.text = "保存失败，未开始调查。请确认存档目录可写后重试。"


func _show_office() -> void:
	start_button.hide()
	exit_button.hide()
	close_button.show()
	_update_hud()
	hud.show()
	overlay.hide()
	_apply_modal_input()
	player.set_interacting(false)


func inspect(evidence_id: String) -> void:
	if not CaseState.has_case() or has_case_modal() or not Evidence.EVIDENCE.has(evidence_id):
		return

	current_evidence = evidence_id
	player.set_interacting(true)
	overlay.show()
	_apply_modal_input()
	screen_tabs.visible = evidence_id == "E04"
	if screen_tabs.visible:
		_show_screen_review()
	else:
		_show_record()
		close_button.grab_focus()


func _show_screen_review() -> void:
	review_button.text = "复盘"
	if CaseState.is_treatment_pending():
		review_button.text = "方案"
	elif CaseState.is_closed():
		review_button.text = "结案回顾"
	review_button.set_pressed_no_signal(true)
	sync_button.set_pressed_no_signal(false)
	retry_button.hide()
	heading.text = "会议屏幕  /  " + review_button.text
	title.hide()
	body_scroll.hide()
	status.text = ""
	review.open()
	card_scroll.set_deferred("scroll_vertical", 0)


func _set_confirmation(active: bool) -> void:
	screen_tabs.visible = not active
	close_button.visible = not active
	status.visible = not active
	card_scroll.set_deferred("scroll_vertical", 0)


func _fit_card() -> void:
	var available := (overlay.size - Vector2(32, 24)).max(Vector2.ONE)
	var preferred := card.get_combined_minimum_size()
	if preferred.y > available.y:
		preferred.x += card_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	card_scroll.custom_minimum_size = preferred.min(available)


func _show_record() -> void:
	review.hide()
	status.show()
	title.show()
	body_scroll.show()
	retry_button.hide()
	card_scroll.set_deferred("scroll_vertical", 0)
	var record: Dictionary = Evidence.EVIDENCE[current_evidence]
	heading.text = "物证  /  " + String(record["source"])
	body_scroll.set_deferred("scroll_vertical", 0)
	if screen_tabs.visible:
		review_button.set_pressed_no_signal(false)
		sync_button.set_pressed_no_signal(true)

	if not CaseState.is_investigating() and not CaseState.has_evidence(current_evidence):
		title.text = "调查记录已封存"
		body.text = "此物证未收入本局案卷。"
		status.text = ""
		return
	title.text = record["title"]
	body.text = record["body"]
	if not CaseState.is_investigating():
		status.text = "已封存 · 案卷原文"
		return

	var result := CaseState.record_evidence(current_evidence)
	retry_button.visible = result == CaseState.Result.SAVE_FAILED
	match result:
		CaseState.Result.SAVED:
			status.text = "已记入案卷 · " + String(record["title"])
		CaseState.Result.UNCHANGED:
			status.text = "已记入案卷，可随时复查。"
		CaseState.Result.SAVE_FAILED:
			status.text = "保存失败，尚未记入案卷。"
		_:
			status.text = "当前无法记入案卷。"


func _close_record() -> void:
	if not CaseState.has_case():
		return
	current_evidence = ""
	overlay.hide()
	_apply_modal_input()
	player.set_interacting(false)


func _update_hud() -> void:
	progress.text = "物证 %d/%d · 证词 %d/%d · 核验 %d/%d" % [
		CaseState.evidence_count(), Evidence.EVIDENCE.size(),
		CaseState.testimony_count(), Dialogue.TESTIMONIES.size(),
		CaseState.verification_count(), Verifications.RULES.size()
	]
	objective.text = CaseState.investigation_objective()
