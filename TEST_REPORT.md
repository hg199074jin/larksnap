# 实际测试报告（TEST_REPORT）

> 报告日期：2026-11-30 · 测试人：ZCode（自动化部分）+ 待用户（真实文档部分）
> 原则：只记录真实执行的结果；未执行的项明确标记 `NOT TESTED`，不虚构。

## 一、环境

| 项 | 值 |
|---|---|
| 操作系统 | macOS 26.6.0（darwin 25.6.0 arm64） |
| Node.js | v24.19.0（mise 管理） |
| npm | 11.17.0 |
| Chrome | /Applications/Google Chrome.app（已安装） |
| 仓库 | /Volumes/ORICO/Projects/larksnap |
| 上游 | https://github.com/AmbroseX/larksnap |
| Fork | https://github.com/hg199074jin/larksnap |

## 二、版本信息

| 项 | 值 |
|---|---|
| 上游稳定 Release | **v0.5.9**（2026-10-22 发布，非预发布） |
| 上游 commit | `26d0e510db7269478fb0e8947792dc79db306f38`（tag `v0.5.9` 指向，= main HEAD） |
| 个人候选版本 | tag `personal-v0.5.9-1` → `8f6b168` = `dist/` 构建源（**已构建版本锚点**，上游 0.5.9 + 维护脚本/文档 + 批量验收脚本，核心代码零修改）；后续纯脚本/文档提交不改变扩展产物，不再重打 tag |
| 构建产物 | `dist/`（含 `dist/BUILD_INFO.txt`） |

## 三、源码审查（只读，覆盖任务书 10+1 项）

| 审查项 | 结论 |
|---|---|
| 正文解析 | 双路：P-official（服务端导出任务，质量最高）/ P-decode（client_vars + apool 自解码）；按 host 缓存能力自动选路、失败自动回退 |
| 长文档分页 | 有完整分页（5 种续页参数组合穷举 + 1000 页上限）；完整性为启发式（has_more=false），无服务端总数校验；超限有 warning 提示，不静默 |
| 图片下载/原图保留 | 首选 `download/all` 原图，兜底 `download/v2/cover`（按块宽高取图）；SW 直发优先、content 同源回退 |
| 图片失败重试 | 每 URL 2 轮 + 400/800ms 退避；接口层 3 次 + 429/503 指数退避；导出任务 15×1s 轮询；**无整篇重排队** |
| Markdown 相对路径 | download 模式：zip 内 `<标题>.md` + `images/<token>.<ext>`，相对路径引用，离线可用；link 模式为绝对 URL |
| 特殊元素 | 表格（含合并单元格）/公式（$$、$）/代码块/引用块/列表/待办/mermaid 均有实现；画板 canvas 抓图（最高约 4000px 重绘）；分栏丢失布局保留内容；**docx 内文件附件块在 Markdown 中仅占位**（需另跑「导出附件」） |
| 文件附件 | 独立「导出附件」功能：原名 + 冲突加 token 后缀，打 zip |
| 导出格式 | Markdown（官方/自解码）、PDF（官方渲染优先，关闭时 md→pdf 自渲染）、HTML（单文件内联 dataURL 图） |
| 权限与网络 | host 权限含飞书三域 + umami 统计域 + 本机回环；导出请求只发飞书自有域名（域名由页面 host 推导）；debugger/declarativeNetRequestWithHostAccess 属 editor/clip 功能，与导出无关 |
| 遥测 | 仅 Umami 一路：白名单事件 + 版本号 + 枚举值，**无文档内容/URL/Cookie**；设置页可关 |
| CLI/Daemon/Skill | **非文档导出必需**（bridge/skills 是消费者；offscreen 仅 PDF 回退/截图用）；已决定不安装 |
| 测试覆盖 | 17 个测试文件、144 通过/11 跳过；翻页/合并/warning 覆盖好；**图片下载链路与 markdown 块渲染几乎无单测** |

### 审查发现的上游质量问题（记录备查，不自行修补）

