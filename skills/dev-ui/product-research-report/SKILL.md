---
name: product-research-report
description: >-
  Researches a single SaaS, B2B, or software product from first-hand official
  sources and logged-in consoles, and writes or streamlines a concise,
  objective 6-section product anatomy report (core facts, feature modules,
  data integration and ecosystem coverage, pricing and hidden costs, typical
  business scenarios, objective boundaries) backed by real UI screenshots. Use
  when the user asks to research a specific software product (e.g., "调研一下
  FineBI / Celigo / XXX 产品"), audit its real features, integration methods,
  connector maturity, or pricing, or rewrite/simplify an existing single-product
  research report. Do not use for multi-vendor market strategy decks, customer
  requirement fit assessments, code architecture design, or release changelogs.
---

# 单品深度产品调研规范（Product Anatomy 标准）

用于调研某一款具体 SaaS / B2B / 工具类软件，产出**可直接交给老板、产品与研发阅读的单品深度调研报告**。核心目标是“**产品解剖**”，不是复述官网宣传卖点。

撰写正文前，先按需读取标准骨架模板：[references/report-template.md](./references/report-template.md)。

---

## 一、核心原则与 6 条红线

1. **产品解剖，不做官网广告复述**
   - 读者看完必须清楚回答 5 个问题：① 这产品本质是什么、品牌/版本怎么划分？② 具体有哪些功能模块、各有什么收费/能力门槛？③ 怎么接入外部系统、支持哪些生态、**能不能写回业务系统**？④ 真实怎么收费、有哪些隐藏增购项或服务费？⑤ 典型落地场景、模板现状与客观边界是什么？
2. **一手实测优先，严格标注信息分级**
   - 优先使用本机 `ego-browser`（遵守用户浏览器规则，不擅自切换其他浏览器）实访目标产品官网功能页、定价页、更新日志（Changelog）与官方帮助中心（Help Center）。
   - 若支持免费注册/试用或用户已提供登录态，**必须核查真实后台**：检查功能入口、付费墙拦截点、数据源/连接器真实成熟度标签（如 `Release / Beta / Alpha` 及官方文档对标签的定义）、模板中心真实可用数量，不能轻信官网总览页的宣传数字。
   - 全文显式标注来源等级，严禁把推演写成事实：**`[官网实测]`**、**`[登录实测]`**、**`[公开资料]`**（融资/财报/G2/Reddit/行业评测）、**`[分析判断]`**。
3. **真界面截图 > 宣传页 Banner**
   - 优先截取**真实工作台、核心配置界面、数据源/连接器列表、架构图、版本定价表**。
   - 若官网首页只有口号型宣传 Banner，主动转向官方 Help Center、文档库或实操教程页提取真实产品操作截图；所有图片逐张用看图工具核验，剔除无信息量的宣传图。
   - 截图统一保存在报告同级 `images/` 目录，正文内使用相对路径 `![说明](images/xxx.png)` 分散嵌入对应功能小节，禁止把所有图堆在文首。
4. **纯客观、说人话、不混入自我推销**
   - 保持冷静、中立的“产品说明书”口吻：**禁用情绪词**（如“卷烂 / 血海 / 割韭菜 / 坚决不做”），**禁堆未解释的英文缩写和咨询黑话**（如 `TCO / ACV / HITL / BYO-LLM / MECE / Least Agency / 强事务 / 状态机` 须译成通俗中文或简明解释）。
   - **专业模块必须先讲“人话作用”**：介绍非直观的技术模块（如字段映射器、AI 助手/Agent、MCP 网关等）时，先用 1 句大白话说清**「给谁用、解决什么实际业务麻烦」**，再展开子能力，避免罗列抽象术语。
   - 单品报告只聚焦被调研产品本身，**不要喧宾夺主地写大段“我们自己产品该怎么抄/怎么做”的内部路线图**；竞品差异或真实短板只作为客观对照简述。
5. **定价与覆盖边界实事求是**
   - 公开标价与实务商务折扣必须区分说明；写清“仅读取”还是“支持业务单据写回”，避免把“回填至低代码表单/飞书表格”误判为“支持写回 ERP/财务系统”。
   - 覆盖生态清单必须同时写**已覆盖**与**明显缺口**（特别是用户所在业务/区域高频系统）。
6. **篇幅克制、格式零缺陷**
   - 正文目标控制在 **120–160 行**（优先使用信息密度高的结构化表格，少写冗长散文）。
   - 关联的本地报告/文件一律使用可点击的 `file:///` 正斜杠链接（不写裸相对 `.md` 路径）；外部网址直接写裸链或标准 Markdown 链接，不用反引号包裹。
   - 正文与表格中出现美元等货币符号 `$` 时，统一转义为 `\$`（防止 KaTeX 误触发数学公式）；Mermaid 图中严禁 `<br/>` 等 HTML 标签，含括号的节点文案用双引号包裹。

---

## 二、标准执行流程（5 步）

### Step 1：明确调研目标与归档路径
- 确认目标产品全称、官网域名、用户重点关注的业务场景（如跨境电商、财税、ERP 集成等）与归档目录。
- 若属于精简/重写既有单品报告，先读取原报告并检索同目录下其他文档是否引用了原报告的 `#L` 行号锚点。

### Step 2：一手实访与多维取证
按以下顺序采集事实（避免只靠搜索引擎二手文章）：
1. **主站与品牌/版本结构**：核实官网主推形态（云 SaaS / 本地私有化 / 多品牌收敛或重定向关系）、厂商规模与定位边界。
2. **功能页与更新日志**：盘点核心功能模块，核对最近 3–6 个月的更新日志确认真实上线能力（如 AI 助理、IM 机器人、MCP、自动化边界）。
3. **接入方式与生态目录**：逐项梳理支持哪几种接入方式（官方连接器 / 数据库 / API / 协同办公 / 本地采集 / RPA / EDI 等）、同步频率上限、**读写边界**及缺失清单。
4. **真后台核查（如可登录/有文档）**：核对数据源或功能的真实成熟度标签（`Alpha / Beta / 正式版`）、预置模板/技能真实数量、免费版/低配版功能拦截点。
   - 若帮助中心（如 Zendesk 站点）的搜索页为前端 JS 渲染导致直接抓 DOM 为空，在 `ego-browser` 中改用同源 `page.fetch("/api/v2/help_center/articles/search.json?query=...")` 直接检索官方配置文档与真实截图。
   - 对配置流程复杂的集成/ERP/自动化类 SaaS，务必在第三章补充 **1 个端到端官方真实配置案例**（如从 5 步安装向导、业务参数填表、字段映射到样本测试模式与开关上线），用官方操作实录代替泛泛概括。
5. **定价、服务与社区口碑**：记录公开标价、增购项（连接器、实时表、AI 积分是否清零、实施人天/陪跑服务）；补充 G2、Gartner 或 Reddit/知乎的真实用户槽点。

### Step 3：采集并筛选真实界面截图
- 将核验有效的截图保存至 `<报告目录>/images/`，采用语义化英文小写命名（如 `finebi_logged_in_home.png`、`celigo_ui_app_flows_toggles.jpg`）。
- 建议每篇精简单品报告保留 **4–7 张高信息量实拍图**，分别支撑：主工作台/入口、核心功能界面、接入/生态市场、关键特色模块（如 AI/异常/架构）、定价或交付形态。

### Step 4：按 6 段式结构成稿
参照 [references/report-template.md](./references/report-template.md) 组织全文：
1. **一、核心事实速览**（厂商基本面、品牌/版本形态对比、产品定位与核心边界）
2. **二、核心产品功能全景**（5–6 大模块表：模块 / 具体能力 / 关键限制与收费门槛）
3. **三、数据接入方式与生态覆盖**（表 1 接入方式与同步/读写机制 + 表 2 生态覆盖与成熟度/缺口清单）
4. **四、公开定价、隐藏成本与服务交付**（主版本矩阵 + 独立增购项/实施与陪跑服务说明）
5. **五、高频业务场景与模板现状**（5–6 个典型场景表 + 模板/预置包真实盘点）
6. **六、客观边界小结与核查来源**（擅长 vs 不覆盖/短板 + 全部可复核官方链接与日期）

### Step 5：自动化验收与锚点同步
写完或改写报告后，务必在目标文件上运行一次本地校验（Windows PowerShell 5.1 使用单引号 here-string 传给 Node.js），确认全部 5 项通过后再交付：

```powershell
@'
const fs = require('fs');
const path = require('path');
const file = '<替换为报告绝对路径，使用正斜杠>';
const txt = fs.readFileSync(file, 'utf8');
const noCode = txt.replace(/```[\s\S]*?```/g, '').replace(/`[^`]*`/g, '');
const unescapedDollar = (noCode.match(/(?<!\\)\$/g) || []).length;
const mermaidHtml = [...txt.matchAll(/```mermaid([\s\S]*?)```/g)].flatMap(m => m[1].match(/<[^>]+>/g) || []);
const fileLinks = [...txt.matchAll(/\]\(file:\/\/\/([^)#]+)/g)].map(m => decodeURIComponent(m[1]));
const missFileLinks = fileLinks.filter(p => !fs.existsSync(p));
const imgs = [...txt.matchAll(/!\[[^\]]*\]\(([^)]+)\)/g)].map(m => m[1]);
const dir = path.dirname(file);
const missImgs = imgs.filter(img => !fs.existsSync(path.isAbsolute(img) ? img : path.join(dir, img)));
const relLocal = [...txt.matchAll(/(?<!!)\[[^\]]*\]\((?!https?:|file:|#)([^)]+)\)/g)].map(m => m[1]);
console.log(JSON.stringify({ lines: txt.split('\n').length, unescapedDollar, mermaidHtml, missFileLinks, imgsCount: imgs.length, missImgs, relLocal }));
'@ | node -
```

- 验收标准：`unescapedDollar === 0`、`mermaidHtml === []`、`missFileLinks === []`、`missImgs === []`、`relLocal === []`。
- 若本次为重写或精简既有报告，需同步检查同目录总览/汇总文档里指向该文件的 `#L` 行号锚点并更新。
