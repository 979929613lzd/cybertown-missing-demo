extends RefCounted

const INTENT_CATALOG := "res://data/case_intents.json"
const NPC_IDS := {"张三": "NPC_ZHANG", "李四": "NPC_LI", "王五": "NPC_WANG"}
const COMMON_REPLIES := {
	"ASK_OUTCOME": "演示方案还没确认。可以到会议屏幕查看调查进度。",
	"SMALL_TALK": "等演示安排好了再聊吧。",
	"BOUNDARY": "我只能说明自己的经历。调查结论需要你在会议屏幕上核对。"
}
const UNKNOWN_REPLIES := {
	"张三": "我只能说我负责的程序改动。确认请求的事情，可以问发起人和接收人。",
	"李四": "我只能确认自己的安排。程序如何部署，请查看演示终端的日志。",
	"王五": "我只能确认自己的评审和收件情况。程序如何部署，请查看演示终端。"
}

const TESTIMONIES := {
	"S_ZHANG": {
		"npc": "张三", "title": "预览交付", "verification": "V01_PREVIEW",
		"direction": "问张三接到了什么任务、做到了哪一步。",
		"body": "李四让我先做程序预览。我合进了演示分支，知道它会定时部署。那次我没有手动发版。",
		"recorded": "下次带上部署日志，问张三预览是怎么进入现场的。",
		"related": ["E03", "S_LI"]
	},
	"S_LI": {
		"npc": "李四", "title": "预览授权与后续确认", "verification": "V02_HANDOFF",
		"direction": "问李四当时的授权范围和后续确认。",
		"body": "改入口是我提的，想缩短开场。我只让张三先做预览，原想彩排后找王五确认。到今天检查，我还没发正式请求，也没核对程序和讲稿组合。",
		"recorded": "可以问王五实际收到了什么，再查看会议屏幕的同步记录。",
		"related": ["E02", "E04", "S_WANG"]
	},
	"S_WANG": {
		"npc": "王五", "title": "知情与正式确认", "verification": "V02_HANDOFF",
		"direction": "问王五看见、收到和签过什么。",
		"body": "我见过预览工单标题，只评审签过原稿 R1。直到演示前检查，我也没收到 R2-W 的正式确认请求，没签新版。",
		"recorded": "可以在案卷里对照发起方、接收方和同步记录。",
		"related": ["E01", "E04", "S_LI"]
	}
}

const TOPICS := {
	"张三": {
		"ASK_ZHANG_SCOPE": {"label": "你接到什么任务？", "testimony": "S_ZHANG"},
		"ASK_ZHANG_DEPLOY": {"label": "程序怎么切到现场的？", "body": "我负责把改动合进演示分支。彩排环境按定时任务刷新，发布按钮我没有动过。你可以查演示终端的部署日志。"}
	},
	"李四": {
		"ASK_LI_ORIGIN": {"label": "是谁提的改动？", "body": "我提的，想省掉开场导航。你还可以问我当时怎么交代、后来怎么做确认。"},
		"ASK_LI_HANDOFF": {"label": "当时怎么授权，后来怎么确认？", "testimony": "S_LI"}
	},
	"王五": {
		"ASK_WANG_RECEIPT": {"label": "你看见、收到了什么？", "testimony": "S_WANG"},
		"ASK_ROLE": {"label": "你负责哪一块？", "body": "我负责界面和动线评审。我能说的是自己评审、收到过的材料，实际怎么切换程序要看部署记录。"}
	}
}

const SHOWN_RECORD_TOPICS := {
	"张三": {
		"E02": {"label": "这张工单和你的任务有什么关系？", "body": "工单上接单的是我。李四交代先做预览，工单上的改动项不能替代正式交付确认。"},
		"E03": {"label": "日志上 16 点和 17 点有什么区别？", "body": "16:00 是我合入，17:00 是定时任务。它把预览部署到了彩排环境。"}
	},
	"李四": {
		"E02": {"label": "工单上的改动算通过了吗？", "body": "这份工单是我提的，目的是缩短演示开场。当时我交代的是先做预览，正式确认原本打算在彩排后另发。"},
		"E04": {"label": "签核编号空着是漏登了吗？", "body": "快照上没有编号，只能看出当时没登记。就我这一边，到检查时我还没发正式确认，也没核对程序和讲稿的组合。"}
	},
	"王五": {
		"E01": {"label": "原稿第一屏为什么写概览？", "body": "我评审签过这份 R1，原动线是从概览介绍入口，再进项目看板和项目详情。"},
		"E04": {"label": "编号空着，你收到过要签的版本吗？", "body": "这张快照没有编号。就我看到的，我只见过预览工单标题，没收到正式确认请求，也没有我的新版签核。你可以再问发起方。"}
	}
}

