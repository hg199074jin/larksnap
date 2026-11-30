# 上游同步操作说明（UPSTREAM_SYNC）

> 本目录所有命令都在仓库根目录 `/Volumes/ORICO/Projects/larksnap` 执行。

## 分支模型速查

```
upstream/main ──ff-only──▶ main（纯上游镜像，GitHub 上 hg199074jin/larksnap 的 main）
                              │（普通合并，不 force push）
                              ▼
                           personal（个人版本 = 上游 + 维护脚本 + 文档）
                              │（临时）
                              ▼
                          integration（上游更新 + 个人补丁的候选版本，验收后删除）
```

## 一、检查上游是否有更新（随时可跑，只读）

```bash
./scripts/check-upstream.sh
```

- 退出码 `0`：已是最新
- 退出码 `1`：有新提交/新 Release（脚本会列出新 tag 与新提交）
- 退出码 `2`：检查失败（网络/remote 问题）

## 二、安全同步上游（标准流程）

```bash
# 第 1 步：生成候选版本（integration 分支），自动跑构建测试
./scripts/update-upstream.sh
```

脚本会自动完成：

1. 前置检查（工作区干净、main 与 origin/main 一致、main 是纯镜像）
2. main fast-forward 到 `upstream/main` 并推送
3. 在 integration 分支 cherry-pick 个人补丁（冲突即停，保留现场）
4. `npm ci` + 类型检查 + 单元测试 + 生产构建

```bash
# 第 2 步（人工，不可跳过）：用候选版本做真实文档验收
#   - 按 ACCEPTANCE.md 逐项测试你有权下载的飞书文档
#   - 用 ./scripts/verify-export.sh <导出目录> 检查图片完整性
#   - 重点：图片完整性 / 清晰度 / 断网可用 / 无静默失败

# 第 3 步：验收通过后，才合并进 personal 并打版本 tag
./scripts/update-upstream.sh --confirm
```

## 三、异常处理

| 情况 | 脚本行为 | 人工动作 |
|---|---|---|
| cherry-pick 冲突 | 立即停止（exit 2），integration 回退到干净上游基线 | 在 integration 上手动解决冲突 → `git cherry-pick --continue` → 重新跑构建测试 |
| 构建/测试失败 | 立即停止（exit 3），保留 integration 现场 | 查看失败原因；属上游破坏性变更则等上游修复，属个人补丁问题则修补丁 |
| main 被污染（含上游没有的提交） | 拒绝继续（exit 1） | 人工检查 main，确认是误操作还是上游历史重写 |
| 推送失败 | main 自动回退到推送前 SHA，拒绝继续 | 检查网络/权限后重试 |

**任何异常情况下：保留当前可用版本，不强行覆盖，不为合并成功删除测试。**

## 四、每周自动检查（GitHub Actions）

`.github/workflows/upstream-check.yml` 每周一自动：

1. 对比上游 main
2. 跑 `npm ci` + typecheck + test + build
3. 上传候选 dist 产物（保留 30 天）
4. 有新版本时创建/更新通知 issue（label: `upstream-check`）

**它不会**自动合并、自动发版、不会碰你本机的 Chrome 扩展。

启用前提（GitHub 网页操作）：

1. Fork 仓库 Settings → Actions → General → 允许运行 Actions
   （**2026-11-30 检查：已启用**（`actions/permissions: enabled=true`），无需操作）
2. Fork 仓库 Settings → General → Issues 启用
   （**已于 2026-11-30 启用**，否则通知 issue 创建失败；
   已配置 continue-on-error，通知失败不影响周检本体）
3. **唯一待操作项**：Fork 仓库 Settings → General → Default branch 设为 `personal`
   （定时工作流只在默认分支运行。2026-11-30 检查：Fork 已注册工作流数为 0，
   即周检尚未激活，原因就是默认分支仍为 `main`。
   切换不影响 main 的纯镜像属性；上游 `release.yml` 仅由 `v*` tag 触发，
   `personal-v*` tag 不会误触发布）

> 通知方式：有新版本时自动创建/更新带 `upstream-check` 标签的 issue
> （已有未关闭的同主题 issue 则改为评论，避免每周刷屏）。

## 五、版本记录规范

每次正式部署记录三项，缺一不可：

- 上游 tag（如 `v0.5.9`）与 commit SHA
- 个人版本 tag（`personal-v<上游版本>-<序号>`，如 `personal-v0.5.9-1`）
- 本地修改清单（PERSONAL_CHANGES.md 对应的提交号）

记录位置：TEST_REPORT.md 的「部署记录」表 + `dist/BUILD_INFO.txt`（本机）。

## 六、当前状态

- 已跟踪上游：`v0.5.9` @ `26d0e51`（2026-11-30 检查为最新）
- 个人候选：tag `personal-v0.5.9-1` → `9b5ddd2`（含维护脚本与文档，真实文档验收待用户完成）；
  `personal` tip `344ddd7`（周检容错/文档回填）
