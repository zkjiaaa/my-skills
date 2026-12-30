---
name: article-structure-advisor
description: >-
  Guides the user to select the right article structure before drafting or
  restructuring formal Chinese business, product, operational, or technical
  documents. Proactively diagnoses the reader, desired action, and cognitive
  bias, then prompts the user to choose among 8 proven structures (Inverted
  Pyramid, Onion/Evidence-First, SCQA, Multi-Option Trade-off Matrix, Funnel
  Diagnosis, First-Principles Equation, Now-Next-Later Roadmap, Red/Blue
  Pre-mortem) or a nested hybrid before writing, and enforces data-first
  objectivity and consistent financial baselines. Use whenever the user asks to
  write, draft, reorganize, restructure, or optimize an article, decision
  report, cost/ROI analysis, proposal, retrospective, policy explainer,
  roadmap, or turn multi-turn discussions into a formal document. Do not use
  for short chat Q&A, pure sentence-level typo/wording polish that keeps the
  original structure intact, or domain-locked templates already covered by
  dedicated skills (product-research-report, oa-task-create,
  version-update-log, feishu-milestone-sync).
---

# 正式文章与商业文档结构选型顾问（Article Structure Advisor）

核心职责：**在动笔写长文、汇报、评估报告或重构旧稿前，先停 10 秒帮用户诊断「谁看、看完要做什么动作」，主动提醒并让用户从 8 大黄金结构中拍板骨架**，再按数据先行与同口径红线成稿，避免“写了几百行才发现顺序不对、说服力不够”。

需要具体章节模板、表头示范与反例避坑时，按需读取：[references/structure-catalog.md](./references/structure-catalog.md)。

---

## 一、核心铁律：动笔前必做「读者诊断 + 结构选型提醒」

**严禁在未确认文章结构时直接倾倒几百行长文。**

1. **先做 2 句快速诊断**：提炼本次写作的 `① 目标读者`（老板拍板 / 跨部门协同 / 研发财务复核 / 团队科普）与 `② 核心目的 / 是否存在预设滤镜`（30 秒看总账 / 破除外部宣传光环 / 向上要预算 / 多方案选型 / 复盘抓瓶颈 / 讲透复杂规则 / 排优先级 / 防大坑）。
2. **主动弹出 3～4 个候选结构请用户勾选**：
   - 在支持 `ask_question` 工具的客户端中，**优先调用 `ask_question`** 发起单选确认；无该工具时直接输出 3～4 个编号选项请用户回复序号。
   - **选项排序规则**：把最契合当前场景的 1 个骨架放第 1 项并标注 `(Recommended)`，随后列出 2～3 个风格反差明显的备选结构（含「外层主骨架 + 局部子结构」组合），每项用 **1 句大白话**写清适用理由与取舍。
   - **同步确认篇幅档位**（如尚未明确）：`汇报精简版（3～5 分钟速读）` vs `完整备查底稿版（全量明细与出处）` vs `双版本配套`。
3. **唯一免问例外**：仅当用户已明确指定结构（如“直接用倒金字塔写”）或显式授权（“不用问直接出稿”）时，直接按最优骨架落笔，并在回复首行用 1 句话交代所选结构及理由。

---

## 二、8 大黄金文章结构速查矩阵（10 秒对号入座）

