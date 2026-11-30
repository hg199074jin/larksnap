# 个人修改清单（PERSONAL_CHANGES）

> 记录 personal 分支相对上游的**全部**个人改动。原则：只增不改——
> 所有个性化均为新增文件，**未改动任何上游源码**（截至 2026-11-30，核心代码零修改）。

## 修改总览

| # | 修改 | 目的 | 涉及文件 | 上游同类功能 | 提交 | 对未来同步的影响 | 可删除性 |
|---|---|---|---|---|---|---|---|
| 1 | 维护脚本套件 | 上游更新检查/安全同步/个人构建/导出验证/回滚 | `scripts/`（5 个脚本 + 1 个自测试） | 无（上游只有 `build.sh`） | `d9ccd0c` | 无：纯新增目录，不与上游任何文件冲突 | 可随时整目录删除，不影响扩展功能 |
| 2 | 上游周检工作流 | 每周自动检查上游新版本 + 构建测试 + 通知 issue | `.github/workflows/upstream-check.yml` | 无（上游只有 ci/release） | `d9ccd0c` | 极小：仅当上游新增同名文件时才需处理冲突 | 可删；删后周检停止 |
| 3 | 维护文档套件 | 目标/边界、修改清单、同步说明、安装说明、验收标准、测试报告、回滚说明 | 根目录 7 个 `.md` | 无 | 见下文 | 无：纯新增文件 | 可删 |

## 逐项说明

### 1. 维护脚本套件（commit `d9ccd0c`）

- **修改目的**：落实 Upstream First 的长期维护机制——能检查上游更新、
  能安全集成、能验证导出结果、能回滚，且全过程不引入 force push 风险。
- **涉及文件**：
  - `scripts/check-upstream.sh`：只读检查上游新提交/新 Release（退出码区分有无更新）
  - `scripts/update-upstream.sh`：安全同步。硬约束：工作区必须干净；
    main 必须与 origin/main 一致且不含上游没有的提交；main 只 fast-forward；
    cherry-pick 冲突立即停止；构建测试通过后**仍须人工确认**（`--confirm`）
    才合并进 personal；全程不 force push
  - `scripts/build-personal.sh`：personal 分支完整构建（npm ci → typecheck →
    test → build），校验产物并写 `dist/BUILD_INFO.txt`
  - `scripts/verify-export.sh`：导出结果验证（图片落盘/空文件/损坏/外链未本地化/
    疑似缩略图/zip 完整性），只读不改动导出产物
  - `scripts/rollback.sh`：按 `personal-v*` tag 回滚并重建
  - `scripts/tests/verify-export-selftest.sh`：用合成数据（含植入缺陷）验证
    上述检查工具本身，12 项断言
- **上游是否存在同类功能**：无。上游 `build.sh` 只做构建打包。
- **对未来同步的影响**：无。`scripts/` 与 `.github/workflows/upstream-check.yml`
  均为上游不存在的新文件，`update-upstream.sh` 以 cherry-pick 方式集成个人补丁，
  上游演进不影响这些文件。
- **是否可以在未来删除**：可以。整目录删除不影响扩展任何功能；
  若未来上游自带类似工具，验证等价后可删。

### 2. 上游周检工作流（commit `d9ccd0c`）

- **修改目的**：每周一自动检查上游、跑构建测试、上传候选产物、
  有新版本时建通知 issue。只通知，不自动替换任何东西。
- **启用前提**（需用户在 GitHub 网页操作一次）：
  1. Fork 的 Settings → Actions → General 允许运行 Actions（Fork 默认关闭）
  2. Fork 的 Settings → General → Default branch 切为 `personal`
     （定时工作流只在默认分支运行；main 仍保持纯上游镜像不受影响）
- **对未来同步的影响**：仅当上游新增同名工作流文件时需人工处理冲突。
- **是否可以在未来删除**：可以。

### 3. 维护文档套件（commit 见 git log）

- **修改目的**：任务要求的长期维护文档（GOAL / PERSONAL_CHANGES /
  UPSTREAM_SYNC / INSTALL_MAC / ACCEPTANCE / TEST_REPORT / ROLLBACK）。
- **上游同类功能**：无（上游文档面向上游项目本身）。
- **可删除性**：可删。

## 关于「零核心代码修改」的说明

源码审查（见 TEST_REPORT.md）发现上游存在若干质量问题（如 HTML 导出遗漏画板、
PRIVACY.md 与代码在设备 ID 上的不一致）。处理策略：

- **不自行修补上游 bug**——本项目是使用方不是维护方，修补会制造同步负担；
  建议整理后回馈上游（issue/PR），由上游修复后我们随版本升级获得。
- **遥测关闭**：使用上游自带的设置页开关（options → 隐私与统计 →
  取消勾选「匿名使用统计」），**不为改默认值而修改核心代码**，
  操作步骤见 INSTALL_MAC.md。
- **导出验证需求**：通过外围脚本 `scripts/verify-export.sh` 实现，
  不触碰上游下载引擎。

若未来确需修改核心代码（例如上游不再维护且必须修 bug），将在此文件登记：
修改理由、最小 diff、独立提交编号、对未来同步的影响与删除条件。
