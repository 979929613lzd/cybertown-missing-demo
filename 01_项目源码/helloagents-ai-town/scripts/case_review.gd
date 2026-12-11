extends RefCounted

const Evidence = preload("res://scripts/case_evidence.gd")
const Dialogue = preload("res://scripts/case_dialogue.gd")
const Verifications = preload("res://scripts/case_verifications.gd")

const COMPLETE := "END_COMPLETE"
const INCOMPLETE := "END_INCOMPLETE"
const WRONG := "END_WRONG"
const UNKNOWN := "UNKNOWN"
const PEOPLE := ["张三", "李四", "王五"]

const QUESTIONS := {
	"Q1_ORIGIN": {
		"tab": "提出与授权", "question": "谁提出改入口，授权到了哪一步？",
		"choices": {
			"ZHANG": "张三提出了入口改动", "LI_RELEASE": "李四提出，并已同意正式发布",
			"LI": "李四提出，授权先做程序预览", "WANG": "王五提出了入口改动",
			UNKNOWN: "暂时无法判断"
		},
		"answer": "LI", "sources": ["E02", "S_LI"],
		"blame": {"ZHANG": "张三", "WANG": "王五"},
		"conflict": "对照需求变更工单的发起人和李四证词中的授权范围。"
	},
	"Q2_EXECUTOR": {
		"tab": "修改与部署", "question": "谁实际改了程序，它怎样进入现场？",
		"choices": {
			"ZHANG": "张三合入，定时任务部署", "ZHANG_MANUAL": "张三修改后手动部署",
			"LI": "李四修改并上线", "WANG": "王五修改并上线", UNKNOWN: "暂时无法判断"
		},
		"answer": "ZHANG", "sources": ["E03", "S_ZHANG"],
		"blame": {"ZHANG_MANUAL": "张三", "LI": "李四", "WANG": "王五"},
		"conflict": "提交与部署日志记载合入人为张三，部署方式为自动。"
	},
	"Q3_CAUSE": {
		"tab": "版本为何错配", "question": "为什么现场用了新版程序和旧讲稿？",
		"choices": {
			"MANUAL_SWAP": "张三绕开流程手动换版", "DESIGN_REFUSAL": "正式请求已发，王五拒签",
			"BROKEN_BUILD": "构建失败，只更新了一部分",
			"SYNC_GAP": "预览自动部署后，正式确认与交付配对没完成", UNKNOWN: "暂时无法判断"
		},
		"answer": "SYNC_GAP", "sources": [Verifications.PREVIEW, Verifications.HANDOFF],
		"blame": {"MANUAL_SWAP": "张三", "DESIGN_REFUSAL": "王五"},
		"conflict": "两张核验卡分别说明了自动部署方式、正式确认请求和签核的实际情况。"
	}
}

const PLANS := {
	"ROLLBACK": {
		"title": "回滚旧版", "screen": "B1 + S1 · 从「概览」开始",
		"detail": "恢复旧程序，继续使用原讲稿，放弃直接进入看板的展示。",
		"effect": [2, -1, 3],
		"lines": ["我已恢复 B1，演示从概览开始。", "我按原讲稿演示，从概览讲起。", "我会再核对原稿里的概览动线。"]
	},
	"KEEP": {
		"title": "保留新版", "screen": "B2 + S2 · 从「项目看板」开始",
		"detail": "继续展示新版入口，临时重排讲稿并核对首屏。",
		"effect": [1, 3, -1],
		"lines": ["B2 保留，开场直接进项目看板。", "我会按看板开场重排临时讲稿。", "我会核对新版首屏和临时讲稿。"]
	}
}


static func available(state: Dictionary) -> Array:
	return state.get("evidence_ids", []) + state.get("testimony_ids", []) + state.get("verifications", {}).keys()


static func valid_draft(draft: Variant, sources: Array) -> bool:
	if not draft is Dictionary:
		return false
	for id in draft:
		var row: Variant = draft[id]
		if not QUESTIONS.has(id) or not row is Dictionary:
			return false
		var answer: Variant = row.get("answer")
		var attached: Variant = row.get("sources")
		if not answer is String or not QUESTIONS[id]["choices"].has(answer):
			return false
		if not attached is Array or attached.size() != 2:
			return false
		for source in attached:
			if not source is String or (source != "" and source not in sources):
				return false
		if attached[0] != "" and attached[0] == attached[1]:
			return false
	return true


static func evaluate(state: Dictionary, draft: Dictionary) -> Dictionary:
	var evidence: Array = state.get("evidence_ids", [])
	var missing: Array[String] = []
	for id in ["E01", "E03"]:
		if id not in evidence:
			missing.append(Evidence.EVIDENCE[id]["title"])
	var notes: Array[String] = []
	if evidence.size() < Evidence.EVIDENCE.size():
		notes.append("还有物证未取得。")
	if state.get("testimony_ids", []).size() < Dialogue.TESTIMONIES.size():
		notes.append("还有证词未记入案卷。")
	if state.get("verifications", {}).size() < Verifications.RULES.size():
		notes.append("还有疑点待核验。")
	var all_materials := notes.is_empty()
	var conflicts: Array[String] = []
	var blamed: Array[String] = []
	for id in QUESTIONS:
		var question: Dictionary = QUESTIONS[id]
		var row: Dictionary = draft.get(id, {})
		var answer: String = row.get("answer", UNKNOWN)
		if answer == UNKNOWN:
			notes.append(question["tab"] + "：还未作出判断。")
		elif answer != question["answer"] and all_materials:
			notes.append(question["tab"] + "：判断与已有记录冲突。")
			conflicts.append(question["conflict"])
			var person: String = question["blame"].get(answer, "")
			if person != "" and person not in blamed:
				blamed.append(person)
		if not Verifications.matches_sources(row.get("sources", []), question["sources"]):
			notes.append(question["tab"] + "：所附依据不足。")
	var ending := INCOMPLETE
	if all_materials and not conflicts.is_empty():
		ending = WRONG
	elif notes.is_empty():
		ending = COMPLETE
	return {"missing": missing, "notes": notes, "ending": ending, "conflicts": conflicts, "blamed": blamed}


static func settlement(ending: String, blamed: Array, plan: String) -> Dictionary:
	var result := {}
	for index in PEOPLE.size():
		var person: String = PEOPLE[index]
		var investigation := 0
		if ending == COMPLETE:
			investigation = 4
		elif ending == WRONG:
			investigation = -10 if person in blamed else -3
		var treatment: int = PLANS[plan]["effect"][index]
		result[person] = {
			"investigation": investigation, "treatment": treatment,
			"value": clampi(50 + investigation + treatment, 0, 100)
		}
	return result


static func ending_title(ending: String) -> String:
	match ending:
		COMPLETE:
			return "完整调查"
		WRONG:
			return "有判断与记录冲突"
		_:
			return "演示已安排，原因待复盘"


static func source_title(id: String) -> String:
	if Evidence.EVIDENCE.has(id):
		return Evidence.EVIDENCE[id]["title"]
	if Dialogue.TESTIMONIES.has(id):
		return Dialogue.TESTIMONIES[id]["npc"] + "的证词"
	if Verifications.RULES.has(id):
		return Verifications.RULES[id]["title"]
	return "空"


static func source_body(id: String) -> String:
	if Evidence.EVIDENCE.has(id):
		return Evidence.EVIDENCE[id]["body"]
	if Dialogue.TESTIMONIES.has(id):
		return Dialogue.TESTIMONIES[id]["body"]
	return Verifications.RULES[id]["finding"]
