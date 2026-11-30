# 版本回滚说明（ROLLBACK）

> 适用场景：更新上游后出现导出质量下降、图片丢失、功能异常，
> 需要快速恢复到上一个已验收（或已构建）的版本。

## 一、版本 tag 规则

- 正式/候选版本在 `personal` 分支打 `personal-v<上游版本>-<序号>` 标签：
  - `personal-v0.5.9-1` = 上游 0.5.9 + 个人补丁的第 1 个版本
- tag 是**附注标签**（`git tag -a`），message 里记录上游版本、commit 与个人 commit
- 回滚只依赖 tag，不依赖分支状态

## 二、查看与回滚命令

```bash
# 查看所有个人版本（新→旧，标注当前所在版本）
./scripts/rollback.sh --list

# 查看当前所在版本
./scripts/rollback.sh --status

# 回滚到上一个版本（自动重建 dist）
./scripts/rollback.sh --previous

# 回滚到指定版本
./scripts/rollback.sh --to personal-v0.5.9-1
```

回滚过程：检出旧 tag（detached HEAD）→ `npm ci` → 生产构建 → 校验
`dist/manifest.json`。**不删除任何分支或 tag，不 force push。**

## 三、回滚后动作（必须做）

1. 打开 `chrome://extensions`，找到 LarkSnap 点「刷新」
   （或移除后按 INSTALL_MAC.md 重新加载 `dist/`）
2. 在飞书文档页验证导出正常（跑一次 `./scripts/verify-export.sh ~/Downloads/<导出的zip>`）
3. 确认恢复后，二选一：
   - 继续用旧版本：仓库留在 detached HEAD 即可，但建议尽快排查新版本问题
   - 回到个人分支主线：`git checkout personal`

## 四、异常上报

回滚后请在 TEST_REPORT.md 或 GitHub issue 记录：回滚前后版本、
异常现象、涉及文档类型（脱敏）、`verify-export.sh` 报告。
若是上游新版本引入的回归，按 UPSTREAM_SYNC.md 第三节处理，
**不为了合并成功而删除测试，不强行覆盖修改**。

## 五、回滚演练记录

| 日期 | 演练内容 | 结果 |
|---|---|---|
| 2026-11-30 | `--list` / `--status` 只读命令 | PASS（无 tag 时正确提示；有 tag 后正确标注当前版本） |
| 2026-11-30 | `--to personal-v0.5.9-1` 检出 + npm ci + 重建 + 校验 | PASS：detached 检出、构建成功、版本校验 0.5.9、返回 personal 正常 |
| — | `--previous` 多版本间回退 | 待第二个 `personal-v*` tag 产生后演练（逻辑同 `--to`，仅多一步版本定位） |

> 说明：单 tag 状态下 `--previous` 无「上一个」可退，属预期行为；
> 多版本回退逻辑与 `--to` 共用同一条检出+重建路径。
