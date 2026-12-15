-- 二阶堂ヒロ 人格 Lua（严格按 SkillSettings.md）
-- 调用：Modular/TIMING:<时机>/LUA:nikaidou_hiro/LUAMAIN:<函数>(Self)

local SELF, TARGET, HIT_TARGET = "Self", "MainTarget", "Target"
local WF   = "WitchFactor"
local WZ   = "Wichization-NikaidouHiro"
local SHERRY_WZ = "Witchization-TachibanaSherry"
local SHERRY_MIGHT = "Might"
local SHERRY_MM    = "MonstrousMight"
local REB  = "Rebuttal"
local RW   = "Rewind"
local RWW  = "RewindWitch"
local RS   = "RitualSword"
local LAC  = "Laceration"
local COMB = "Combustion"
local PROT = "Protection"
local ADU  = "AttackDmgUp"
local STR  = "Enhancement"       -- [强壮]/Attack Power Up：攻击技能最终威力+1；回溯-魔女化复活时获得
local ATL  = "AttackUp"          -- [攻击等级提升]/Offense Level Up(AtkAdderByStack，Volatile)：与中指希斯克里夫同款，每层(强度)+1攻击等级，仅本回合
local DEF_DOWN = "DefenseDown"   -- [防御等级降低]/Defense Level Down：伪证战斗开始自挂3层
local AGI  = "Agility"           -- [迅捷]/Haste(SpeedAdderAsStack)：每层(强度)+1速度，仅本回合
local REP   = "Repose"           -- [安息]
local RMARK = "ReposeMark"       -- 安息固伤的隐形计数标记(无 iconId，叠在敌方目标上供原生 ...MaxHpRatio 脚本读取)
local PRIDE = 5                  -- bonusdmg 的傲慢罪孽编号
local SP_CORROSION = -45         -- 理智触底进入原版 E.G.O 侵蚀（精神崩溃）的阈值
local REPOSE_MAX   = 13          -- 安息满层 → 触发「魔女安息仪式」转化
local REPOSE_TEST_BASE = 0       -- 测试用基础安息层数
local DELIV  = 10497021           -- 三技能-特殊：这只是为了让你们得到解脱
local RITUAL = 10497022           -- 三技能-特殊：魔女安息仪式
local DEF_NORMAL = 10497004       -- 常态守备：普通防御
local DEF_WITCH  = 10497014       -- 魔女化守备：闪避

-- setdata 键
local D_SP        = 3001   -- 上次同步的理智值
local D_SP_INIT   = 3002   -- 理智追踪是否已初始化
local D_FIRST_WZ  = 3003   -- 是否已首次魔女化
local D_PENDING   = 3004   -- 待复活类型 0无 1回溯 2回溯魔女化
local D_REB_SKILL = 3005   -- 本回合技能反驳已施加
local D_REB_DEF   = 3006   -- 本回合守备反驳已施加
local D_EVADE     = 3007   -- 本回合闪避回理智次数
local D_WANT_DELIV  = 3009  -- 本回合「解脱」状态：0 无，1 待发放，2 已发放（重建行动槽时不再扣次数）
local D_WANT_RITUAL = 3014  -- 本回合是否转化出「魔女安息仪式」(0/1)；与解脱独立、可同回合并存
local D_DELIV_PEND = 3010  -- 待发放的「解脱」次数（击杀满3名友方魔女+1；若侵蚀则顺延下回合）
local D_REPOSE_LOCK = 3011 -- 安息仪式后：自身无法再获得[安息]
local D_REPOSE_ACC = 3012   -- 安息的累积部分：侵蚀友方 / 使用侵蚀EGO
local D_REPOSE_OWNER = 3013 -- 带「我带着一切答案」的希罗标记，供友方监听被动回找
local D_APPEAR = 3017 -- 当前外观标记：0未初始化/需强制同步，1魔女化，2常态，3安息仪式桑丘
local D_BGM_MODE = 3018 -- 本回合希罗特殊技 BGM：0无，1魔女安息，2大希王处刑曲
local D_DELIV_BGM_HELD = 3019 -- 连续可用的「解脱」是否已播过获得 BGM
local D_RITUAL_BGM_HELD = 3020 -- 连续可用的「魔女安息仪式」是否已播过获得 BGM
local D_DELIV_BGM_NEW = 3021 -- 本回合「解脱」是否刚获得
local D_RITUAL_BGM_NEW = 3022 -- 本回合「魔女安息仪式」是否刚获得
local D_IGNORE_SP_LOSS = 3023 -- 临时忽略理智下降→魔女因子（首次魔女化设-20与主动扣理智期间防双算）
local D_GUARD_SELF_BUFF = 3024 -- 本回合「伪证」自挂防降/下回合攻等提升是否已触发（每回合最多1次）
local D_LAST_HP         = 3025 -- 上次记录的体力，用于每失去5点体力+1[魔女因子]
local D_HP_LOSS_REM     = 3026 -- 体力损失余数(0..4)
local D_JUDGE_SHIELD_PCT = 3027 -- 审判开庭本回合已获得的护盾百分比(上限30)
local D_WITCH_KILLS     = 3029 -- 必须要，拯救你们：自身击杀友方“魔女”单位累计数量
local D_SLOT_BONUS      = 3030 -- 必须要，拯救你们：目标额外行动槽数(上限3)
local D_DEAD_SHERRY     = 3031 -- 必须要，拯救你们：友方橘雪莉已阵亡标记(供断缘固有效果判定)
local D_SLOT_GIVEN      = 3036 -- 必须要，拯救你们：已在 RoundStart 发放的额外行动槽数(上限3)
local ENTANGLE          = "HiroEntangle"
local SHERRY_ID         = 103971

