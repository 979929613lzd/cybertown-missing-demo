extends Node

signal progress_changed

const Evidence = preload("res://scripts/case_evidence.gd")
const Dialogue = preload("res://scripts/case_dialogue.gd")
const Verifications = preload("res://scripts/case_verifications.gd")
const Review = preload("res://scripts/case_review.gd")
const SAVE_PATH := "user://case_save.json"
const TEMP_PATH := "user://case_save.tmp"
const SCHEMA_VERSION := 1
const CONTENT_VERSION := "case-dialogue-v1"
const CASE_ID := "DEMO_VERSION"
const INVESTIGATING := "INVESTIGATING"
const TREATMENT_PENDING := "TREATMENT_PENDING"
const CLOSED := "CLOSED"

enum Result { SAVED, UNCHANGED, REJECTED, SAVE_FAILED }

var load_problem := ""
var _state: Dictionary = {}
var _archived_unreadable_save := false
var _dialogue: Dialogue
var _revision := 0


func _ready() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		if DirAccess.dir_exists_absolute(SAVE_PATH):
			load_problem = "存档位置被同名文件夹占用。确认新建后，游戏会将该文件夹改名保留。"
		return

	var saved := _read_snapshot(SAVE_PATH)
	if _valid_snapshot(saved):
		_state = saved
		_state["testimony_ids"] = saved.get("testimony_ids", [])
		_state["verifications"] = saved.get("verifications", {})
	elif saved.has("schema_version") and (
		saved["schema_version"] != SCHEMA_VERSION or saved.get("content_version") != CONTENT_VERSION
	):
		load_problem = "现有案件存档的版本无法继续使用。"
	else:
		load_problem = "现有案件存档无法读取或内容已损坏。"


func is_investigating() -> bool:
	return _state.get("phase") == INVESTIGATING


func has_case() -> bool:
	return not _state.is_empty()


func is_treatment_pending() -> bool:
	return _state.get("phase") == TREATMENT_PENDING


func is_closed() -> bool:
	return _state.get("phase") == CLOSED


func review_sources() -> Array:
	return Review.available(_state)


func review_draft() -> Dictionary:
	return _state.get("draft", {}).duplicate(true)


func save_review_answer(id: String, row: Dictionary) -> Result:
	if not is_investigating() or not Review.valid_draft({id: row}, review_sources()):
		return Result.REJECTED
	var draft := review_draft()
	if draft.get(id) == row:
		return Result.UNCHANGED
	draft[id] = row.duplicate(true)
	var next := _state.duplicate(true)
	next["draft"] = draft
	return _commit(next)


func review_preview() -> Dictionary:
	var feedback := Review.evaluate(_state, review_draft())
	feedback["revision"] = _revision
	return feedback


func seal_review(revision: int, accept_incomplete: bool) -> Result:
	if not is_investigating() or revision != _revision:
		return Result.REJECTED
	var draft := review_draft()
	var feedback := Review.evaluate(_state, draft)
	if not feedback["missing"].is_empty() or (feedback["ending"] != Review.COMPLETE and not accept_incomplete):
		return Result.REJECTED
	for id in Review.QUESTIONS:
		if not draft.has(id):
			draft[id] = {"answer": Review.UNKNOWN, "sources": ["", ""]}
	var next := _state.duplicate(true)
	next.erase("draft")
	next["sealed"] = draft
	next["ending_id"] = feedback["ending"]
	next["phase"] = TREATMENT_PENDING
	return _commit(next)


func confirm_treatment(plan: String) -> Result:
	if not is_treatment_pending() or not Review.PLANS.has(plan):
		return Result.REJECTED
	var next := _state.duplicate(true)
	var feedback := Review.evaluate(_state, _state["sealed"])
	next["treatment_id"] = plan
	next["settlement"] = Review.settlement(feedback["ending"], feedback["blamed"], plan)
	next["phase"] = CLOSED
	return _commit(next)


func review_recap() -> Dictionary:
	if not is_treatment_pending() and not is_closed():
		return {}
	var sealed: Dictionary = _state["sealed"]
	var result := Review.evaluate(_state, sealed)
	result["answers"] = sealed.duplicate(true)
	result["plan"] = _state.get("treatment_id", "")
	result["settlement"] = _state.get("settlement", {}).duplicate(true)
	return result


func npc_recap(npc_name: String) -> String:
	if not is_closed():
		return "调查记录已封存。到会议屏幕确认演示方案吧。"
	var index := Review.PEOPLE.find(npc_name)
	if index < 0:
		return ""
	var recap := review_recap()
	var score: int = recap["settlement"][npc_name]["value"]
	var response: String = Review.PLANS[recap["plan"]]["lines"][index]
	if recap["ending"] == Review.WRONG and npc_name in recap["blamed"]:
		var replies := {
			"张三": "关于我的操作，请再对照提交与部署日志。",
			"李四": "我负责提出需求，程序合入人可以查部署日志。",
			"王五": "我签的是原稿。新版签核可以再核对同步记录。"
		}
		response += "\n" + replies[npc_name]
	elif recap["ending"] == Review.COMPLETE and npc_name == "李四":
		response += "\n下次我会在演示前核对程序和讲稿的组合。"
	elif recap["ending"] == Review.INCOMPLETE:
		response += "\n原因留待复盘。"
	if score <= 44:
		return "先处理现场。\n" + response
	if score >= 55:
		return "辛苦了，我们接着准备。\n" + response
	return response


