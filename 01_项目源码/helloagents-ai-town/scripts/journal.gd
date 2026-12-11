extends Control

signal close_requested
signal present_requested(id: String)
signal verification_requested(id: String)

const Evidence = preload("res://scripts/case_evidence.gd")
const Dialogue = preload("res://scripts/case_dialogue.gd")
const Verifications = preload("res://scripts/case_verifications.gd")
const Review = preload("res://scripts/case_review.gd")

enum Category { OVERVIEW, EVIDENCE, TESTIMONY, VERIFICATION }

var picker := false
var speaker := ""
var regular_category := Category.OVERVIEW
var selected_by_category: Dictionary = {}
var active_id := ""
var history: Array[String] = []

@onready var tabs: TabBar = %JournalTabs
@onready var overview: Label = %JournalOverview
@onready var materials: HBoxContainer = %Materials
@onready var records: ItemList = %EvidenceList
@onready var detail_title: Label = %RecordTitle
@onready var detail_source: Label = %RecordSource
@onready var detail_body: Label = %RecordBody
@onready var detail_scroll: ScrollContainer = %DetailScroll
@onready var related_links: HFlowContainer = %RelatedLinks
@onready var previous: Button = %PreviousRecord
@onready var action: Button = %RecordAction
@onready var close_button: Button = %CloseJournal


func _ready() -> void:
	for category_name in ["调查进度", "物证", "证词", "核验"]:
		tabs.add_tab(category_name)
	tabs.tab_changed.connect(_change_category)
	records.item_selected.connect(_select_record)
	previous.pressed.connect(back_to_record)
	action.pressed.connect(_use_record)
	close_button.pressed.connect(func(): close_requested.emit())


func show_journal(npc_name := "", selecting := false) -> void:
	picker = selecting
	speaker = npc_name
	history.clear()
	%Title.text = "选择要出示的物证" if picker else "调查案卷"
	for index in tabs.tab_count:
		tabs.set_tab_disabled(index, picker and index != Category.EVIDENCE)
	show()
	_show_category(Category.EVIDENCE if picker else regular_category)


func refresh() -> void:
	_fill_category(tabs.current_tab)


func _show_category(category: int) -> void:
	tabs.set_block_signals(true)
	tabs.current_tab = category
	tabs.set_block_signals(false)
	_fill_category(category)
	_focus_content()


func _change_category(category: int) -> void:
	history.clear()
	if not picker:
		regular_category = category
	_fill_category(category)
	_focus_content()


func _focus_content() -> void:
	if materials.visible and records.item_count > 0:
		records.grab_focus()
	else:
		tabs.grab_focus()


func _fill_category(category: int, preferred := "") -> void:
	if not picker:
		regular_category = category
	overview.visible = category == Category.OVERVIEW
	materials.visible = not overview.visible
	if overview.visible:
		overview.text = "%s\n\n物证  %d / 4　　证词  %d / 3　　核验  %d / 2\n\n打开各分类复查原文和核验结果。" % [
			CaseState.investigation_objective(), CaseState.evidence_count(),
			CaseState.testimony_count(), CaseState.verification_count()
		]
		if CaseState.is_closed():
			var recap := CaseState.review_recap()
			overview.text += "\n\n" + Review.ending_title(recap["ending"])
			for person in recap["settlement"]:
				var entry: Dictionary = recap["settlement"][person]
				overview.text += "\n%s　关系 %d（调查 %+d，处置 %+d）" % [
					person, entry["value"], entry["investigation"], entry["treatment"]
				]
			overview.text += "\n在会议屏幕查看结案回顾。"
		elif CaseState.is_investigating():
			var preview := CaseState.review_preview()
			if preview["missing"].is_empty():
				overview.text += "\n\n基础物证齐备，可到会议屏幕复核或封存。"
			else:
				overview.text += "\n\n封存前还需取得：" + "、".join(preview["missing"])
			if not CaseState.review_draft().is_empty():
				overview.text += "\n复盘草稿已保存。"
		return

	records.clear()
	var entries := _category_entries(category)
	var preferred_id: String = selected_by_category.get(category, "") if preferred.is_empty() else preferred
	var selection := 0
	for id in entries:
		if picker and not CaseState.has_evidence(id):
			continue
		var index := records.add_item(_row_label(id, category))
		records.set_item_metadata(index, id)
		if id == preferred_id:
			selection = index

	if records.item_count > 0:
		records.select(selection)
		_show_record(records.get_item_metadata(selection))
	else:
		active_id = ""
		_clear_details()
		detail_title.text = "还没有可出示的物证"
		detail_body.text = "先到办公室调查物件，再把记录拿给当事人看。"


func _category_entries(category: int) -> Dictionary:
	match category:
		Category.EVIDENCE:
			return Evidence.EVIDENCE
		Category.TESTIMONY:
			return Dialogue.TESTIMONIES
		Category.VERIFICATION:
			return Verifications.RULES
	return {}


