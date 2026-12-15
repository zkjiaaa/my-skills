# MyLevis 桌面正式版官网更新日志同步

本流程**仅适用于 MyLevis 桌面正式版本**发布留档，不扩展到其他项目的官网。测试候选、本地构建或仅有待发布草稿时，不将版本写入官网已发布列表。

## 操作步骤

1. 核对实际已发布的桌面版本、平台与对应发布说明，读取：
   - `app/electron-desktop-v2/release-notes/<version>.md`
   - `app/electron-desktop-v2/release-notes/published-versions.json`
   - 若发布说明缺失或与实际已发布内容冲突，先查证；不从提交记录猜写官网文案，也不静默改写已有版本。
2. 按数值倒序、无重复地维护 `published-versions.json`，并将对应发布说明完整填入 `app/web/content/docs/(mylevis-agent)/changelog.mdx`：
   - 页面标题使用 `## MyLevis <version>`，正文保留发布说明原文；保留既有版本与顺序。
   - 同一版本后续补充发布另一平台时，仅更新该版本对已核实平台范围的说明，不重复插入版本。
3. 在 `app/web` 运行契约测试，核对官网正文与已登记桌面发布说明及版本顺序一致：
   ```powershell
   node --experimental-strip-types --test tests/docs-changelog-contract.test.ts
   ```
   - 将检查结果与修改文件一并报告；测试失败时不得声称填充完成。

## 边界说明

- 严格区分“本地内容已填充”“Git 已交付”和“官网已上线”。
- 本技能不因填充内容而自动提交、推送或部署官网；仅当请求明确覆盖相应动作时，才交由对应发布流程执行。
- 缺少线上页面核验结果时，不宣称用户已经能在官网看到新版本。