local BGM_REPOSE = 1
local BGM_EXEC   = 2

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function st(unit, kw)  return getbuff(unit, kw, "stack") end   -- 强度/层
local function ct(unit, kw)  return getbuff(unit, kw, "turn")  end   -- 次数
local function unitdata(unit, key)
    return getdata(unit, key) or 0
end
local function data(key)
    return unitdata(SELF, key)
end

local function set_hiro_appearance(is_witch, force)
    if appearance == nil then return end
    -- 死亡单位仍会进入 AfterSlots/RoundStart 被动；此时换回主外观会把死亡动作刷新成 idle。
    -- OnDie 已把 D_APPEAR 清零，真正复活并恢复 HP 后会自然重新同步。
    if gethp(SELF, "normal") <= 0 then return end
    if is_witch then
        if not force and data(D_APPEAR) == 1 then return end
        appearance(SELF, "!custom_8172_MaouHeathclif_MainAppearance")
        setdata(SELF, D_APPEAR, 1)
    else
        if not force and data(D_APPEAR) == 2 then return end
        appearance(SELF, "!custom_8164_MaouHeathclif_DeadRabbitsAppearance")
        setdata(SELF, D_APPEAR, 2)
    end
end

local function set_hiro_ritual_appearance(force)
    if appearance == nil then return end
    if not force and data(D_APPEAR) == 3 then return end
    appearance(SELF, "!custom_1079_Sancho_BerserkAppearance")
    setdata(SELF, D_APPEAR, 3)
end

local function current_skill_id()
    if getskillid == nil then return 0 end
    if pcall == nil then return getskillid() end
    local ok, v = pcall(getskillid)
    if ok and type(v) == "number" then return v end
    return 0
end

-- getstat 安全封装：当前引擎不支持该 statName（或 pcall 缺失/getstat 抛错）时统一返回 0。
local function safestat(unit, name)
    if pcall == nil then return 0 end
    local ok, v = pcall(getstat, unit, name)
    if ok and type(v) == "number" then return v end
    return 0
end

-- 希罗专用 Modular Acquirer 封装（注册于 MainClass.acquirerDict["hiroaction"]，避免全局挂钩 getstat）。
local function safeaction(unit, name, fallback)
    if fallback == nil then fallback = 0 end
    if hiroaction == nil then return fallback end
    if pcall == nil then
        local v = hiroaction(unit, name)
        if type(v) == "number" then return v end
        return fallback
    end
    local ok, v = pcall(hiroaction, unit, name)
    if ok and type(v) == "number" then return v end
    return fallback
end

local function play_hiro_bgm(mode)
    if mode <= 0 or data(D_BGM_MODE) == mode then return end

    local ok = 0
    if mode == BGM_EXEC then
        ok = safeaction(SELF, "PlayBgmExecution")
    elseif mode == BGM_REPOSE then
        ok = safeaction(SELF, "PlayBgmRepose")
    end
    if ok == 1 then setdata(SELF, D_BGM_MODE, mode) end
end

local function play_hiro_voice(stat)
    hiroaudio(stat)
end

local function restore_hiro_bgm()
    safeaction(SELF, "RestoreBgm")
    setdata(SELF, D_BGM_MODE, 0)
end

local function play_special_bgm(got_deliv, got_ritual)
    if got_deliv then
        play_hiro_bgm(BGM_EXEC)
    elseif got_ritual then
        play_hiro_bgm(BGM_REPOSE)
    end
end

local function mark_special_bgm_grant(want, held_key, new_key)
    if want then
        if data(held_key) == 0 then setdata(SELF, new_key, 1) end
    else
        setdata(SELF, held_key, 0)
    end
end

local function play_new_special_bgm(got_deliv, got_ritual)
    local new_deliv = got_deliv and data(D_DELIV_BGM_NEW) == 1
    local new_ritual = got_ritual and data(D_RITUAL_BGM_NEW) == 1

    if got_deliv then setdata(SELF, D_DELIV_BGM_HELD, 1) end
    if got_ritual then setdata(SELF, D_RITUAL_BGM_HELD, 1) end
    play_special_bgm(new_deliv, new_ritual)
end

local function sync_hiro_defense(is_witch, refresh_visual)
    local defense_id = is_witch and DEF_WITCH or DEF_NORMAL

    -- 不走 MT 的 changedefense / SetOverrideDefense：二者都会把传入值污染到防御等级显示。
    -- DLL 侧只同步默认守备选择与已装备/残留在仪表盘里的希罗守备技能。
    if is_witch then
        safeaction(SELF, "SyncWitchDefense")
    else
        safeaction(SELF, "SyncNormalDefense")
    end
    if refresh_visual ~= false and refreshallslotvisual ~= nil then
        if pcall ~= nil then pcall(refreshallslotvisual) else refreshallslotvisual() end
    end
end

-- 「魔女单位」= 单位 keyword 列表含 "Witch"(希罗人格同款 unitKeyword)。
-- 优先走插件 C# 检测，未加载插件时回退 Modular haskey。
local function is_witch_unit(unit)
    local cw = safeaction(unit, "IsWitchUnit", -1)
    if cw >= 0 then return cw == 1 end
    if haskey == nil then return false end
    local ok, v = pcall(haskey, unit, "OR", "Witch")
    return ok and v == 1
end

-- E.G.O 侵蚀中：理智触底(-45)，把技能槽/守备交还原版侵蚀系统，魔女化换牌逻辑全部让位
local function is_corroding()
    return getsp(SELF) <= SP_CORROSION
end

local function gain_factor(n)
    if n > 0 then buff(SELF, WF, n, 0, 0) end
end