func has_evidence(evidence_id: String) -> bool:
	return evidence_id in _state.get("evidence_ids", [])


func evidence_count() -> int:
	return _state.get("evidence_ids", []).size()


func has_testimony(id: String) -> bool:
	return id in _state.get("testimony_ids", [])


func testimony_count() -> int:
	return _state.get("testimony_ids", []).size()


func verification_record(id: String) -> Dictionary:
	var record: Dictionary = _state.get("verifications", {}).get(id, {})
	return record.duplicate(true)


func has_verification(id: String) -> bool:
	return _state.get("verifications", {}).has(id)


func verification_count() -> int:
	return _state.get("verifications", {}).size()


func has_source(id: String) -> bool:
	return has_evidence(id) or has_testimony(id)


func open_dialogue(npc_name: String) -> Dialogue:
	if not is_investigating() or not Dialogue.TOPICS.has(npc_name):
		return null
	_dialogue = Dialogue.new(npc_name, _state["save_id"])
	return _dialogue


func close_dialogue(session: Dialogue) -> void:
	if _dialogue == session:
		_dialogue = null


func is_current_dialogue(session: Dialogue) -> bool:
	return session != null and is_investigating() and _dialogue == session and session.save_id == _state["save_id"]


func present_evidence(session: Dialogue, id: String) -> bool:
	if not is_current_dialogue(session) or (not id.is_empty() and not has_evidence(id)):
		return false
	session.present(id)
	return true


func record_testimony(session: Dialogue, reply_turn: int) -> Result:
	if not is_current_dialogue(session) or session.turn != reply_turn:
		return Result.REJECTED
	var id := session.pending_testimony
	if not Dialogue.TESTIMONIES.has(id) or Dialogue.TESTIMONIES[id]["npc"] != session.npc_name:
		return Result.REJECTED
	if has_testimony(id):
		return Result.UNCHANGED
	var next := _state.duplicate(true)
	next["testimony_ids"].append(id)
	return _commit(next)


func verification_problem(id: String, session: Dialogue, revision: int) -> String:
	if not is_investigating() or not Verifications.RULES.has(id):
		return "当前无法核验。"
	if id == Verifications.PREVIEW and (
		not is_current_dialogue(session) or session.npc_name != "张三" or
		session.shown_evidence != "E03" or session.presentation_revision != revision
	):
		return "请在与张三的当前对话中重新出示部署日志。"
	for source_id in Verifications.RULES[id]["sources"]:
		if not has_source(source_id):
			if Dialogue.TESTIMONIES.has(source_id):
				return "先将%s的完整证词记入案卷。" % Dialogue.TESTIMONIES[source_id]["npc"]
			return "先调查「%s」。" % Evidence.EVIDENCE[source_id]["source"]
	return ""


func record_verification(id: String, session: Dialogue, revision: int, sources: Array, choice: String) -> Result:
	if has_verification(id):
		return Result.UNCHANGED
	if not verification_problem(id, session, revision).is_empty():
		return Result.REJECTED
	var rule: Dictionary = Verifications.RULES[id]
	if not Verifications.matches_sources(sources, rule["sources"]) or choice != rule["answer"]:
		return Result.REJECTED
	var next := _state.duplicate(true)
	next["verifications"][id] = {"source_ids": sources.duplicate(), "judgment_id": choice}
	return _commit(next)


func investigation_objective() -> String:
	if is_closed():
		return Review.PLANS[_state["treatment_id"]]["screen"]
	if is_treatment_pending():
		return "到会议屏幕确认演示方案"
	if not has_evidence("E01"):
		return "去办公室左下侧查看评审稿夹"
	if not has_evidence("E03"):
		return "去办公室左上侧查看演示终端"
	if not has_evidence("E02"):
		return "去办公室右上侧查看工单看板"
	if not has_evidence("E04"):
		return "去办公室右下侧打开会议屏幕的「同步记录」"
	for id in Dialogue.TESTIMONIES:
		if not has_testimony(id):
			return Dialogue.TESTIMONIES[id]["direction"]
	if not has_verification(Verifications.PREVIEW):
		return "带部署日志找张三，核对预览与部署"
	if not has_verification(Verifications.HANDOFF):
		return "在案卷的「核验」页核对交接"
	return "到会议屏幕填写复盘"


func start_investigation(replace_unreadable := false) -> Result:
	if is_investigating():
		return Result.UNCHANGED
	if not load_problem.is_empty():
		if not replace_unreadable:
			return Result.REJECTED
		if not _archived_unreadable_save and not _archive_unreadable_save():
			return Result.SAVE_FAILED

	return _commit({
		"schema_version": SCHEMA_VERSION,
		"content_version": CONTENT_VERSION,
		"case_id": CASE_ID,
		"save_id": _new_run_id(),
		"phase": INVESTIGATING,
		"evidence_ids": [],
		"testimony_ids": [],
		"verifications": {}
	})


