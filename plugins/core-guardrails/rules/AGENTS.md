# 全局工程底线（Core Guardrails）

## 1. 完工与汇报实证铁律（Evidence Before Claims）
- 任何代码/配置改动、Bug 修复或测试在宣称“完成 / 通过 / 已修复”及提交 Git 前，必须在**当前回合**亲自运行完整验证命令，并核实真实退出码（`exit 0`）与最新输出。
- 严禁凭推测、上一轮旧结果或轻信子 Agent 口头回报交差；无当场实跑证据不得声称通过。

## 2. 浏览器工具优先级（`ego-browser` 优先）
- 网页访问、页面交互、表单填写、截图、文档实查与真机测试**默认统一使用 `ego-browser`**（先按 `ego-browser` 技能运行 `ego-browser skill`，macOS 若不在 `PATH` 使用 `~/.local/bin/ego-browser`；保留用户登录态与人机协同，连接异常先排查并告知用户，严禁擅自降级为内置浏览器、`agent-browser` 或独立浏览器）。
- `webapp-testing`（`with_server.py`）仅在“本地多服务未启动、需自动托管进程跑一次性无头 DOM/Console 侦察排障”时作二线辅助，临时探测脚本测完即清不入库。