-- 「场上每有一名敌方单位计1层」：NoParts99 排除部位/核心，但**包含友方**，
-- 故必须再按阵营过滤——getunitfaction：0=敌方，1=罪人/支援(友方)。
local function enemy_count()
    local units = selecttargets("NoParts99")
    if units == nil then return 0 end
    local self_fac = (getunitfaction ~= nil) and getunitfaction(SELF) or 1
    local n = 0
    for _, u in ipairs(units) do
        local state = getunitstate(u)
        local fac = (getunitfaction ~= nil) and getunitfaction(u) or -1
        if (state == 1 or state == 2) and safestat(u, "isRetreated") ~= 1 and fac ~= -1 and fac ~= self_fac then
            n = n + 1
        end
    end
    return n
end

local function has_any_witchization(unit)
    local cw = safeaction(unit, "HasAnyWitchization", -1)
    if cw >= 0 then return cw == 1 end
    return st(unit, WZ) > 0 or st(unit, SHERRY_WZ) > 0
end

local function repose_current_count()
    local n = enemy_count()
    if has_any_witchization(SELF) then n = n + 1 end
    local allies = selecttargets("AllyExceptSelf99")
    if allies ~= nil then
        for _, u in ipairs(allies) do
            if has_any_witchization(u) then n = n + 1 end
        end
    end
    return clamp(n, 0, REPOSE_MAX)
end

local function set_repose_total_for(unit, total)
    total = clamp(total, 0, REPOSE_MAX)
    local diff = total - st(unit, REP)
    if diff ~= 0 then buff(unit, REP, diff, 0, 0) end
end

local function sync_repose_for(unit)
    if unitdata(unit, D_REPOSE_LOCK) == 1 then return end
    set_repose_total_for(unit, REPOSE_TEST_BASE + repose_current_count() + unitdata(unit, D_REPOSE_ACC))
end

local function sync_repose()
    sync_repose_for(SELF)
end

local function add_repose_acc_to(unit, n)
    if unit == nil or unitdata(unit, D_REPOSE_LOCK) == 1 or n <= 0 then return end
    setdata(unit, D_REPOSE_ACC, clamp(unitdata(unit, D_REPOSE_ACC) + n, 0, REPOSE_MAX))
    sync_repose_for(unit)
end

local function add_repose_acc(n)
    add_repose_acc_to(SELF, n)
end

local function corroding_friendly_count()
    local n = 0
    if getsp(SELF) <= SP_CORROSION then n = n + 1 end
    local allies = selecttargets("AllyExceptSelf99")
    if allies ~= nil then
        for _, u in ipairs(allies) do
            if getsp(u) <= SP_CORROSION then n = n + 1 end
        end
    end
    return n
end

local function find_repose_owner()
    if unitdata(SELF, D_REPOSE_OWNER) == 1 then return SELF end
    local allies = selecttargets("AllyExceptSelf99")
    if allies ~= nil then
        for _, u in ipairs(allies) do
            if unitdata(u, D_REPOSE_OWNER) == 1 then return u end
        end
    end
    return nil
end

-- 自身理智下降→魔女因子：
-- 通过 Modular 原生 TIMING:AfterChangeSanity 实时追踪外部理智下降，不再在 C# 中全局挂钩 BattleUnitModel.OnChangeMp。
local function sync_sp_loss()
    local cur = getsp(SELF)
    if data(D_SP_INIT) == 1 and data(D_IGNORE_SP_LOSS) == 0 then
        local lost = data(D_SP) - cur
        if lost > 0 then gain_factor(lost) end
    end
    setdata(SELF, D_SP, cur)
    setdata(SELF, D_SP_INIT, 1)
end

local function drain_sp(n)               -- 主动失去 n 理智，按实际损失给因子
    if n <= 0 then return end
    local before = getsp(SELF)
    if before <= SP_CORROSION then sync_sp_loss(); return end
    setdata(SELF, D_IGNORE_SP_LOSS, 1)
    setdata(SELF, D_SP, before)
    setdata(SELF, D_SP_INIT, 1)
    healsp(SELF, -n)
    setdata(SELF, D_IGNORE_SP_LOSS, 0)
    local after = getsp(SELF)
    if before > after then gain_factor(before - after) end
    setdata(SELF, D_SP, after)
    setdata(SELF, D_SP_INIT, 1)
end

local function heal_self_sp(n)           -- 恢复理智（不给因子），重同步
    if n <= 0 then return end
    healsp(SELF, n)
    setdata(SELF, D_SP, getsp(SELF))
    setdata(SELF, D_SP_INIT, 1)
end

-- 施加反驳：夹取到最大 5
local function inflict_rebuttal(unit, amount)
    local room = 5 - st(unit, REB)
    local add = clamp(amount, 0, room)
    if add > 0 then buff(unit, REB, add, 0, 0) end
end

-- 致命伤害触发[回溯]/[回溯-魔女化]后消耗层数 → +30 因子/层。
-- 首次魔女化时的[回溯]→[回溯-魔女化]是转化，不走这里。
local function lose_rewind(kw, n)
    if n <= 0 then return end
    buff(SELF, kw, -n, 0, 0)
    if kw == RW or kw == RWW then gain_factor(30 * n) end
end

local function clear_stagger()
    deactivebreak(SELF, -1, true)
    breakrecover(SELF)
end

local function clear_negatives()
    destroybuff(SELF, "Negative", 0, 99, 1)
end

local function is_indiscriminate_id(id)
    return id == 10497032 or id == 10497033
end

local function each_unit(fn)
    fn(SELF)
    local allies = selecttargets("AllyExceptSelf99")
    if allies ~= nil then
        for _, u in ipairs(allies) do fn(u) end
    end
    local enemies = selecttargets("Enemy99")
    if enemies ~= nil then
        for _, u in ipairs(enemies) do fn(u) end
    end
end

------------------------------------------------------------------
-- 被动：大魔女的诅咒
------------------------------------------------------------------

