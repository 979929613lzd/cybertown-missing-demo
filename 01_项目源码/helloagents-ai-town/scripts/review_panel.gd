extends VBoxContainer

signal continue_requested
signal phase_changed
signal confirmation_changed(active: bool)

const Review = preload("res://scripts/case_review.gd")
const Verifications = preload("res://scripts/case_verifications.gd")
const EMPTY := {"answer": Review.UNKNOWN, "sources": ["", ""]}

var question_index := 0
var source_filter := 0
var active_source := ""
var replace_slot := -1
var confirmation: Dictionary = {}
var selected_plan := ""
var show_used := false
var failed_edit: Dictionary = {}
var message: Label
var source_list: ItemList
var source_detail: Label
var source_scroll: ScrollContainer
var source_action: Button
var source_links: HFlowContainer
var answer_selector: OptionButton


func open() -> void:
	confirmation.clear()
	show_used = false
	_render()
	show()
	_focus_first()


func cancel_confirmation() -> bool:
	if confirmation.is_empty():
		return false
	confirmation.clear()
	confirmation_changed.emit(false)
	_render()
	_focus_first()
	return true


func back_to_review() -> bool:
	if show_used:
		_toggle_used()
		return true
	return cancel_confirmation()


func _render() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if CaseState.is_closed():
		_render_recap()
	elif CaseState.is_treatment_pending():
		_render_plan()
	elif not confirmation.is_empty():
		_render_confirmation()
	else:
		_render_questions()


func _render_questions() -> void:
	var tabs := HBoxContainer.new()
	add_child(tabs)
	var ids := Review.QUESTIONS.keys()
	for index in ids.size():
		var tab := _button(tabs, Review.QUESTIONS[ids[index]]["tab"], _change_question.bind(index))
		tab.toggle_mode = true
		tab.set_pressed_no_signal(index == question_index)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 26)
	add_child(columns)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 380
	left.add_theme_constant_override("separation", 7)
	columns.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size.x = 430
	columns.add_child(right)
	var id: String = ids[question_index]
	var question: Dictionary = Review.QUESTIONS[id]
	var row := _row()
	_label(left, question["question"], 20)
	var answers := OptionButton.new()
	answers.fit_to_longest_item = false
	answers.custom_minimum_size.y = 34
	answer_selector = answers
	for key in question["choices"]:
		answers.add_item(question["choices"][key])
		answers.set_item_metadata(answers.item_count - 1, key)
		if row["answer"] == key:
			answers.select(answers.item_count - 1)
	answers.tooltip_text = question["choices"][row["answer"]]
	answers.item_selected.connect(func(index: int): _save_answer(answers.get_item_metadata(index)))
	left.add_child(answers)
	_label(left, "判断依据", 16)
	for slot in 2:
		var slot_row := HBoxContainer.new()
		left.add_child(slot_row)
		var caption := "%d. %s" % [slot + 1, Review.source_title(row["sources"][slot])]
		var target := _button(slot_row, caption, _select_slot.bind(slot))
		target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		target.toggle_mode = true
		target.set_pressed_no_signal(replace_slot == slot)
		var clear := _button(slot_row, "移除", _save_source.bind(slot, ""))
		clear.disabled = row["sources"][slot] == ""
	_label(left, "点击依据槽，可指定替换位置。")

	var filter := OptionButton.new()
	for name_value in ["全部材料", "物证", "证词", "核验卡"]:
		filter.add_item(name_value)
	filter.select(source_filter)
	filter.item_selected.connect(_change_filter)
	right.add_child(filter)
	var candidates := _filtered_sources()
	_add_source_browser(right, candidates, true)

	var feedback := CaseState.review_preview()
	var feedback_scroll := ScrollContainer.new()
	feedback_scroll.custom_minimum_size.y = 43
	feedback_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(feedback_scroll)
	message = _label(feedback_scroll, "", 15)
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var actions := HBoxContainer.new()
	add_child(actions)
	var blocked: bool = not feedback["missing"].is_empty()
	_button(actions, "复核", _check_review).disabled = blocked or not failed_edit.is_empty()
	var text := "封存推理" if feedback["ending"] == Review.COMPLETE else "仍要结案"
	_button(actions, text, _request_seal, feedback["ending"] == Review.COMPLETE).disabled = blocked or not failed_edit.is_empty()
	_button(actions, "继续调查", func(): continue_requested.emit())
	if not failed_edit.is_empty():
		message.text = "草稿未保存。请重试本次修改，或放弃本次修改后继续。"
		_button(actions, "重试保存", _retry_draft, true)
		_button(actions, "放弃本次修改", _discard_draft)
	elif blocked:
		message.text = "封存前先取得：" + "、".join(feedback["missing"])