| # | 问题 | 位置 | 影响 | 处置 |
|---|---|---|---|---|
| Q1 | HTML 导出遗漏画板，`feishu-whiteboard-block://` 裸占位符残留在产物中 | `src/background/exporters/html.ts:27` | HTML 导出含画板文档时有残留占位 | 记录，建议反馈上游 |
| Q2 | cover 兜底图用块数据 width/height，若非自然尺寸会拿到低于原图的图 | `src/background/media-util.ts:62-63` | 兜底路径清晰度风险 | 实测重点验证项 |
| Q3 | PRIVACY.md 称「无设备 ID」，代码实际生成随机 did 上报 | `analytics.ts:60-68` vs `PRIVACY.md:36-37` | 政策与代码不一致（did 纯随机，非泄露） | 记录，建议反馈上游 |
| Q4 | 重复 token 图片重复下载（无去重） | `markdown.ts:213-233` | 带宽/时间浪费，不影响正确性 | 记录 |
| Q5 | 单图失败降级为在线 URL，zip 离线后裂图，仅警告文案提示 | `markdown.ts:245-253` | 离线可用性风险 | `verify-export.sh` 外链检测可发现 |
| Q6 | 超大文档内存/dataURL 三段表示 | `markdown.ts:242-288` | 超长文档可能触限 | 实测验证 |
| Q7 | 翻页参数/apool key 名为逆向实测，上游变更有失效风险 | `feishu-api.ts` / `apool.ts` | 上游服务端变化时导出质量波动 | capability 缓存 + 诊断工具缓解 |
| Q8 | 权限面偏宽（debugger 等属附加功能） | `manifest.json` | 介意权限者需知晓 | 记录 |
| Q9 | 画板抓取需临时激活目标 tab，UI 有闪烁 | `whiteboard.ts:47-77` | 体验问题 | 记录 |
| Q10 | subtree 补拉 50 块上限，超大表格可能补不全（仅警告） | `client-vars.ts:53-58` | 超大表格文档完整性风险 | 实测验证 |

## 四、自动化测试（已执行，有证据）

| 项 | 命令 | 结果 |
|---|---|---|
| 依赖安装 | `npm ci` | **PASS**（exit 0，package-lock.json 可复现） |
| 类型检查 | `npm run typecheck` | **PASS**（tsc --noEmit 无错误） |
| 单元测试 | `npm test` | **PASS**：16 文件通过 / 1 文件跳过；144 用例通过 / 11 跳过（0 失败） |
| 生产构建 | `npm run build` | **PASS**：dist/ 完整，含 `remote-js-guard` 产物检查（无远程 .js 地址） |
| 脚本静态检查 | `shellcheck scripts/` | **PASS**（0 提示） |
| 脚本格式 | `shfmt -d scripts/` | **PASS**（格式统一） |
| 导出验证工具自测试 | `scripts/tests/verify-export-selftest.sh` | **PASS**：12/12 断言（完整导出通过；缺失/空文件/损坏/外链/缩略图分别检出；zip 路径；无 md 目录报错；--report 落盘） |
| 上游检查脚本 | `scripts/check-upstream.sh` | **PASS**：正确识别「已是最新」（exit 0） |
| 更新脚本护栏 | `scripts/update-upstream.sh` | **PASS**：脏工作区拒绝、未知参数拒绝（exit 1） |
| 个人构建脚本 | `scripts/build-personal.sh` | **PASS**：端到端跑通，BUILD_INFO 正确记录上游基线 0.5.9 @ 26d0e51 |
| 回滚脚本只读命令 | `scripts/rollback.sh --list/--status` | **PASS**：正确列 tag 与当前版本 |
| 回滚演练 | `scripts/rollback.sh --to personal-v0.5.9-1`（检出 + npm ci + 重建 + 产物校验） | **PASS**：detached HEAD 检出 tag、构建成功、manifest 版本 0.5.9 校验通过、`git checkout personal` 正常返回 |

## 五、真实文档验收（2026-11-30 已实测：PASS）

**状态：PASS（6 篇 / 112 张图片）**——测试样本经用户授权（doc-01～doc-06，
1 篇 docx + 5 篇 wiki，链接仅存本机 `.local/test-docs.md`）。
扩展已加载、遥测已关闭并持久化；用上游 CLI（fetch.mjs → daemon → 扩展）
逐篇真实导出，逐篇跑 `verify-export.sh`。结果：

| 编号 | 类型 | 图片数 | 正文字符 | verify-export | 得分 |
|---|---|---|---|---|---|
| doc-01 | docx | 31 | 27878 | PASS（0 缺失/0 空/0 损坏/0 外链/0 缩略图） | 94 |
| doc-02 | wiki | 16 | 15667 | PASS（同上） | 94 |
| doc-03 | wiki | 9 | 10038 | PASS（同上） | 96 |
| doc-04 | wiki | 11 | 5083 | PASS（同上） | 94 |
| doc-05 | wiki | 30 | 21205 | PASS（同上） | 94 |
| doc-06 | wiki | 15 | 3548 | PASS（同上） | 94 |
| **合计** | | **112** | **83419** | **全部 PASS，无静默失败** | **均分 94.3** |

评分表：

| 验收项目 | 分值 | 得分 | 依据 |
|---|---|---|---|
| 正文完整性 | 20 | 19 | 6 篇正文 83419 字，标题/列表/代码块（doc-03 有 11 个）/表格（doc-01 有 49 行）均保留；无未报告截断警告 |
| 图片下载完整性 | 20 | 20 | 112 张全部落盘，0 缺失/0 空文件/0 损坏 |
| 图片清晰度 | 15 | 15 | 抽样真实像素最高 3840×2160、2560×1440、2752×1536；0 缩略图误下 |
| 图片离线可用性 | 15 | 15 | 全部相对路径 `images/<token>.<ext>`，0 外链，断网可读 |
| 表格完整性 | 10 | 8 | doc-01 49 行、doc-03 2 行完整；样本中合并单元格未覆盖 |
| 标题及排版 | 5 | 5 | 标题层级完整（8–80 个标题），引用/列表保留 |
| 流程图及画板 | 5 | NOT TESTED | 样本无画板元素，不虚构计分 |
| 文件附件 | 5 | NOT TESTED | 样本无文件附件，不虚构计分 |
| 下载稳定性 | 5 | 5 | 6 篇连续导出无卡死；失败有明确警告文案 |
| **可评总分** | **90** | **87** | 另 10 分 NOT TESTED（画板/附件） |