-- 遭遇开始初始化理智与体力追踪（EncounterStart）
function hiro_curse_es()
    setdata(SELF, D_IGNORE_SP_LOSS, 0)
    setdata(SELF, D_SP, getsp(SELF))
    setdata(SELF, D_SP_INIT, 1)
    setdata(SELF, D_LAST_HP, gethp(SELF, "normal"))
    setdata(SELF, D_HP_LOSS_REM, 0)
    -- 初始入场即常态外观，避免第 1 回合无意义重调一次 appearance()
    setdata(SELF, D_APPEAR, 2)
end

-- 每失去5点体力，获得1层[魔女因子]（AfterChangeHP）
function hiro_hp_loss_factor()
    local cur = gethp(SELF, "normal")
    local prev = data(D_LAST_HP)
    setdata(SELF, D_LAST_HP, cur)
    if prev <= 0 then return end
    local loss = prev - cur
    if loss <= 0 then return end
    local total = data(D_HP_LOSS_REM) + loss
    local gain = math.floor(total / 5)
    setdata(SELF, D_HP_LOSS_REM, total % 5)
    if gain > 0 then gain_factor(gain) end
end

-- 理智变化后实时同步魔女因子（AfterChangeSanity）
function hiro_after_change_sanity()
    sync_sp_loss()
end

-- 命中+2（OnSucceedAttack）
function hiro_hit()
    gain_factor(2)
end

function hiro_gain_factor_1()
    gain_factor(1)
end

function hiro_gain_factor_2()
    gain_factor(2)
end

-- 首次魔女化效果
local function first_witchization()
    if data(D_FIRST_WZ) == 1 then return end
    setdata(SELF, D_FIRST_WZ, 1)

    local sp = getsp(SELF)
    if sp > -20 then                          -- 理智设为 -20（仅下调；按 spec 不因此效果获得[魔女因子]）
        setdata(SELF, D_IGNORE_SP_LOSS, 1)
        setdata(SELF, D_SP, sp)
        healsp(SELF, -20 - sp)
        setdata(SELF, D_IGNORE_SP_LOSS, 0)
        setdata(SELF, D_SP, getsp(SELF))      -- 同步追踪值，避免随后 sync_sp_loss 把这次下降算成因子
        setdata(SELF, D_SP_INIT, 1)
    end

    clear_stagger()                          -- 清除所有混乱条

    local rw = st(SELF, RW)                   -- 回溯 → 回溯-魔女化
    if rw > 0 then
        buff(SELF, RW, -rw, 0, 0)
        buff(SELF, RWW, rw, 0, 0)
    end
    -- 死亡回溯：当自身首次进入[魔女化]状态，若不带有[回溯-魔女化]，则获得1层[回溯-魔女化]
    if st(SELF, RWW) == 0 then
        buff(SELF, RWW, 1, 0, 0)
    end
    if st(SELF, RWW) > 0 then
        setimmortal(1)
    end

    buff(SELF, RS, 1, 0, 0)                   -- 获得仪礼剑
    play_hiro_voice("HiroPlayVoiceFirstWitch")
end

-- 魔女化触发与状态维持（RoundStart）
function hiro_curse_rs()
    setdata(SELF, D_REB_SKILL, 0)
    setdata(SELF, D_REB_DEF, 0)
    setdata(SELF, D_EVADE, 0)
    setdata(SELF, D_GUARD_SELF_BUFF, 0)
    setdata(SELF, D_JUDGE_SHIELD_PCT, 0)

    -- 先结算致命伤的回溯，再允许魔女化把普通回溯转换掉（严格以 C# 实触发标记 D_PENDING 为准）。
    if data(D_PENDING) ~= 0 then
        hiro_revive()
    end

    -- 按当前回溯状态重设免死（RoundStart 主动清）：Immortal 时机在"已免死"时不再触发，
    -- 不在此处重置则 setimmortal(1) 会在失去回溯后粘连 → 永不死亡（锁血老 bug）。
    if st(SELF, RWW) > 0 or st(SELF, RW) > 0 then setimmortal(1) else setimmortal(0) end

    sync_sp_loss()                           -- 自身外部理智损失 → 因子（兜底同步）

    -- 首次触发魔女化：理智≤-20 或 魔女因子≥50
    if st(SELF, WZ) == 0 and data(D_FIRST_WZ) == 0 then
        if getsp(SELF) <= -20 or st(SELF, WF) >= 50 then
            buff(SELF, WZ, 1, 0, 0)
            first_witchization()
        end
    end

    -- 魔女化状态维持
    local w = st(SELF, WZ)
    set_hiro_appearance(w > 0)
    if w > 0 then
        if getsp(SELF) > 0 then drain_sp(getsp(SELF)) end          -- 理智不高于0
        drain_sp(clamp(math.floor(w / 4), 0, 15))                  -- 回合开始降(层/4)理智
        -- 回合开始：获得(层/20)层[攻击等级提升](≤5)与[迅捷](≤3)，均为本回合关键词Buff，不累积
        -- (数值放强度字段、turn=0；施加[迅捷]后须 refreshspeed 才即时改速度，与原版/Vespa一致)
        local stacks = math.floor(w / 20)
        local lvl  = clamp(stacks, 0, 5)
        local agi  = clamp(stacks, 0, 3)
        if lvl > 0 then buff(SELF, ATL, lvl, 0, 0) end
        if agi > 0 then buff(SELF, AGI, agi, 0, 0); refreshspeed(SELF) end
        -- 物理三抗封顶到×0.5(耐性)已并入 [Wichization-NikaidouHiro] buff 本体
        -- (ability OverwriteAtkResistResultIfHigher value0.5，原版 KnightBless 同款)，
        -- 只要魔女化在身就生效，无需每回合单独再给抗性 buff。
    end

    sync_hiro_defense(w > 0, false)
