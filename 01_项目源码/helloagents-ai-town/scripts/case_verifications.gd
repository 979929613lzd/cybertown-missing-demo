extends RefCounted

const PREVIEW := "V01_PREVIEW"
const HANDOFF := "V02_HANDOFF"

const RULES := {
	PREVIEW: {
		"title": "预览用途与实际部署",
		"action": "核对预览与部署",
		"question": "张三接到的是预览委托，日志却显示现场程序已切换。哪种解释能同时说明这两件事？",
		"direction": "带「提交与部署日志」找张三，在对话中出示后核对。",
		"sources": ["E03", "S_ZHANG"],
		"choices": {
			"V01_MANUAL_RELEASE": "张三手动发布了正式版。",
			"V01_SCOPE_AUTO": "张三为团队交付预览，定时任务把它部署到共享彩排环境。",
			"V01_NOT_DEPLOYED": "预览程序没有进入现场。"
		},
		"answer": "V01_SCOPE_AUTO",
		"hint": "对照张三接到的委托，以及日志中的「作者及合入人」和「部署方式」。",
		"finding": "张三的委托是程序预览。日志中作者及合入人是张三，部署方式是自动。两条记录分别说明了交付用途和现场如何切换。"
	},
	HANDOFF: {
		"title": "交接发起与接收",
		"action": "核对交接",
		"question": "同步记录的签核编号是空的。对照现场记录和当事人经历，正式交接到了哪一步？",
		"direction": "查看「演示同步记录」，问李四怎么发起确认、王五实际收到了什么。",
		"sources": ["E04", "S_LI", "S_WANG"],
		"choices": {
			"V02_REFUSED": "确认发过，王五拒签。",
			"V02_UNREGISTERED": "实际签过，只是编号漏填。",
			"V02_NO_CONFIRM": "李四未发出正式确认请求，也未核对交付组合。王五见过预览，但未收到正式请求，也未签核。现场讲稿仍为旧版。"
		},
		"answer": "V02_NO_CONFIRM",
		"hint": "分别核对发起方说发了什么、接收方说收到了什么，以及快照具体记录了什么。",
		"finding": "发起方李四未发正式确认请求，接收方王五未收到请求，也未签新版。现场快照显示新程序和旧讲稿并存。"
	}
}


static func matches_sources(selected: Array, required: Array) -> bool:
	if selected.size() != required.size():
		return false
	for id in required:
		if not selected.has(id):
			return false
	return true