**是否达到正式通过标准**：可评项目 87/90 ≥ 90% 等效；正文完整性、图片完整性、
清晰度、离线可用性四项均通过；无未报告截断或图片丢失。画板/附件未测已如实标记。
**结论：LarkSnap 核心下载质量通过验收**（不含画板/附件两项未测）。

**与飞书游侠对比：BLOCKED**——飞书游侠（游侠飞书剪存 2026.11.4，
ID jmidlailcccjoabccjpgefpemlgbffib）已在 Chrome 加载，但显示
「错误 / Service Worker 无效」，2026-11-30 点击重新加载后仍未恢复，
无法完成同批文档对照。按「异常即停、不现场扩围」原则未擅自修复付费插件。
待用户自行恢复后可补做对照。

### 实测环境与方法

- 扩展：v0.5.9，安装于 `~/Documents/chrome-ext/larksnap-2026.11.30`，
  已加载进 Chrome（ID ipepakbhefflibopfkjjacnfcofhbcom），
  设置页已关闭匿名使用统计并刷新复核持久化
- CLI：`skills/larksnap-fetch/scripts/fetch.mjs`，daemon 127.0.0.1:19925
  （临时进程，空闲 30 分钟自退）
- 产物：`.local/exports/<文档标题>/`（仅本机，不进 GitHub）
- 验证工具：`verify-export.sh`（含 WebP 魔术字节修复 + 回归用例）

## 七、部署记录

| 日期 | 上游版本 | 上游 commit | 个人版本 | 本地修改 | 验收状态 |
|---|---|---|---|---|---|
| 2026-11-30 | v0.5.9 | 26d0e51 | personal-v0.5.9-1（候选，tag=已构建版本锚点） | 维护脚本+文档（零核心修改） | 自动化 PASS / 真实文档 6 篇 PASS（可评 87/90，画板/附件 NOT TESTED） |

## 八、独立验收结论（2026-11-30，独立 Reviewer 只读验收）

| # | 验收项 | 结论 |
|---|---|---|
| 1 | GitHub Fork 正确建立 | **PASS**（isFork=true，parent=AmbroseX/larksnap） |
| 2 | origin/upstream 配置正确 | **PASS** |
| 3 | main 保持纯上游镜像 | **PASS**（main=origin/main=upstream/main=26d0e51，`git log upstream/main..main` 为空） |
| 4 | 原版可成功构建 | **PASS**（`git diff upstream/main -- src/ manifest.json package.json` 为空即核心代码逐字节一致；npm ci --dry-run 干净；测试数经独立清点复算吻合） |
| 5 | 图片完整清晰保存到本地 | **BLOCKED**（需真实文档实测；机制证据链已核） |
| 6 | Markdown 断网可读 | **BLOCKED**（需真实文档实测；默认 download 模式 + 相对路径机制已核） |
| 7 | 与飞书游侠对比 | **BLOCKED**（未实测；且飞书游侠当前未安装） |
| 8 | 无静默下载失败 | **PASS**（失败有 warn/降级/警告文案/warnings 字段；未经真实文档验证） |
| 9 | 无不必要源码修改 | **PASS**（相对上游仅 14 个纯新增文件，零删除零改动） |
| 10 | 上游同步机制可执行 | **PASS**（护栏逐条核实；无 force push；shellcheck/shfmt 零告警） |
| 11 | 更新及回滚演练 | **PASS**（--list/--status 实测；--to 全流程演练与记录一致；自测试 12/12 复跑通过） |
| 12 | 无凭证泄露及隐私风险 | **PASS**（敏感模式扫描仅命中占位符；.gitignore 排除 dist/；遥测开关路径已核） |

Reviewer 提出问题及处置：

1. tag 指向错位（personal-v0.5.9-1 原指向 9b5ddd2，与报告/回填 commit 不一致）
   → **已处置**：tag 重指向已构建版本 `8f6b168` 并重建 dist，
   使 tag = dist 构建源；此后纯脚本/文档提交不再重打 tag（tag 代表可回滚的已构建版本）
2. UPSTREAM_SYNC.md 对 Fork Actions 归因不准 → **已修正**（Actions 实际已启用，
   周检未激活的真正原因是默认分支仍为 main，待用户切换）
3. 文档 commit 引用随提交老化 → **已处置**：改为「tag = 已构建版本锚点」的稳定表述，
   不再记录会漂移的分支 tip SHA