var npc_name: String
var save_id: String
var dialogue_id := Crypto.new().generate_random_bytes(16).hex_encode()
var turn := 0
var shown_evidence := ""
var presentation_revision := 0
var pending_testimony := ""
var _offered_testimony := ""
var _recent_context: Array[Dictionary] = []
var _offered_context: Array[Dictionary] = []


func _init(character_name: String, case_save_id: String) -> void:
	npc_name = character_name
	save_id = case_save_id


func ask(topic_id: String) -> Dictionary:
	return ask_topics([topic_id])


func ask_topics(topic_ids: Array) -> Dictionary:
	if topic_ids.is_empty() or topic_ids.size() > 2:
		return {}
	for id in topic_ids:
		if not id is String or not allows_intent(id):
			return {}
	turn += 1
	discard_pending_testimony()
	var parts: Array[String] = []
	for id in topic_ids:
		var topic := _topic(id)
		var testimony: String = topic.get("testimony", "")
		if not testimony.is_empty():
			_offered_testimony = testimony
			parts.append(TESTIMONIES[testimony]["body"])
		else:
			parts.append(topic["body"])
		if TOPICS[npc_name].has(id) or (id == "ASK_SHOWN_RECORD" and not shown_record_topic().is_empty()):
			_offered_context.append({"topic_id": id, "source_evidence_id": shown_evidence if id == "ASK_SHOWN_RECORD" else ""})
		if id == "ASK_ZHANG_DEPLOY" and shown_evidence == "E03" and "ASK_SHOWN_RECORD" not in topic_ids:
			parts.append(shown_record_topic()["body"])
	return {"body": "\n\n".join(parts), "turn": turn}


func discard_pending_testimony() -> void:
	pending_testimony = ""
	_offered_testimony = ""
	_offered_context.clear()


func mark_reply_displayed(reply_turn: int) -> void:
	if reply_turn != turn:
		return
	if not _offered_testimony.is_empty():
		pending_testimony = _offered_testimony
		_offered_testimony = ""
	_recent_context.append_array(_offered_context)
	while _recent_context.size() > 3:
		_recent_context.pop_front()
	_offered_context.clear()


func make_request(message: String) -> Dictionary:
	return {
		"case_id": "DEMO_VERSION",
		"case_instance_id": save_id,
		"npc_id": NPC_IDS[npc_name],
		"dialogue_id": dialogue_id,
		"request_id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"context_revision": presentation_revision,
		"content_version": "case-intents-" + FileAccess.get_sha256(INTENT_CATALOG),
		"phase": "INVESTIGATING",
		"shown_evidence_id": shown_evidence,
		"recent_context": _recent_context.duplicate(true),
		"message": message,
	}


func allows_intent(id: String) -> bool:
	return TOPICS[npc_name].has(id) or COMMON_REPLIES.has(id) or id in ["ASK_ROLE", "ASK_SHOWN_RECORD", "UNKNOWN_FACT"]


func _topic(id: String) -> Dictionary:
	match id:
		"ASK_SHOWN_RECORD":
			var topic := shown_record_topic()
			return {"body": "可以先用「出示物证」给我看这份记录。"} if topic.is_empty() else topic
		"ASK_ROLE":
			return TOPICS[npc_name].get(id, {"body": "我负责%s相关的工作，可以谈我参与的部分。" % Config.NPC_TITLES[npc_name]})
		"UNKNOWN_FACT":
			return {"body": UNKNOWN_REPLIES[npc_name]}
	if COMMON_REPLIES.has(id):
		return {"body": COMMON_REPLIES[id]}
	return TOPICS[npc_name][id]


func present(evidence_id: String) -> void:
	if shown_evidence != evidence_id:
		shown_evidence = evidence_id
		presentation_revision += 1
		for index in range(_recent_context.size() - 1, -1, -1):
			if _recent_context[index]["source_evidence_id"] != "":
				_recent_context.remove_at(index)


func shown_record_topic() -> Dictionary:
	return SHOWN_RECORD_TOPICS[npc_name].get(shown_evidence, {})
