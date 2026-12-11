"""数据模型定义"""

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, StringConstraints


class CaseContextTopic(BaseModel):
    model_config = ConfigDict(extra="forbid")

    topic_id: str = Field(min_length=1, max_length=40)
    source_evidence_id: str = Field(default="", max_length=8)


class CaseChatIdentity(BaseModel):
    model_config = ConfigDict(extra="forbid")

    case_id: Literal["DEMO_VERSION"]
    case_instance_id: str = Field(min_length=1, max_length=64)
    npc_id: Literal["NPC_ZHANG", "NPC_LI", "NPC_WANG"]
    dialogue_id: str = Field(min_length=1, max_length=64)
    request_id: str = Field(min_length=1, max_length=64)
    context_revision: int = Field(ge=0, le=2_147_483_647, strict=True)
    content_version: str = Field(min_length=1, max_length=96)


class CaseChatRequest(CaseChatIdentity):
    phase: Literal["INVESTIGATING"]
    shown_evidence_id: Literal["", "E01", "E02", "E03", "E04"] = ""
    recent_context: list[CaseContextTopic] = Field(default_factory=list, max_length=3)
    message: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=300)]


class CaseChatResponse(CaseChatIdentity):
    status: Literal["ok", "clarify", "fallback"]
    intent_ids: list[str] = Field(default_factory=list, max_length=2)
    reason_code: str = ""
from typing import Dict, List, Optional
from datetime import datetime

class ChatRequest(BaseModel):
    """单个NPC对话请求"""
    npc_name: str = Field(..., description="NPC名称")
    message: str = Field(..., description="玩家消息")
    
    class Config:
        json_schema_extra = {
            "example": {
                "npc_name": "张三",
                "message": "你好,你在做什么?"
            }
        }

class ChatResponse(BaseModel):
    """单个NPC对话响应"""
    npc_name: str = Field(..., description="NPC名称")
    npc_title: str = Field(..., description="NPC职位")
    message: str = Field(..., description="NPC回复")
    success: bool = Field(default=True, description="是否成功")
    timestamp: Optional[datetime] = Field(default_factory=datetime.now, description="时间戳")
    
    class Config:
        json_schema_extra = {
            "example": {
                "npc_name": "张三",
                "npc_title": "Python工程师",
                "message": "你好!我正在写代码,调试一个多智能体系统的bug。",
                "success": True
            }
        }

class NPCInfo(BaseModel):
    """NPC信息"""
    name: str = Field(..., description="NPC名称")
    title: str = Field(..., description="NPC职位")
    location: str = Field(..., description="NPC位置")
    activity: str = Field(..., description="当前活动")
    available: bool = Field(default=True, description="是否可对话")

class NPCStatusResponse(BaseModel):
    """NPC状态响应"""
    dialogues: Dict[str, str] = Field(..., description="NPC当前对话内容")
    last_update: Optional[datetime] = Field(None, description="上次更新时间")
    next_update_in: int = Field(..., description="下次更新倒计时(秒)")
    
    class Config:
        json_schema_extra = {
            "example": {
                "dialogues": {
                    "张三": "终于把这个bug修复了,测试通过!",
                    "李四": "下周的产品评审会需要准备一下资料。",
                    "王五": "这个界面的配色方案还需要优化一下。"
                },
                "last_update": "2024-01-15T10:30:00",
                "next_update_in": 25
            }
        }

class NPCListResponse(BaseModel):
    """NPC列表响应"""
    npcs: List[NPCInfo] = Field(..., description="NPC列表")
    total: int = Field(..., description="NPC总数")