func _row_label(id: String, category: int) -> String:
	match category:
		Category.EVIDENCE:
			var entry: Dictionary = Evidence.EVIDENCE[id]
			if CaseState.has_evidence(id):
				return "已取得 · " + entry["title"]
			return "待调查 · " + entry["source"]
		Category.TESTIMONY:
			var entry: Dictionary = Dialogue.TESTIMONIES[id]
			if CaseState.has_verification(entry["verification"]):
				return "已核验 · " + entry["npc"]
			if CaseState.has_testimony(id):
				return "待核验 · " + entry["npc"]
			return "待询问 · " + entry["npc"]
		_:
			var state := "已核验" if CaseState.has_verification(id) else "待核验"
			return "%s · %s" % [state, Verifications.RULES[id]["title"]]


func _select_record(index: int) -> void:
	history.clear()
	_show_record(records.get_item_metadata(index))


func _clear_details() -> void:
	detail_source.text = ""
	action.hide()
	previous.visible = not history.is_empty()
	detail_scroll.set_deferred("scroll_vertical", 0)
	for link in related_links.get_children():
		related_links.remove_child(link)
		link.queue_free()


func _show_record(id: String) -> void:
	active_id = id
	selected_by_category[tabs.current_tab] = id
	_clear_details()
	match tabs.current_tab:
		Category.EVIDENCE:
			_show_evidence(id)
		Category.TESTIMONY:
			_show_testimony(id)
		Category.VERIFICATION:
			_show_verification(id)


func _show_evidence(id: String) -> void:
	var entry: Dictionary = Evidence.EVIDENCE[id]
	detail_source.text = "%s · %s" % [entry["source"], entry["location"]]
	if not CaseState.has_evidence(id):
		if not CaseState.is_investigating():
			detail_title.text = "调查记录已封存"
			detail_body.text = "此物证未收入本局案卷。"
			return
		detail_title.text = "待调查"
		detail_body.text = "去%s，靠近「%s」后按 E 调查。" % [entry["location"], entry["source"]]
		if id == "E04":
			detail_body.text += "\n打开后选择「同步记录」。"
		return

	detail_title.text = entry["title"]
	detail_body.text = entry["body"]
	if not speaker.is_empty():
		action.text = "出示给" + speaker
		action.show()
	if not picker:
		_show_links(entry["related"])


func _show_testimony(id: String) -> void:
	var entry: Dictionary = Dialogue.TESTIMONIES[id]
	detail_title.text = entry["npc"]
	detail_body.text = entry["direction"]
	if not CaseState.has_testimony(id):
		if not CaseState.is_investigating():
			detail_body.text = "此证词未收入本局案卷。"
		return
	detail_title.text += " · " + entry["title"]
	detail_source.text = "已收录，待核验"
	detail_body.text = entry["body"] + "\n\n" + entry["recorded"]
	var related: Array = entry["related"].duplicate()
	if CaseState.has_verification(entry["verification"]):
		detail_source.text = "已核验 · " + Verifications.RULES[entry["verification"]]["title"]
		detail_body.text = entry["body"]
		related.append(entry["verification"])
	_show_links(related)


func _show_verification(id: String) -> void:
	var rule: Dictionary = Verifications.RULES[id]
	detail_title.text = rule["title"]
	var result := CaseState.verification_record(id)
	if not result.is_empty():
		detail_source.text = "已核验"
		detail_body.text = rule["choices"][result["judgment_id"]] + "\n\n" + rule["finding"]
		_show_links(result["source_ids"])
		return

	if not CaseState.is_investigating():
		detail_body.text = "此疑点未在封存前核验。"
		return
	detail_source.text = "待核验"
	detail_body.text = rule["direction"]
	if id == Verifications.HANDOFF:
		action.text = rule["action"]
		action.show()


func _show_links(ids: Array) -> void:
	for id in ids:
		var caption := ""
		if CaseState.has_evidence(id):
			caption = Evidence.EVIDENCE[id]["title"]
		elif CaseState.has_testimony(id):
			caption = Dialogue.TESTIMONIES[id]["npc"] + "的证词"
		elif CaseState.has_verification(id):
			caption = Verifications.RULES[id]["title"]
		if caption.is_empty():
			continue
		var link := Button.new()
		link.text = "查看「%s」" % caption
		link.pressed.connect(_follow_record.bind(id))
		related_links.add_child(link)


func _use_record() -> void:
	if tabs.current_tab == Category.EVIDENCE and not speaker.is_empty() and CaseState.has_evidence(active_id):
		present_requested.emit(active_id)
	elif tabs.current_tab == Category.VERIFICATION and active_id == Verifications.HANDOFF:
		verification_requested.emit(active_id)


func _follow_record(id: String) -> void:
	history.append(active_id)
	_jump_to(id)


func back_to_record() -> bool:
	if history.is_empty():
		return false
	var prior: String = history.pop_back()
	_jump_to(prior)
	return true


func _jump_to(id: String) -> void:
	var category := Category.VERIFICATION
	if Evidence.EVIDENCE.has(id):
		category = Category.EVIDENCE
	elif Dialogue.TESTIMONIES.has(id):
		category = Category.TESTIMONY
	tabs.set_block_signals(true)
	tabs.current_tab = category
	tabs.set_block_signals(false)
	_fill_category(category, id)
	if previous.visible:
		previous.grab_focus()
	else:
		_focus_content()