func _add_source_browser(parent: Control, ids: Array, editable: bool) -> void:
	source_list = ItemList.new()
	source_list.custom_minimum_size.y = 80
	parent.add_child(source_list)
	var scroll := ScrollContainer.new()
	source_scroll = scroll
	scroll.custom_minimum_size.y = 93 if editable else 145
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var items := VBoxContainer.new()
	items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(items)
	source_detail = _label(items, "", 16)
	source_links = HFlowContainer.new()
	items.add_child(source_links)
	source_action = null
	if editable:
		source_action = _button(parent, "用作依据", _attach_source, true)
	for id in ids:
		var index := source_list.add_item(Review.source_title(id))
		source_list.set_item_metadata(index, id)
	if active_source not in ids:
		active_source = ids[0] if not ids.is_empty() else ""
	for index in source_list.item_count:
		if source_list.get_item_metadata(index) == active_source:
			source_list.select(index)
	source_list.item_selected.connect(func(index: int): _show_source(source_list.get_item_metadata(index)))
	_show_source(active_source)


func _show_source(id: String, from_card := "") -> void:
	if from_card.is_empty():
		active_source = id
	for link in source_links.get_children():
		source_links.remove_child(link)
		link.queue_free()
	source_scroll.set_deferred("scroll_vertical", 0)
	source_detail.text = "当前分类没有可用材料。"
	if id.is_empty() and source_filter == 3 and CaseState.is_investigating():
		source_detail.text = "还有疑点待核对。带部署日志找张三，或在案卷的「核验」页核对交接。"
	if source_action != null:
		source_action.disabled = id.is_empty() or not from_card.is_empty() or id in _row()["sources"]
	if id.is_empty():
		return
	source_detail.text = Review.source_body(id)
	if CaseState.has_verification(id):
		for source in CaseState.verification_record(id)["source_ids"]:
			_button(source_links, Review.source_title(source), _show_source.bind(source, id))
	if not from_card.is_empty():
		_button(source_links, "返回核验卡", _show_source.bind(from_card))


func _filtered_sources() -> Array:
	var result := []
	for id in CaseState.review_sources():
		if source_filter == 0 or (
			(source_filter == 1 and CaseState.has_evidence(id)) or
			(source_filter == 2 and CaseState.has_testimony(id)) or
			(source_filter == 3 and CaseState.has_verification(id))
		):
			result.append(id)
	return result


func _change_question(index: int) -> void:
	question_index = index
	source_filter = 3 if index == 2 else 0
	replace_slot = -1
	_render()
	get_child(0).get_child(index).grab_focus()


func _change_filter(index: int) -> void:
	source_filter = index
	_render()
	source_list.grab_focus()


func _select_slot(index: int) -> void:
	replace_slot = index
	_render()
	message.text = "选择材料后，点击「用作依据」替换第 %d 槽。" % (index + 1)
	source_list.grab_focus()


func _row() -> Dictionary:
	return CaseState.review_draft().get(Review.QUESTIONS.keys()[question_index], EMPTY).duplicate(true)


func _save_answer(answer: String) -> void:
	var row := _row()
	row["answer"] = answer
	_save(row)
	answer_selector.grab_focus()


func _attach_source() -> void:
	var sources: Array = _row()["sources"]
	var slot := replace_slot if replace_slot >= 0 else sources.find("")
	if slot < 0:
		message.text = "两条依据已选。先移除一条，或点击要替换的依据槽。"
		return
	_save_source(slot, active_source)


func _save_source(slot: int, id: String) -> void:
	var row := _row()
	row["sources"][slot] = id
	replace_slot = -1
	_save(row)
	source_list.grab_focus()


func _save(row: Dictionary) -> void:
	if not failed_edit.is_empty():
		_render()
		return
	_commit_draft(Review.QUESTIONS.keys()[question_index], row)


func _commit_draft(id: String, row: Dictionary) -> void:
	var result := CaseState.save_review_answer(id, row)
	if result == CaseState.Result.SAVE_FAILED:
		failed_edit = {"id": id, "row": row.duplicate(true)}
	else:
		failed_edit.clear()
	_render()
	if result in [CaseState.Result.SAVED, CaseState.Result.UNCHANGED]:
		message.text = "草稿已保存。"
	elif result == CaseState.Result.REJECTED:
		message.text = "这次修改无法保存，请重新选择。"


func _retry_draft() -> void:
	if not failed_edit.is_empty():
		_commit_draft(failed_edit["id"], failed_edit["row"])
		_focus_first()


func _discard_draft() -> void:
	failed_edit.clear()
	_render()
	_focus_first()


func _check_review() -> void:
	var check := CaseState.review_preview()
	message.text = "三题与调查资料齐备，可以封存。" if check["notes"].is_empty() else "\n".join(check["notes"])


