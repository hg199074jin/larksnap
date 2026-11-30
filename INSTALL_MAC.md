# Mac 安装与使用说明（INSTALL_MAC）

> 环境：macOS（Apple Silicon）+ Chrome + mise 管理的 Node.js。
> 仓库位置：`/Volumes/ORICO/Projects/larksnap`（个人分支 `personal`）。

## 一、构建（一条命令）

```bash
cd /Volumes/ORICO/Projects/larksnap
./scripts/build-personal.sh
```

依次执行：`npm ci`（可复现依赖）→ 类型检查 → 单元测试 → 生产构建，
产物在 `dist/`，构建信息在 `dist/BUILD_INFO.txt`。
任何一步失败不会产出半成品。

## 二、加载为 Chrome 开发者扩展（需手动操作，约 1 分钟）

1. 打开 Chrome，地址栏输入 `chrome://extensions` 回车
2. 打开右上角的「**开发者模式**」开关
3. 点左上角「**加载已解压的扩展程序**」
4. 在文件选择框里选择（这是实际安装目录，按「插件名-日期」约定）：

   ```
   /Users/sandro/Documents/chrome-ext/larksnap-2026.11.30
   ```

   （提示：选择框按 `Cmd+Shift+G` 可以直接粘路径；Finder 里显示为
   「文稿/chrome-ext/larksnap-2026.11.30」）
   该目录由构建产物 `dist/` 复制而来，校验过 md5 与 manifest 版本 0.5.9。
   上游源码改动后重新构建，再复制到新日期目录即可，旧目录保留可回滚。
5. 加载完成后，工具栏出现 LarkSnap 图标；建议点浏览器工具栏拼图图标
   → 图钉固定，方便日常使用

**保留飞书游侠**：同目录 `~/Documents/chrome-ext/feishu_clipper_youxia-2026.11.4`
是飞书游侠的解压目录。两者互不影响，可同时加载用于对照；
不想用时在 `chrome://extensions` 里点「移除」即可，源码目录不动。

## 三、关闭匿名使用统计（装好后做一次，10 秒）

上游默认开启向开发者自建 Umami 的匿名统计（只含功能事件名/格式/成败/版本号，
不含文档内容，但既然用不到就关掉）：

1. 点 Chrome 工具栏的 LarkSnap 图标打开侧边栏
2. 点侧边栏里的「设置」（或右键图标 → 选项）
3. 找到「**隐私与统计**」区
4. 取消勾选「**匿名使用统计**」——立即生效，无需重启

## 四、日常使用

1. 浏览器正常登录飞书（公有云或私有化域名均可）
2. 打开要导出的文档页（docx / wiki / sheet 等）
3. 点工具栏 LarkSnap 图标 → 侧边栏操作清单：
   - **导出为 Markdown**：标题/表格/代码块/公式保留，图片打包进 zip，
     下载为 `~/Downloads/<文档标题>.zip`
   - **导出为 PDF / HTML**、**导出附件**、**缓存到本地**按需使用
4. 解压 zip 后结构：`<文档标题>.md` + `images/<token>.<ext>`，
   Markdown 里图片是相对路径，**断网也能正常看图**

快捷键：`Cmd+Shift+L` 开侧边栏、`Cmd+Shift+M` 当前页转 Markdown、
`Cmd+Shift+S` 整页截图。

## 五、导出后验证（推荐每次导出都跑）

```bash
./scripts/verify-export.sh ~/Downloads/<文档标题>.zip
```

检查：图片是否全部落盘、有无空文件/损坏、是否误下缩略图、
是否残留外链（外链 = 断网裂图）、zip 完整性。
退出码 `0` = 全部通过；`1` = 有问题（报告里逐条列出）。

## 六、CLI 自动导出（可选，批量验收用）

上游自带 CLI（`skills/larksnap-fetch/scripts/fetch.mjs`，零外部依赖），
但它**不是独立下载器**：命令把任务交给本机 daemon（只绑 127.0.0.1:19925），
Chrome 里的扩展作为 WebSocket 客户端接单并真正执行导出。

- 前提：扩展已按第二节加载、Chrome 已登录飞书（daemon 由 CLI 按需临时拉起，
  空闲 30 分钟自退；**不注册 LaunchAgent，不改 ZCode 全局配置**）
- 单篇：`node skills/larksnap-fetch/scripts/fetch.mjs <飞书链接> <输出目录> --format md`
- 批量验收：`./scripts/run-acceptance.sh`（读本机 `.local/test-docs.md` 的授权样本，
  逐篇导出到 `.local/exports/<文档标题>/` 并逐篇跑 `verify-export.sh`；
  日志与汇总也在 `.local/`，不进 GitHub）
- 退出码含义：0 成功 / 1 失败 / 2 参数错 / 3 需登录 / 4 需授权域名 / 5 桥接未就绪

**不安装的部件**：yt-dlp / ffmpeg（仅视频下载需要，本场景不需要）。
未运行上游 `install.sh`，因此没有注册任何常驻服务；CLI 用到时 daemon 才临时启动。

## 七、常见问题

| 现象 | 处理 |
|---|---|
| 侧边栏提示需要授权（私有化域名） | 点一下授权按钮即可（运行时授权，不预取全站权限） |
| 导出提示「官方导出已关闭，将自解码导出」 | 正常现象，点继续；质量以解码通道为准 |
| 导出成功但警告「正文可能不完整」 | 超长文档触发翻页上限，换 PDF 导出或分段导出对照 |
| 图片裂图/外链 | 先跑 `verify-export.sh`；单图失败时上游会降级为在线 URL |
| 更新扩展后行为异常 | 见 ROLLBACK.md 回滚到上一个已验收版本 |