end

-- 回合结束魔女化层数增长 + 结算魔女闪避指定友方的强制-45理智（EndBattle）
function hiro_curse_eb()
    safeaction(SELF, "FlushEvadeAllyCorrosion")
    if st(SELF, WZ) > 0 then
        buff(SELF, WZ, 1 + math.floor(st(SELF, WF) / 10), 0, 0)
    end
end

local function replace_slot_if_diff(from_id, to_id)
    if from_id ~= to_id then
        skillslotreplace("All", from_id, to_id)
    end
end

-- 行动槽阶段：加算↔减算↔无差别 技能替换（AfterSlots）
function hiro_skill_phase()
    local w = st(SELF, WZ)
    set_hiro_appearance(w > 0)
    if w > 0 then
        local s1, s2, s3 = 10497011, 10497012, 10497013
        if w >= 100 then s2, s3 = 10497032, 10497033 end
        -- 全槽：把 基础/无差别/残留特殊 统一成对应魔女技能（跳过同 ID 替换避免每回合重建 SkillModel）
        replace_slot_if_diff(10497001, s1)
        replace_slot_if_diff(10497011, s1)
        replace_slot_if_diff(10497031, s1)
        replace_slot_if_diff(10497002, s2)
        replace_slot_if_diff(10497012, s2)
        replace_slot_if_diff(10497032, s2)
        replace_slot_if_diff(10497003, s3)
        replace_slot_if_diff(10497013, s3)
        replace_slot_if_diff(10497033, s3)
        replace_slot_if_diff(DELIV, s1)     -- 清掉残留的特殊技能(下面只在最左槽重新放)
        replace_slot_if_diff(RITUAL, s1)
    else
        replace_slot_if_diff(10497011, 10497001)
        replace_slot_if_diff(10497031, 10497001)
        replace_slot_if_diff(10497012, 10497002)
        replace_slot_if_diff(10497032, 10497002)
        replace_slot_if_diff(10497013, 10497003)
        replace_slot_if_diff(10497033, 10497003)
        replace_slot_if_diff(DELIV, 10497001)
        replace_slot_if_diff(RITUAL, 10497001)
    end

    -- 两种形态共用发放顺序。AfterSlots 可能重建同一回合的牌，仅首次成功时扣一次。
    local deliv = data(D_WANT_DELIV)
    local got_deliv = deliv > 0 and safeaction(SELF, "ReplaceDeliverance") == 1
    if got_deliv and deliv == 1 then
        setdata(SELF, D_DELIV_PEND, math.max(0, data(D_DELIV_PEND) - 1))
        setdata(SELF, D_WANT_DELIV, 2)
    end
    local got_ritual = data(D_WANT_RITUAL) == 1 and safeaction(SELF, "ReplaceRitual") == 1
    play_new_special_bgm(got_deliv, got_ritual)
    sync_hiro_defense(w > 0)
end

------------------------------------------------------------------
-- 被动：死亡回溯（免死 + 复活）
------------------------------------------------------------------

-- 致命伤害时保命并标记待复活（Immortal）
function hiro_immortal()
    if st(SELF, RWW) > 0 or st(SELF, RW) > 0 then
        setimmortal(1)
    else
        setimmortal(0)
        setdata(SELF, D_PENDING, 0)
    end
end

-- 下回合开始复活（RoundStart）。仅在 C# HiroRewindImmortalityPatch 真正触发免死并置位 D_PENDING 后生效。
function hiro_revive()
    local pending = data(D_PENDING)
    if pending == 0 then return end

    if pending == 2 then
        healhp(SELF, "100%")
        clear_stagger()
        clear_negatives()
        buff(SELF, STR, 1, 0, 0)
        lose_rewind(RWW, 1)
    else
        local pct = clamp(st(SELF, WF) + 30, 0, 80)
        healhp(SELF, tostring(pct) .. "%")
        clear_stagger()
        clear_negatives()
        lose_rewind(RW, 1)
    end
    setdata(SELF, D_PENDING, 0)
end

------------------------------------------------------------------
-- 被动：审判开庭
------------------------------------------------------------------

function hiro_ritual_keep_form()
    if current_skill_id() == RITUAL then set_hiro_appearance(st(SELF, WZ) > 0, true) end
end

function hiro_judge_clash()
    hiro_ritual_keep_form()
    if st(TARGET, REB) > 0 then clash(2) end
end

-- 审判开庭：希罗命中带[反驳]单位时，获得体力上限(目标反驳层数)%护盾（每回合最多30%）
function hiro_judge_shield()
    local reb = st(HIT_TARGET, REB)
    if reb <= 0 then return end
    local used = data(D_JUDGE_SHIELD_PCT)
    local pct = clamp(reb, 0, 30 - used)
    if pct <= 0 then return end
    setdata(SELF, D_JUDGE_SHIELD_PCT, used + pct)
    local amt = math.floor(gethp(SELF, "max") * pct / 100)
    if amt > 0 then shield(SELF, amt) end
end

------------------------------------------------------------------
-- 被动：必须要，拯救你们（97501007）
------------------------------------------------------------------

local function sync_save_you_sp_floor()
    if gatesp == nil then return end
    local count = 0
    local allies = selecttargets("AllyExceptSelf99")
    if allies ~= nil then
        for _, u in ipairs(allies) do
            local state = getunitstate(u)
            if (state == 1 or state == 2) and gethp(u, "normal") > 0 and safestat(u, "isRetreated") ~= 1 and is_witch_unit(u) then
                count = count + 1
            end
        end
    end
    local floor_sp = clamp(-45 + count, -45, 0)
    gatesp(SELF, "Min", floor_sp)
end