func _request_seal() -> void:
	if not failed_edit.is_empty():
		return
	var check := CaseState.review_preview()
	if not check["missing"].is_empty():
		return
	confirmation = check
	confirmation_changed.emit(true)
	_render()
	_focus_first()


func _render_confirmation() -> void:
	_label(self, "封存后，本局结论及依据将固定。", 22)
	if not confirmation["notes"].is_empty():
		_label(self, "\n".join(confirmation["notes"]))
	var actions := HBoxContainer.new()
	add_child(actions)
	_button(actions, "返回调查", cancel_confirmation)
	_button(actions, "确认封存", _seal, true)
	message = _label(self, "")


func _seal() -> void:
	var result := CaseState.seal_review(confirmation.get("revision", -1), confirmation.get("ending") != Review.COMPLETE)
	if result == CaseState.Result.SAVED:
		confirmation.clear()
		confirmation_changed.emit(false)
		phase_changed.emit()
	elif result == CaseState.Result.REJECTED:
		cancel_confirmation()
		message.text = "调查资料已变化，请重新复核。"
	else:
		message.text = "封存未保存，请重试。"


func _render_plan() -> void:
	var recap := CaseState.review_recap()
	_label(self, "推理已封存 · " + Review.ending_title(recap["ending"]), 21)
	for id in Review.PLANS:
		var plan: Dictionary = Review.PLANS[id]
		var choose := _button(self, "%s　｜　%s" % [plan["title"], plan["screen"]], _choose_plan.bind(id))
		choose.toggle_mode = true
		choose.set_pressed_no_signal(selected_plan == id)
		_label(self, plan["detail"])
	_button(self, "确认方案", _finish, true).disabled = selected_plan.is_empty()
	message = _label(self, "")


func _choose_plan(id: String) -> void:
	selected_plan = id
	_render()
	get_child(3 if id == "KEEP" else 1).grab_focus()


func _finish() -> void:
	if CaseState.confirm_treatment(selected_plan) == CaseState.Result.SAVED:
		phase_changed.emit()
	else:
		message.text = "方案未保存，请重试。"


func _render_recap() -> void:
	var recap := CaseState.review_recap()
	var plan: Dictionary = Review.PLANS[recap["plan"]]
	_label(self, plan["screen"], 24)
	_label(self, Review.ending_title(recap["ending"]) + " · " + plan["title"], 20)
	var used := []
	for row in recap["answers"].values():
		for source in row["sources"]:
			if source != "" and source not in used:
				used.append(source)
	if show_used and not used.is_empty():
		_button(self, "返回结案回顾", _toggle_used)
		_add_source_browser(self, used, false)
		return
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 175
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(details)
	if recap["ending"] == Review.COMPLETE:
		_label(details, "前日 14:00 · 原评审稿登记 B1 + S1，从概览开始。\n前日 15:00 · 李四提出入口改动，授权先做预览。\n前日 16:00–17:00 · 张三合入预览，定时任务将 B2 部署到共享彩排环境。\n次日 09:40 · 正式确认和交付配对均未完成，现场仍为 B2 + S1。")
	elif recap["ending"] == Review.WRONG:
		_label(details, "\n".join(recap["conflicts"]))
	else:
		_label(details, "\n".join(recap["notes"]))
	for id in Review.QUESTIONS:
		var row: Dictionary = recap["answers"][id]
		var names: Array[String] = []
		for source in row["sources"]:
			if source != "":
				names.append(Review.source_title(source))
		_label(details, "%s：%s\n依据：%s" % [
			Review.QUESTIONS[id]["tab"], Review.QUESTIONS[id]["choices"][row["answer"]],
			"、".join(names) if not names.is_empty() else "未附"
		])
	for person in recap["settlement"]:
		var entry: Dictionary = recap["settlement"][person]
		_label(details, "%s　关系 %d（调查 %+d，处置 %+d）" % [
			person, entry["value"], entry["investigation"], entry["treatment"]
		])
	if not used.is_empty():
		_button(self, "查看已用材料", _toggle_used)


func _toggle_used() -> void:
	show_used = not show_used
	_render()
	_focus_first()


func _focus_first() -> void:
	var controls: Array[Node] = [self]
	while not controls.is_empty():
		var node: Node = controls.pop_front()
		if node is Button and not node.disabled:
			node.grab_focus()
			return
		controls.append_array(node.get_children())


func _button(parent: Control, caption: String, action: Callable, primary := false) -> Button:
	var button := Button.new()
	if primary:
		button.theme_type_variation = &"PrimaryAction"
	button.text = caption
	button.custom_minimum_size.y = 32
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _label(parent: Control, caption: String, font_size := 17) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label