func _archive_unreadable_save() -> bool:
	var archive := "user://case_save_unreadable_%s" % _new_run_id()
	if DirAccess.dir_exists_absolute(SAVE_PATH):
		_archived_unreadable_save = DirAccess.rename_absolute(SAVE_PATH, archive) == OK
	else:
		_archived_unreadable_save = DirAccess.copy_absolute(SAVE_PATH, archive + ".json") == OK
	return _archived_unreadable_save


func record_evidence(evidence_id: String) -> Result:
	if not is_investigating() or not Evidence.EVIDENCE.has(evidence_id):
		return Result.REJECTED
	if has_evidence(evidence_id):
		return Result.UNCHANGED

	var next := _state.duplicate(true)
	next["evidence_ids"].append(evidence_id)
	return _commit(next)


func _commit(next: Dictionary) -> Result:
	var file := FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if file == null:
		return Result.SAVE_FAILED
	var encoded := JSON.stringify(next, "\t") + "\n"
	file.store_string(encoded)
	file.flush()
	var write_error := file.get_error()
	file.close()

	if write_error != OK or FileAccess.get_file_as_string(TEMP_PATH) != encoded:
		return Result.SAVE_FAILED
	if not _valid_snapshot(_read_snapshot(TEMP_PATH)):
		return Result.SAVE_FAILED

	# Both paths share a directory. A failed replace leaves the previous slot intact.
	if DirAccess.rename_absolute(TEMP_PATH, SAVE_PATH) != OK:
		return Result.SAVE_FAILED

	_state = next
	_revision += 1
	load_problem = ""
	progress_changed.emit()
	return Result.SAVED


func _read_snapshot(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) == OK and json.data is Dictionary:
		return json.data
	return {}


func _valid_snapshot(saved: Dictionary) -> bool:
	var version: Variant = saved.get("schema_version")
	if typeof(version) not in [TYPE_INT, TYPE_FLOAT] or version != SCHEMA_VERSION:
		return false
	if saved.get("content_version") != CONTENT_VERSION or saved.get("case_id") != CASE_ID:
		return false
	if saved.get("phase") not in [INVESTIGATING, TREATMENT_PENDING, CLOSED]:
		return false
	var save_id: Variant = saved.get("save_id")
	if not save_id is String or save_id.is_empty():
		return false
	var evidence_ids: Variant = saved.get("evidence_ids")
	var testimony_ids: Variant = saved.get("testimony_ids", [])
	var verifications: Variant = saved.get("verifications", {})
	if not _valid_ids(evidence_ids, Evidence.EVIDENCE) or not _valid_ids(testimony_ids, Dialogue.TESTIMONIES):
		return false
	if not verifications is Dictionary:
		return false

	for id in verifications:
		var record: Variant = verifications[id]
		if not Verifications.RULES.has(id) or not record is Dictionary:
			return false
		var rule: Dictionary = Verifications.RULES[id]
		var sources: Variant = record.get("source_ids")
		if not sources is Array or not Verifications.matches_sources(sources, rule["sources"]):
			return false
		if record.get("judgment_id") != rule["answer"]:
			return false
		for source_id in sources:
			if source_id not in evidence_ids and source_id not in testimony_ids:
				return false
	return _valid_review_snapshot(saved)


func _valid_review_snapshot(saved: Dictionary) -> bool:
	var available := Review.available(saved)
	if saved["phase"] == INVESTIGATING:
		return (
			Review.valid_draft(saved.get("draft", {}), available) and
			not saved.has("sealed") and not saved.has("ending_id") and
			not saved.has("treatment_id") and not saved.has("settlement")
		)
	var sealed: Variant = saved.get("sealed")
	if saved.has("draft") or not Review.valid_draft(sealed, available) or sealed.size() != Review.QUESTIONS.size():
		return false
	var feedback := Review.evaluate(saved, sealed)
	if not feedback["missing"].is_empty() or feedback["ending"] != saved.get("ending_id"):
		return false
	if saved["phase"] == TREATMENT_PENDING:
		return not saved.has("treatment_id") and not saved.has("settlement")
	var plan: Variant = saved.get("treatment_id")
	if not plan is String or not Review.PLANS.has(plan):
		return false
	var expected := Review.settlement(feedback["ending"], feedback["blamed"], plan)
	var actual: Variant = saved.get("settlement")
	if not actual is Dictionary or actual.size() != expected.size():
		return false
	for person in expected:
		var row: Variant = actual.get(person)
		if not row is Dictionary or row.size() != expected[person].size():
			return false
		for key in expected[person]:
			var value: Variant = row.get(key)
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value != expected[person][key]:
				return false
	return true


func _valid_ids(ids: Variant, allowed: Dictionary) -> bool:
	if not ids is Array:
		return false
	var seen := {}
	for id in ids:
		if not id is String or not allowed.has(id) or seen.has(id):
			return false
		seen[id] = true
	return true


func _new_run_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()