function hiro_save_you_es()
    setdata(SELF, D_WITCH_KILLS, 0)
    setdata(SELF, D_SLOT_BONUS, 0)
    setdata(SELF, D_SLOT_GIVEN, 0)
    setdata(SELF, D_DEAD_SHERRY, 0)
    sync_save_you_sp_floor()
end

function hiro_save_you_rs()
    sync_save_you_sp_floor()
    local target_bonus = data(D_SLOT_BONUS)
    local given = data(D_SLOT_GIVEN)
    while given < target_bonus do
        if stageextraslot ~= nil then stageextraslot(1, "add") end
        if skillslotgive ~= nil then skillslotgive(SELF) end
        given = given + 1
    end
    setdata(SELF, D_SLOT_GIVEN, given)
end

-- OnOtherDie：Target = 阵亡单位，Killer = 击杀者
function hiro_on_other_die()
    if getunitfaction == nil then return end
    if getunitfaction("Target") ~= getunitfaction(SELF) then return end
    if not is_witch_unit("Target") then return end

    sync_save_you_sp_floor()

    -- 先置位具体阵亡魔女的效果标记，再叠加[断缘]，确保 BuffInfo.UpdateString 当场把实际效果文本追加入描述
    if getid ~= nil and getid("Target") == SHERRY_ID then
        setdata(SELF, D_DEAD_SHERRY, 1)
    end

    -- 每有1名友方“魔女”单位阵亡，获得1层[断缘]（与蜘蛛巢之刃良秀同款单一Buff叠加）
    buff(SELF, ENTANGLE, 1, 0, 0)

    -- 自身击杀友方“魔女”计数：每3名行动槽+1（最多+3，于下回合RoundStart发放）并触发一次「解脱」
    local is_self_killer = false
    if sameunit ~= nil then
        local ok, v = pcall(sameunit, SELF, "Killer")
        if ok and v == 1 then is_self_killer = true end
    end
    if not is_self_killer then return end

    local kills = data(D_WITCH_KILLS) + 1
    setdata(SELF, D_WITCH_KILLS, kills)
    if kills % 3 == 0 then
        local bonus = data(D_SLOT_BONUS)
        if bonus < 3 then
            setdata(SELF, D_SLOT_BONUS, bonus + 1)
        end
        setdata(SELF, D_DELIV_PEND, data(D_DELIV_PEND) + 1)
    end
end

-- 受击伤害修正（审判开庭+20% / 安息±2% / 侵蚀EGO-80%）已迁至 C# HiroChangeTakeDamagePatch，
-- 避免 Modular 5.4.0 PacketChangeTakeDamage 导致 Lua ChangeTakeDamage 失效。

------------------------------------------------------------------
-- 被动：恐怕，再也回不去了（持有 暴怒×2 傲慢×2）
------------------------------------------------------------------

function hiro_fear_rs()
    if st(SELF, WZ) == 0 or st(SELF, RWW) > 0 then return end

    if getsp(SELF) < 0 then
        buff(SELF, PROT, 1, 0, 0)
        buff(SELF, ADU, 1, 0, 0)
    end
    local a = selecttargets("AllyExceptSelf99")
    if a == nil then return end
    for _, u in ipairs(a) do
        healsp(u, -5)
        if getsp(u) < 0 then
            buff(u, PROT, 1, 0, 0)
            buff(u, ADU, 1, 0, 0)
        end
    end
end

------------------------------------------------------------------
-- 支援被动：除掉邪恶（持有 暴怒×5）
------------------------------------------------------------------

function hiro_support_clash()
    if safeaction(SELF, "CanSupportClash") ~= 1 then return end
    clash(1)
    dmgmult(10)
end

------------------------------------------------------------------
-- 技能：使用时威力 + 各技能专属效果（WhenUse）
------------------------------------------------------------------

function hiro_power()
    local id = current_skill_id()
    local dmg_add = 0

    if id == 10497001 then
        -- 烧伤+流血硬币威力由 C# HiroStatusSumPowerPatch 计算
    elseif id == 10497002 then
        if st(TARGET, REB) > 0 then dmg_add = dmg_add + 20 end
    elseif id == 10497003 then
        gain_factor(5)
        local reb = st(TARGET, REB)
        if reb > 0 then
            makeunbreakable(99)
            dmg_add = dmg_add + clamp(reb * 8, 0, 40)
        end
    elseif id == 10497011 or id == 10497031 then
        drain_sp(clamp(3 + math.floor(st(SELF, WZ) / 15), 0, 6))
    elseif id == 10497012 or id == 10497032 then
        local reb = st(TARGET, REB)
        if reb > 0 then dmg_add = dmg_add + clamp(reb * 6, 0, 30) end
        drain_sp(clamp(4 + math.floor(st(SELF, WZ) / 15), 0, 8))
    elseif id == 10497013 or id == 10497033 then
        local reb = st(TARGET, REB)
        if reb > 0 then dmg_add = dmg_add + clamp(reb * 8, 0, 40) end
        drain_sp(clamp(5 + math.floor(st(SELF, WZ) / 15), 0, 10))
    elseif id == 10497021 then
        -- 解脱：获得10层魔女化；不降低理智
        setdata(SELF, D_DELIV_BGM_HELD, 0)
        setdata(SELF, D_DELIV_BGM_NEW, 0)
        buff(SELF, WZ, 10, 0, 0)
    elseif id == 10497022 then
        -- 安息仪式：消耗[仪礼剑]+100%伤害；消耗所有[安息]每层+1基础(最多13)；
        -- 失理智(最多15、不低于-40)。[魔女因子]消耗与按各目标生命上限追加固定伤害在硬币 I 命中时由 C# hiroritualhit() 结算。
        if st(SELF, RS) > 0 then
            destroybuff(SELF, RS, 0, 99, 1)
            dmg_add = dmg_add + 100
        end
        local rep = st(SELF, REP)
        if rep > 0 then
            base(clamp(rep, 0, 13))
            buff(SELF, REP, -rep, 0, 0)
            setdata(SELF, D_REPOSE_ACC, 0)
        end
        local d = clamp(5 + math.floor(st(SELF, WZ) / 5), 0, 15)
        local cur = getsp(SELF)
        if cur - d < -40 then d = cur + 40 end          -- 不低于 -40
        if d > 0 then drain_sp(d) end
    end

    -- Modular ConsequenceDmgMult 是覆写而非累加，故汇总后统一调用一次 dmgmult()
    if dmg_add ~= 0 then dmgmult(dmg_add) end