| 结构类型 | 最适合的场景与读者状态 | 核心骨架链路 | 一句话心法 |
|---|---|---|---|
| **1. 倒金字塔 · 总账封顶型** | 领导很忙、背景已熟，纯算账/预算审批/30 秒拍板 | 30 秒结论框 → 同口径全包总账表封顶 → 分项明细拆解 → 隐性约束 | 先给结论和总表，分项明细往下沉 |
| **2. 剥洋葱 · 证据递进型** | 外部宣传光环强或团队有分歧，需要**扭转固有认知** | 摆底牌硬门槛 → 查本行业实证 → 调第三方硬账单佐证 → 算自家回本账 → 水到渠成落决策 | 顺着求证路径摆硬数据，带读者自己得出结论 |
| **3. SCQA 冲突驱动型** | 现状温水煮青蛙，需要**推动变革、立项要预算/要人手** | S 稳态背景 → C 外部剧变/内部痛点冲突 → Q 核心难题 → A 破局方案与投入收益 | 先让读者感受到痛，再端出解药 |
| **4. 多方案权衡矩阵（Option PK）** | 技术选型、供应商比价、路线二选一/三选一 | 决策目标与硬红线 → 3～4 个真实方案（含保持现状）→ 同口径横向 PK 表 → 推荐方案及代价 | 把可行路全摆台面上公平比，不藏推荐方案的缺点 |
| **5. 漏斗诊断 · 抓瓶颈型** | 运营复盘、增长转化分析、线上故障根因复盘 | 目标与当前差距 → 全链路转化漏斗拆解 → 锁定掉率最大的 1～2 个卡点挖根因 → 定向开刀动作 | 全链路算转化率，只朝头号出血点开刀，不撒胡椒面 |
| **6. 第一性原理 · 公式拆解型** | 新政策/复杂商业模式太绕太陌生，给团队快速讲透 | 剥离黑话提炼 1 个底层交换等式 → 按 MECE 拆 3 个核心变量 → 逐变量算上限与杠杆 → 破局策略 | 压缩成一个底层公式当“地图”，10 秒看透本质 |
| **7. 阶梯演进 · 路线图（Now–Next–Later）** | 事情多且杂，需要排清先后顺序与跨部门推进 | 终局目标与分期原则 → 近期止血闭环 → 中期放大提效 → 远期壁垒（每期绑交付物与解锁门槛） | 切成可验收的台阶，写清“跑出什么数据才解锁下一期” |
| **8. 红蓝对抗 · 事前验尸（Pre-mortem）** | 高风险大额投入、新业务出海、重大架构重构评审 | 拟推进主张与 3 条正方理由 → 假定 1 年后失败倒推 3～5 个致命死因 → 低成本兜底检验 → 放行/否决 | 主动把反方最狠的质疑摆明面打穿，比报喜更有说服力 |

**组合嵌套法则（长文高阶用法）**：复杂长文采用**「外层唯一主骨架 + 局部小节嵌套子结构」**（例如商业决策评估：外层用**剥洋葱型**，成本小节嵌**多方案 PK 矩阵**，行动结尾嵌**阶梯路线图**）；严禁把两套完整模板平级硬拼导致逻辑断层。

---

## 三、从“能看”到“高说服力”的 6 条成稿红线

1. **段内先摆硬数据，后落克制判断（去情绪化）**：先亮明机构、样本、一手实测数字与出处链接，再用 1 句客观推论收口；禁用“绝对没用 / 割韭菜 / 卖爆 / 智商税”等主观情绪词。
2. **主线与长底表剥离（防腰部断流）**：超过 10 行的逐项名单、原始测试记录一律沉入文末「附录 / 附表」或拆为独立底稿，正文腰部只保留 1 句结构化统计结论。
3. **表格与分段松紧交替（防表格疲劳）**：仅把多方案同维度数字 PK 做成 **5～7 列**紧凑表（表头单元格严禁塞 `<br>` 换行标签，保证飞书知识库原样渲染）；多源因果佐证改用带粗体小标题的 3～4 组分段要点。
4. **比较基准强制同口径闭合（消灭“苹果比梨”）**：涉及费用与 ROI 时，税前 vs 含税实付现金、汇率、免费额度及“保留旧系统的存量支出”必须在总账表同口径闭合，严禁拿 A 税前价减 B 含税价或漏算存量费用。
5. **观点式小标题 + 统一层级编号**：小标题尽量直接点出该节结论或核心问题；中文正式文档统一使用 `一、→（一）→ 1.`（或全篇统一 `1. → 1.1`），严禁 `一、` 与 `1.1` 混搭；正文中货币金额优先写“美元 / 元”，避免成对未转义 `$` 误触发数学公式。
6. **“暂缓 / 不做”类决策结尾必配「三件套」**：不能只泼冷水，结尾必须同时配齐 **`① 当前红线（明确不做的事） + ② 更优替代解（省下的资源转投哪） + ③ 1～3 条量化重启触发器（满足哪条客观条件即重启）`**。

---

## 四、标准执行流程（4 步）

1. **Step 1 · 诊断与选型**：识别读者、目的与滤镜 → 调用 `ask_question`（或编号列表）提醒并确认主结构与篇幅档位。
2. **Step 2 · 拉骨架成稿**：读取 [references/structure-catalog.md](./references/structure-catalog.md) 对应模板；超长/重大汇报可先输出一页纸章节大纲确认，常规文档选定结构后直接按骨架与 6 条红线成稿。
3. **Step 3 · 交付前自检**：逐项核验① 表格列数 ≤ 7 且表头无 `<br>`；② 财务算术横纵向闭合且税费口径一致；③ 标题编号体系统一、无未转义 `$`、本地文件链接可点击；④ 脱敏合规，无敏感内部路径或工具元痕迹。
4. **Step 4 · 下游衔接**：成稿后若用户要求同步飞书知识库，无缝切换 `feishu-wiki-sync` 原生 XML 同步；若用户要求多模型独立审校，无缝衔接 `collab-dev-workflow` 调用 Codex CLI 只读审核。