end

function hiro_voice_skill()
    local id = current_skill_id()
    if id == 10497001 then
        play_hiro_voice("HiroPlayVoiceNormalS1")
    elseif id == 10497002 then
        play_hiro_voice("HiroPlayVoiceNormalS2")
    elseif id == 10497011 or id == 10497031 then
        play_hiro_voice("HiroPlayVoiceWitchS1")
    elseif id == 10497012 or id == 10497032 then
        play_hiro_voice("HiroPlayVoiceWitchS2")
    elseif id == 10497013 or id == 10497033 then
        play_hiro_voice("HiroPlayVoiceWitchS3")
    elseif id == DELIV then
        play_hiro_voice("HiroPlayVoiceDeliverance")
    elseif id == RITUAL then
        play_hiro_voice("HiroPlayVoiceReposeRitual")
    end
end

function hiro_on_die_state()
    -- 死亡后重置外观缓存，确保复活/下回合重新同步主外观。
    setdata(SELF, D_APPEAR, 0)
end

-- 用牌前按「实际发动瞬间」的魔女化状态确定技能（BeforeUse）。
-- 仪表盘上选定的技能可能在本回合较早的「魔女安息仪式」后已经过期，
-- 因此这里必须同时处理常态→魔女化与魔女化→常态两个方向。
function hiro_before_use()
    local w = st(SELF, WZ)
    local id = current_skill_id()
    if id == RITUAL then hiro_ritual_keep_form(); return end

    if w <= 0 then
        -- 「解脱」由 DLL 的 IsActionable 补丁取消整次行动；绝不替换成常态三技能。
        -- 正常情况下该行动不会进入 BeforeUse，这里只保留防御性返回。
        if id == DELIV then
            return
        elseif id == 10497011 or id == 10497031 then
            changeskill(10497001)
        elseif id == 10497012 or id == 10497032 then
            changeskill(10497002)
        elseif id == 10497013 or id == 10497033 then
            changeskill(10497003)
        end
        return
    end

    if id == DELIV then return end   -- 允许发动解脱
    local s1, s2, s3 = 10497011, 10497012, 10497013
    if w >= 100 then s2, s3 = 10497032, 10497033 end
    if id == 10497001 or id == 10497011 or id == 10497031 then
        if id ~= s1 then changeskill(s1) end
    elseif id == 10497002 or id == 10497012 or id == 10497032 then
        if id ~= s2 then changeskill(s2) end
    elseif id == 10497003 or id == 10497013 or id == 10497033 then
        if id ~= s3 then changeskill(s3) end
    end
end

-- 拼点胜利施加反驳（自身的所有基础攻击技能每回合最多1次）
function hiro_rebuttal_skill()
    if data(D_REB_SKILL) == 0 then
        inflict_rebuttal(TARGET, 1)
        setdata(SELF, D_REB_SKILL, 1)
    end
end

-- 三技能攻击后：-10理智（EndSkill）
function hiro_skill3_after()
    drain_sp(10)
end

-- 硬币：目标带反驳→追加30%傲慢伤害（OnSucceedAttack 使用 HIT_TARGET 以支持多目标）
function hiro_pride_bonus()
    if st(HIT_TARGET, REB) > 0 then
        local dmg = getdmg()
        if dmg > 0 then bonusdmg(HIT_TARGET, math.floor(dmg * 0.3), -1, PRIDE) end
    end
end

-- 常态 S1 硬币 I/II、常态 S3 硬币 III：目标带[反驳]时额外施加流血/烧伤层数（次数）
function hiro_s1_c1_reb()
    if st(HIT_TARGET, REB) > 0 then buff(HIT_TARGET, LAC, 0, 2, 0) end
end

function hiro_s1_c2_reb()
    if st(HIT_TARGET, REB) > 0 then buff(HIT_TARGET, COMB, 0, 2, 0) end
end

function hiro_s3_c3_reb()
    if st(HIT_TARGET, REB) > 0 then
        buff(HIT_TARGET, LAC, 0, 1, 0)
        buff(HIT_TARGET, COMB, 0, 1, 0)
    end
end

------------------------------------------------------------------
-- 守备技能
------------------------------------------------------------------

-- 伪证：无回溯与回溯-魔女化时，获得最大生命30%护盾
function hiro_guard_shield()
    if st(SELF, RW) > 0 or st(SELF, RWW) > 0 then return end
    local amt = math.floor(gethp(SELF, "max") * 0.3)
    if amt > 0 then shield(SELF, amt) end
end

-- 伪证·战斗开始：使自身获得3层[防御等级降低]，下回合获得3层[攻击等级提升]（每回合最多1次）
function hiro_guard_self_buff()
    if data(D_GUARD_SELF_BUFF) == 0 then
        buff(SELF, DEF_DOWN, 3, 0, 0)
        buff(SELF, ATL, 3, 0, 1)
        setdata(SELF, D_GUARD_SELF_BUFF, 1)
    end
end

-- 守备：战斗开始指定敌方单位时，施加3反驳（每回合最多1次）
function hiro_rebuttal_guard()
    if getunitfaction ~= nil and getunitfaction(TARGET) == getunitfaction(SELF) then return end
    if data(D_REB_DEF) == 0 then
        inflict_rebuttal(TARGET, 3)
        setdata(SELF, D_REB_DEF, 1)
    end
end

-- 由我来拯救：每25魔女化 基础威力+1（最多4）
function hiro_witch_guard_power()
    base(clamp(math.floor(st(SELF, WZ) / 25), 0, 4))
end

-- 由我来拯救·战斗开始：理智<-20则恢复10
function hiro_def_witch_start()
    if getsp(SELF) < -20 then heal_self_sp(10) end
end

-- 由我来拯救·闪避成功：回5理智（每回合≤3次，不超过-10）
function hiro_evade()
    local n = data(D_EVADE)
    if n >= 3 or getsp(SELF) >= -10 then return end
    heal_self_sp(clamp(-10 - getsp(SELF), 0, 5))
    setdata(SELF, D_EVADE, n + 1)
end

-- 由我来拯救·战斗开始：若指定友方单位，登记回合结束理智降至-45（每回合最多2次，不取消本技能）
function hiro_def_witch_ally_start()
    if getunitfaction == nil then return end
    if getunitfaction(TARGET) ~= getunitfaction(SELF) then return end
    if sameunit ~= nil and sameunit(SELF, TARGET) == 1 then return end
    safeaction(TARGET, "QueueEvadeAllyCorrosion")
end

------------------------------------------------------------------
-- 被动：我带着一切答案回到今天（安息获取 + 特殊技能转化）
------------------------------------------------------------------

-- 遭遇开始：重置累积安息，只同步敌方数/魔女化友方数这类当前场况。
function hiro_repose_es()
    if data(D_REPOSE_LOCK) == 1 then return end
    setdata(SELF, D_REPOSE_OWNER, 1)
    setdata(SELF, D_REPOSE_ACC, 0)
    sync_repose()
end

-- 回合开始：①安息获取(侵蚀友方数)；②决定本回合三技能槽转化(解脱/安息仪式)。
-- 转化在 hiro_skill_phase(AfterSlots) 应用——RoundStart 早于 AfterSlots，D_WANT_* 先设后读。
-- 侵蚀回合不转化(避免卡顿)；解脱若因侵蚀延后，则下回合再给。解脱与安息仪式两条件独立、可同回合并存。
function hiro_answer_rs()
    restore_hiro_bgm()
    setdata(SELF, D_WANT_DELIV, 0)
    setdata(SELF, D_WANT_RITUAL, 0)
    setdata(SELF, D_DELIV_BGM_NEW, 0)
    setdata(SELF, D_RITUAL_BGM_NEW, 0)

    local repose_locked = data(D_REPOSE_LOCK) == 1
    if not repose_locked then
        add_repose_acc(corroding_friendly_count())
        sync_repose()
    end

    local pend_deliv = data(D_DELIV_PEND)
    local want_deliv = pend_deliv > 0
    local want_ritual = not repose_locked and st(SELF, REP) >= REPOSE_MAX

    if is_corroding() then
        mark_special_bgm_grant(want_deliv, D_DELIV_BGM_HELD, D_DELIV_BGM_NEW)
        mark_special_bgm_grant(want_ritual, D_RITUAL_BGM_HELD, D_RITUAL_BGM_NEW)
        return
    end
    -- 解脱：由「必须要，拯救你们」每击杀3名友方魔女累积 D_DELIV_PEND 发放（侵蚀时顺延下回合）
    if want_deliv then
        setdata(SELF, D_WANT_DELIV, 1)
        setdata(SELF, D_DELIV_BGM_NEW, 1)
    else
        setdata(SELF, D_DELIV_BGM_HELD, 0)
    end
    -- 安息仪式：[安息]≥13(独立判定，可与解脱同回合并存→两个特殊三技能)
    if not repose_locked and st(SELF, REP) >= REPOSE_MAX then
        setdata(SELF, D_WANT_RITUAL, 1)
    end
    mark_special_bgm_grant(data(D_WANT_RITUAL) == 1, D_RITUAL_BGM_HELD, D_RITUAL_BGM_NEW)
end

function hiro_bgm_eb()
    restore_hiro_bgm()
end

-- 安息仪式·攻击后：解除所有单位[魔女化]（若解除雪莉魔女化则同步将[怪力]折回[力]），自身此后无法再获得[安息]。
function hiro_ritual_after()
    setdata(SELF, D_RITUAL_BGM_HELD, 0)
    setdata(SELF, D_RITUAL_BGM_NEW, 0)
    each_unit(function(u)
        local had_sherry_wz = st(u, SHERRY_WZ) > 0
        destroybuff(u, WZ, 0, 99, 1)
        destroybuff(u, SHERRY_WZ, 0, 99, 1)
        destroybuff(u, RMARK, 0, 99, 1)
        if had_sherry_wz then
            local mm_s = st(u, SHERRY_MM)
            local mm_c = ct(u, SHERRY_MM)
            if mm_s > 0 or mm_c > 0 then
                buff(u, SHERRY_MM, -mm_s, -mm_c, 0)
                buff(u, SHERRY_MIGHT, mm_s, mm_c, 0)
            end
        end
    end)
    setdata(SELF, D_REPOSE_LOCK, 1)
    -- 攻击后：若理智<0，恢复至0，并按此前与0的差值额外恢复(每相差1点+1)→最终理智=原值的相反数。
    -- (上面已解除[魔女化]，其 CantRecoverMpOverValue:0 封顶随之解除，理智可回到0以上。)
    local sp = getsp(SELF)
    if sp < 0 then heal_self_sp(-sp * 2) end
end
